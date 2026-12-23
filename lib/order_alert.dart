import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth.dart';
import 'core.dart';
import 'push.dart';
import 'screens/order_detail.dart';
import 'ui.dart';

/// نغمة الطلب الجديد داخل التطبيق. تحترم الوضع الصامت مثل الإشعارات.
class OrderSound {
  static AudioPlayer? _player;
  static Timer? _buzz;

  /// قابلة للاستبدال في الاختبارات.
  static Future<void> Function({required bool loop}) start = _start;
  static Future<void> Function() stop = _stop;

  static Future<void> _start({required bool loop}) async {
    await _stop();
    HapticFeedback.vibrate();
    if (loop) _buzz = Timer.periodic(const Duration(milliseconds: 4500), (_) => HapticFeedback.vibrate());
    try {
      final p = _player = AudioPlayer();
      await p.setAudioContext(AudioContextConfig(respectSilence: true).build());
      await p.setReleaseMode(loop ? ReleaseMode.loop : ReleaseMode.stop);
      // أُوقف أثناء التحضير (ضُغط «قبول» بسرعة): لا نبدأ صوتاً لا يوقفه أحد
      if (_player != p) return;
      await p.play(AssetSource('sounds/new_order.wav'));
      if (_player != p) await p.dispose();
    } catch (e) {
      debugPrint('تعذر تشغيل النغمة: $e');
    }
  }

  static Future<void> _stop() async {
    _buzz?.cancel();
    _buzz = null;
    final p = _player;
    _player = null;
    try {
      await p?.dispose();
    } catch (_) {}
  }
}

/// الطلبات الجديدة التي تنتظر أن يراها الموظف. نفس الطلب يصل من FCM ومن التحديث الدوري فيُعرض مرة،
/// والتذكير (بعد 3 دقائق) يعيد عرضه.
class OrderAlerts {
  static final queue = ValueNotifier<List<int>>([]);
  static final _seen = <int, DateTime>{};
  static bool _open = false;

  /// false: التطبيق ليس أمام المستخدم، فيُعرض إشعار النظام بدلاً من الشاشة.
  static bool add(int id) {
    final nav = navigatorKey.currentState;
    final life = WidgetsBinding.instance.lifecycleState;
    if (nav == null || auth.user == null || (life != null && life != AppLifecycleState.resumed)) return false;
    final now = DateTime.now();
    _seen.removeWhere((_, at) => now.difference(at).inSeconds > 90);
    if (_seen.containsKey(id)) return true;
    _seen[id] = now;
    if (!queue.value.contains(id)) queue.value = [...queue.value, id];
    if (!_open) {
      _open = true;
      nav.push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const OrderAlertScreen())).whenComplete(reset);
    }
    return true;
  }

  static void reset() {
    _open = false;
    queue.value = [];
  }

  @visibleForTesting
  static void forget() {
    _seen.clear();
    reset();
  }
}

/// «طلب جديد»: تبقى مع النغمة حتى يقبل الموظف الطلب أو يفتحه أو يؤجله، وتُغلق وحدها إن رد عليه زميل.
class OrderAlertScreen extends StatefulWidget {
  const OrderAlertScreen({super.key});
  @override
  State<OrderAlertScreen> createState() => _OrderAlertScreenState();
}

class _OrderAlertScreenState extends PollState<OrderAlertScreen> with WidgetsBindingObserver {
  J? order;
  bool accepting = false, failed = false, wasPending = false;

  int? get id => OrderAlerts.queue.value.firstOrNull;

  @override
  Duration get every => const Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    OrderAlerts.queue.addListener(_queueChanged);
    OrderSound.start(loop: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    OrderAlerts.queue.removeListener(_queueChanged);
    OrderSound.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) OrderSound.stop();
    if (state == AppLifecycleState.resumed) _ring();
  }

  void _queueChanged() => safeSet(() {});

  // طلب قُبل تلقائياً لا ينتظر أحداً: نغمة مرة واحدة
  void _ring() => OrderSound.start(loop: order == null || order!['status'] == 'pending');

  @override
  Future<void> load() async {
    final want = id;
    if (want == null || accepting) return;
    try {
      final o = (await api('/orders/$want'))['data'] as J;
      if (!mounted || id != want || accepting) return;
      final first = order == null, pending = o['status'] == 'pending';
      setState(() {
        order = o;
        failed = false;
      });
      if (pending) {
        wasPending = true;
        return;
      }
      // رد عليه زميل أو ألغاه الزبون؛ أما المقبول تلقائياً فيبقى معروضاً حتى يراه الموظف
      if (wasPending || o['status'] != 'accepted') return next();
      if (first) OrderSound.start(loop: false);
    } catch (_) {
      safeSet(() => failed = true);
    }
  }

  void next() {
    if (!mounted) return;
    final rest = OrderAlerts.queue.value.skip(1).toList();
    if (rest.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    order = null;
    wasPending = false;
    OrderAlerts.queue.value = rest;
    OrderSound.start(loop: true);
    load();
  }

  Future<void> accept() async {
    setState(() => accepting = true);
    OrderSound.stop();
    try {
      await api('/orders/$id/status', method: 'PATCH', body: {'status': 'accepted', 'notify': true});
      safeSet(() => accepting = false);
      next();
    } catch (e) {
      safeSet(() => accepting = false);
      if (mounted) await notify(context, t('خطأ'), e is ApiError ? e.message : t('حدث خطأ.'));
    }
  }

  void view() {
    final target = id;
    if (target == null) return;
    final nav = Navigator.of(context);
    next();
    nav.push(MaterialPageRoute<void>(builder: (_) => OrderScreen(id: target)));
  }

  @override
  Widget build(BuildContext context) {
    final o = order, more = OrderAlerts.queue.value.length - 1;
    final pending = o?['status'] == 'pending', online = o?['awaiting_online_payment'] == true;
    final items = ((o?['items'] as List?) ?? []).cast<J>();
    const white = TextStyle(color: Colors.white);
    return Scaffold(
        backgroundColor: const Color(0xFF064E3B),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.notifications_active, color: Color(0xFFFBBF24), size: 64),
                      const SizedBox(height: 12),
                      Text(o == null ? t('طلب جديد') : '${t('طلب جديد')} #${o['number']}', textAlign: TextAlign.center, style: white.copyWith(fontSize: 30, fontWeight: FontWeight.w800)),
                      if (more > 0) Text(t('ومعه {n} طلبات أخرى', {'n': more}), style: const TextStyle(color: Color(0xFFA7F3D0), fontSize: 15)),
                      const SizedBox(height: 20),
                      if (o == null)
                        failed ? Text(t('تعذر تحميل الطلب. نعيد المحاولة…'), style: white) : const CircularProgressIndicator(color: Colors.white)
                      else
                        CardBox(gap: 10, children: [
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Expanded(child: Text(customerName(o['customer'] as J?), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17))),
                            Text(money(n(o['total']), auth.currency), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: C.primaryDark)),
                          ]),
                          Text(fulfillmentText(o), style: const TextStyle(fontSize: 15)),
                          if (o['scheduled_for'] != null) Text(t('🕒 موعد الطلب: {time}', {'time': dateTime(o['scheduled_for'])}), style: const TextStyle(fontWeight: FontWeight.w700)),
                          const Divider(height: 1),
                          for (final it in items) Text('${it['quantity']} × ${it['name']}', style: const TextStyle(fontSize: 16)),
                          if ('${o['notes'] ?? ''}'.isNotEmpty) Text(t('ملاحظات: {notes}', {'notes': '${o['notes']}'}), style: const TextStyle(color: C.muted)),
                          if (!pending) Text(t('قُبل تلقائياً'), style: const TextStyle(color: C.primaryDark, fontWeight: FontWeight.w700)),
                          if (pending && online) Text(t('💳 بانتظار الدفع الإلكتروني، ثم يمكنك قبوله.'), style: const TextStyle(color: Color(0xFFB45309))),
                        ]),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (pending && !online) ...[
                _Big(t('قبول الطلب'), accepting ? null : accept, fill: const Color(0xFFFBBF24), text: const Color(0xFF1C1917), loading: accepting),
                const SizedBox(height: 10),
              ],
              _Big(t('عرض الطلب'), accepting ? null : view, fill: Colors.white, text: const Color(0xFF064E3B)),
              TextButton(onPressed: accepting ? null : next, child: Text(t('لاحقاً'), style: white.copyWith(fontSize: 16))),
            ]),
          ),
        ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.title, this.onTap, {required this.fill, required this.text, this.loading = false});
  final String title;
  final VoidCallback? onTap;
  final Color fill, text;
  final bool loading;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: 56,
        child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: fill, foregroundColor: text, disabledBackgroundColor: fill.withValues(alpha: .6), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          onPressed: onTap,
          child: loading ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: text)) : Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ),
      );
}
