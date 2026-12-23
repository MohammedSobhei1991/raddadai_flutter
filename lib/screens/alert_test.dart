import 'dart:async';

import 'package:flutter/material.dart';

import '../core.dart';
import '../push.dart';
import '../ui.dart';

/// «جرّب التنبيه»: إشعار حقيقي عبر الخادم وFirebase إلى هذا الهاتف، ويوضح السبب إن لم يصل.
class AlertTestScreen extends StatefulWidget {
  const AlertTestScreen({super.key, this.check = PushService.check});
  final Future<PushProblem?> Function() check;
  @override
  State<AlertTestScreen> createState() => _AlertTestScreenState();
}

class _AlertTestScreenState extends State<AlertTestScreen> {
  bool busy = false;
  bool? good;
  String? result;
  Timer? timeout;

  @override
  void initState() {
    super.initState();
    PushService.testArrived.addListener(arrived);
  }

  @override
  void dispose() {
    PushService.testArrived.removeListener(arrived);
    timeout?.cancel();
    super.dispose();
  }

  void finish(bool ok, String text) {
    timeout?.cancel();
    if (!mounted) return;
    setState(() {
      busy = false;
      good = ok;
      result = text;
    });
  }

  void arrived() => finish(true, t('✅ وصل التنبيه. إن لم تسمع النغمة فارفع الصوت وأوقف الوضع الصامت.'));

  Future<void> send() async {
    setState(() {
      busy = true;
      good = null;
      result = t('ننتظر وصول التنبيه…');
    });
    final problem = await widget.check();
    if (!mounted) return;
    if (problem != null) {
      return finish(false, switch (problem) {
        PushProblem.denied => t('الإشعارات مغلقة لهذا التطبيق. افتح إعدادات الهاتف، ثم التطبيقات، ثم رداد، وفعّل الإشعارات.'),
        PushProblem.token => t('تعذر تسجيل هذا الهاتف للإشعارات. تأكد من الإنترنت ثم جرّب مرة أخرى.'),
        PushProblem.setup => t('هذه النسخة من التطبيق بلا خدمة إشعارات. ثبّت النسخة الأخيرة.'),
      });
    }
    timeout = Timer(const Duration(seconds: 20), () => finish(false, t('أُرسل التنبيه ولم يصل خلال 20 ثانية. تأكد من الإنترنت ثم جرّب مرة أخرى.')));
    try {
      final r = await api('/push-test', method: 'POST', body: {'token': PushService.token ?? ''});
      if (r['ok'] != true) finish(false, '${r['message']}');
    } on ApiError catch (e) {
      finish(false, e.message);
    } catch (_) {
      finish(false, t('حدث خطأ.'));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(t('تجربة التنبيه'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          CardBox(gap: 12, children: [
            Text(t('نرسل إلى هذا الهاتف تنبيهاً حقيقياً بنغمة الطلب الجديد. ارفع الصوت أولاً.')),
            Btn(t('أرسل تنبيهاً تجريبياً'), busy ? null : send, loading: busy),
            if (result != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: good == null ? const Color(0xFFF0F9FF) : (good! ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(result!, style: TextStyle(color: good == null ? const Color(0xFF075985) : (good! ? const Color(0xFF065F46) : const Color(0xFF991B1B)), fontWeight: FontWeight.w600)),
              ),
          ]),
          const SizedBox(height: 14),
          CardBox(gap: 10, children: [
            Text(t('حتى لا يفوتك طلب'), style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(t('• إن لم تردّ على الطلب نذكّرك بعد 3 دقائق ثم بعد 7 دقائق.')),
            Text(t('• أبقِ صوت الإشعارات مرتفعاً، ولا تستخدم الوضع الصامت وقت العمل.')),
            Text(t('• في أندرويد (خصوصاً شاومي وهواوي وأوبو): إعدادات الهاتف، التطبيقات، رداد، البطارية، واختر «بلا قيود»، وفعّل التشغيل التلقائي إن وُجد.')),
          ]),
        ]),
      );
}
