import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth.dart';
import 'core.dart';
import 'motion.dart';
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
  static Future<void> Function() chime = _chime;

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

  /// طلب آخر والنغمة تعمل: رنة قصيرة مختلفة ثم تكمل النغمة.
  static Future<void> _chime() async {
    final main = _player;
    HapticFeedback.heavyImpact();
    final p = AudioPlayer();
    try {
      await main?.pause();
      await p.setAudioContext(AudioContextConfig(respectSilence: true).build());
      await p.play(AssetSource('sounds/order_more.wav'));
      await Future<void>.delayed(const Duration(milliseconds: 900));
    } catch (e) {
      debugPrint('تعذر تشغيل الرنة: $e');
    } finally {
      try {
        await p.dispose();
        if (main != null && _player == main) await main.resume();
      } catch (_) {}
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

  /// طلبات تنتظر رد المتجر بعد «لاحقاً» أو وصلت والتطبيق مغلق: شريط صامت في الشاشة الرئيسية.
  static final waiting = ValueNotifier<List<J>>([]);

  /// يزيد مع كل وصول أو تذكير والشاشة مفتوحة، فترن من جديد إن كانت صامتة.
  static final arrivals = ValueNotifier(0);
  static bool _silent = false;
  static bool get isOpen => _open;

  /// ينتظر رد المتجر، لا دفع الزبون.
  static bool answerable(J o) => o['status'] == 'pending' && o['awaiting_online_payment'] != true && o['payment_status'] != 'awaiting';

  /// من التحديث الدوري: ما وصل خلال آخر 12 ساعة فقط.
  static void setWaiting(List<J> rows) {
    final from = DateTime.now().subtract(const Duration(hours: 12));
    waiting.value = rows.where((o) => answerable(o) && (DateTime.tryParse('${o['created_at']}')?.isAfter(from) ?? false)).toList().reversed.toList();
  }

  /// فتح القائمة من الشريط، بلا نغمة.
  static void openWaiting() {
    final nav = navigatorKey.currentState;
    if (nav == null || _open || waiting.value.isEmpty) return;
    queue.value = [for (final o in waiting.value) o['id'] as int];
    _push(nav, silent: true);
  }

  static void _push(NavigatorState nav, {bool silent = false}) {
    _open = true;
    _silent = silent;
    nav.push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const OrderAlertScreen())).whenComplete(reset);
  }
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
    if (_open) {
      arrivals.value++;
    } else {
      // المنتظرة من قبل تظهر معه في القائمة نفسها
      queue.value = [for (final o in waiting.value) if (o['id'] != id) o['id'] as int, id];
      _push(nav);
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
    waiting.value = [];
    reset();
  }
}

/// «طلب جديد»: تبقى مع النغمة حتى يرد الموظف أو يؤجل. طلب واحد ببطاقة كاملة، وأكثر من طلب في قائمة
/// الأقدم أولاً. ما رد عليه زميل يختفي وحده.
class OrderAlertScreen extends StatefulWidget {
  const OrderAlertScreen({super.key});
  @override
  State<OrderAlertScreen> createState() => _OrderAlertScreenState();
}

class _OrderAlertScreenState extends PollState<OrderAlertScreen> with WidgetsBindingObserver {
  final orders = <int, J>{};
  final _wasPending = <int>{};
  final _shown = <Object>{};
  int? accepting;
  bool failed = false, silent = OrderAlerts._silent, _loading = false, _again = false;
  bool? _loop;
  int _known = 0;

  List<int> get ids => OrderAlerts.queue.value;

  @override
  Duration get every => const Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _known = ids.length;
    OrderAlerts.queue.addListener(_queueChanged);
    OrderAlerts.arrivals.addListener(_arrived);
    _ring();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    OrderAlerts.queue.removeListener(_queueChanged);
    OrderAlerts.arrivals.removeListener(_arrived);
    OrderSound.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) OrderSound.stop();
    if (state == AppLifecycleState.resumed) {
      _loop = null;
      _ring();
    }
  }

  void _queueChanged() => safeSet(() {});

  void _arrived() {
    final more = ids.length > _known, ringing = !silent && _loop == true;
    _known = ids.length;
    silent = false;
    if (ringing && more) {
      OrderSound.chime();
    } else {
      _ring();
    }
    load();
  }

  /// نغمة واحدة مهما كان العدد. طلب قُبل تلقائياً لا ينتظر أحداً: نغمة مرة واحدة.
  void _ring() {
    if (silent || ids.isEmpty) return;
    final loop = ids.any((id) => orders[id] == null || orders[id]!['status'] == 'pending');
    if (loop == _loop) return;
    _loop = loop;
    OrderSound.start(loop: loop);
  }

  @override
  Future<void> load() async {
    if (accepting != null) return;
    if (_loading) {
      _again = true;
      return;
    }
    _loading = true;
    try {
      // عدة طلبات: طلب واحد للخادم يكفي لحالتها، والتفاصيل تُجلب مرة لكل طلب
      final rows = ids.length > 1 ? {for (final o in ((await api('/orders?status=pending'))['data'] as List).cast<J>()) o['id'] as int: o} : <int, J>{};
      for (final id in [...ids]) {
        final row = rows[id];
        final o = row != null && orders[id] != null ? {...orders[id]!, ...row} : (await api('/orders/$id'))['data'] as J;
        if (!mounted) return;
        if (accepting != null || !ids.contains(id)) continue;
        // رد عليه زميل أو ألغاه الزبون؛ أما المقبول تلقائياً فيبقى معروضاً حتى يراه الموظف
        if (o['status'] == 'pending') {
          _wasPending.add(id);
        } else if (_wasPending.contains(id) || o['status'] != 'accepted') {
          remove(id);
          if (!mounted || ids.isEmpty) return;
          continue;
        }
        setState(() {
          orders[id] = o;
          failed = false;
        });
      }
      _ring();
    } catch (_) {
      safeSet(() => failed = true);
    } finally {
      _loading = false;
      if (_again && mounted) {
        _again = false;
        load();
      }
    }
  }

  void remove(int id) {
    if (!mounted) return;
    OrderAlerts.waiting.value = [for (final o in OrderAlerts.waiting.value) if (o['id'] != id) o];
    final rest = [for (final x in ids) if (x != id) x];
    if (rest.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    orders.remove(id);
    _known = rest.length;
    OrderAlerts.queue.value = rest;
    _ring();
  }

  /// «لاحقاً»: تسكت النغمة، ويبقى ما ينتظر رد المتجر في شريط الشاشة الرئيسية.
  void later() {
    OrderAlerts.waiting.value = [for (final id in ids) if (orders[id] != null && OrderAlerts.answerable(orders[id]!)) orders[id]!];
    Navigator.of(context).pop();
  }

  Future<void> accept(int id) async {
    setState(() => accepting = id);
    if (ids.length == 1) {
      _loop = null;
      OrderSound.stop();
    }
    try {
      await api('/orders/$id/status', method: 'PATCH', body: {'status': 'accepted', 'notify': true});
      safeSet(() => accepting = null);
      if (mounted) flashDone(Navigator.of(context));
      remove(id);
    } catch (e) {
      safeSet(() => accepting = null);
      if (mounted) await notify(context, t('خطأ'), e is ApiError ? e.message : t('حدث خطأ.'));
    }
  }

  void view(int id) {
    final nav = Navigator.of(context);
    later();
    nav.push(MaterialPageRoute<void>(builder: (_) => OrderScreen(id: id)));
  }

  int _minutes(J? o) => math.max(0, DateTime.now().difference(DateTime.tryParse('${o?['created_at']}') ?? DateTime.now()).inMinutes);

  /// نفس توقيت التذكيرات: برتقالي بعد 3 دقائق وأحمر بعد 7.
  Widget _wait(J? o) {
    final m = _minutes(o), late = m >= 7;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(color: late ? const Color(0xFFFEE2E2) : m >= 3 ? const Color(0xFFFFEDD5) : const Color(0xFFD1FAE5), borderRadius: BorderRadius.circular(99)),
      child: Text(
        m < 1 ? t('الآن') : m < 60 ? t('منذ {n} د', {'n': m}) : t('منذ {n} س', {'n': m ~/ 60}),
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: late ? const Color(0xFF991B1B) : m >= 3 ? const Color(0xFF9A3412) : C.primaryDark),
      ),
    );
  }

  Widget _row(int id) {
    final o = orders[id];
    if (o == null) return const CardBox(children: [Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)))]);
    final pending = o['status'] == 'pending', online = o['awaiting_online_payment'] == true;
    final items = ((o['items'] as List?) ?? []).cast<J>().map((it) => '\u2068${it['quantity']} × ${it['name']}\u2069').join('، ');
    return CardBox(gap: 6, children: [
      InkWell(
        onTap: accepting == null ? () => view(id) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('#${o['number']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(width: 8),
            Expanded(child: Text(customerName(o['customer'] as J?), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            Text(money(n(o['total']), auth.currency), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: C.primaryDark)),
          ]),
          const SizedBox(height: 6),
          Row(children: [_wait(o), const SizedBox(width: 8), Expanded(child: Text(fulfillmentText(o, short: true), maxLines: 1, overflow: TextOverflow.ellipsis))]),
          const SizedBox(height: 6),
          Text(items, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: C.muted)),
          if ('${o['notes'] ?? ''}'.isNotEmpty) Text(t('ملاحظات: {notes}', {'notes': '${o['notes']}'}), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: C.muted)),
        ]),
      ),
      if (!pending)
        Text(t('قُبل تلقائياً'), style: const TextStyle(color: C.primaryDark, fontWeight: FontWeight.w700))
      else if (online)
        Text(t('💳 بانتظار الدفع الإلكتروني، ثم يمكنك قبوله.'), style: const TextStyle(color: Color(0xFFB45309)))
      else if (o['awaiting_payment_check'] == true)
        Text(t('🧾 يظهر زر القبول بعد أن تؤكد وصول الدفعة من قسم الدفع.'), style: const TextStyle(color: Color(0xFFB45309)))
      else
        _Big(t('قبول'), accepting == null ? () => accept(id) : null, fill: const Color(0xFFFBBF24), text: const Color(0xFF1C1917), loading: accepting == id, height: 46),
    ]);
  }

  Widget _many(BuildContext context) {
    // الأقدم أولاً، وما لم تُحمّل تفاصيله بعد في الآخر
    final sorted = [...ids]..sort((a, b) => '${orders[a]?['created_at'] ?? '~'}'.compareTo('${orders[b]?['created_at'] ?? '~'}'));
    return Scaffold(
      backgroundColor: const Color(0xFF064E3B),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const RingingBell(size: 30),
              const SizedBox(width: 10),
              Flexible(child: Text(t('{n} طلبات جديدة', {'n': ids.length}), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800))),
            ]),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              itemCount: sorted.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) => Appear(key: ValueKey(sorted[i]), index: i, seen: _shown, id: sorted[i], child: _row(sorted[i])),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: _Big(t('لاحقاً'), accepting == null ? later : null, fill: Colors.white, text: const Color(0xFF064E3B), height: 50),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ids.length > 1) return _many(context);
    final id = ids.firstOrNull, o = orders[id];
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
                      const RingingBell(size: 64),
                      const SizedBox(height: 12),
                      Text(o == null ? t('طلب جديد') : '${t('طلب جديد')} #${o['number']}', textAlign: TextAlign.center, style: white.copyWith(fontSize: 30, fontWeight: FontWeight.w800)),
                      if (o != null) Padding(padding: const EdgeInsets.only(top: 8), child: _wait(o)),
                      const SizedBox(height: 20),
                      if (o == null)
                        failed ? Text(t('تعذر تحميل الطلب. نعيد المحاولة…'), style: white) : const CircularProgressIndicator(color: Colors.white)
                      else
                        Appear(key: ValueKey(id), child: CardBox(gap: 10, children: [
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
                          if (pending && o['awaiting_payment_check'] == true) Text(t('🧾 يظهر زر القبول بعد أن تؤكد وصول الدفعة من قسم الدفع.'), style: const TextStyle(color: Color(0xFFB45309))),
                          if (pending && online) Text(t('💳 بانتظار الدفع الإلكتروني، ثم يمكنك قبوله.'), style: const TextStyle(color: Color(0xFFB45309))),
                        ])),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (pending && !online && o?['awaiting_payment_check'] != true) ...[
                _Big(t('قبول الطلب'), accepting != null || id == null ? null : () => accept(id), fill: const Color(0xFFFBBF24), text: const Color(0xFF1C1917), loading: accepting != null),
                const SizedBox(height: 10),
              ],
              _Big(t('عرض الطلب'), accepting != null || id == null ? null : () => view(id), fill: Colors.white, text: const Color(0xFF064E3B)),
              TextButton(onPressed: accepting != null ? null : later, child: Text(t('لاحقاً'), style: white.copyWith(fontSize: 16))),
            ]),
          ),
        ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.title, this.onTap, {required this.fill, required this.text, this.loading = false, this.height = 56});
  final String title;
  final VoidCallback? onTap;
  final Color fill, text;
  final bool loading;
  final double height;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: height,
        child: Press(enabled: onTap != null, child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: fill, foregroundColor: text, disabledBackgroundColor: fill.withValues(alpha: .6), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          onPressed: onTap,
          child: loading ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: text)) : Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        )),
      );
}

/// «3 طلبات تنتظر ردك»: فوق شريط التنقل، ولا يختفي حتى الرد عليها.
class WaitingOrdersBar extends StatelessWidget {
  const WaitingOrdersBar({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: OrderAlerts.waiting,
        builder: (_, rows, _) => AnimatedSize(duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic, alignment: Alignment.topCenter, child: rows.isEmpty
            ? const SizedBox.shrink()
            : Material(
                color: const Color(0xFF064E3B),
                child: InkWell(
                  onTap: OrderAlerts.openWaiting,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                    child: Row(children: [
                      Bump(value: rows.length, swing: true, child: const Icon(Icons.notifications_active, color: Color(0xFFFBBF24), size: 22)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(rows.length == 1 ? t('طلب واحد ينتظر ردك') : t('{n} طلبات تنتظر ردك', {'n': rows.length}), style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700))),
                      Text(t('عرض'), style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 15, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ),
              )),
      );
}
