import 'package:flutter/material.dart';

import '../core.dart';
import '../ui.dart';

/// إدارة أسباب رفض الطلب الخاصة بالمطعم (تظهر في القائمة المنسدلة عند الرفض).
class RejectionReasonsScreen extends StatefulWidget {
  const RejectionReasonsScreen({super.key});
  @override
  State<RejectionReasonsScreen> createState() => _RejectionReasonsScreenState();
}

class _RejectionReasonsScreenState extends State<RejectionReasonsScreen> {
  List<J>? reasons;
  bool custom = false, busy = false;
  final newText = TextEditingController();

  @override
  void initState() {
    super.initState();
    call('/rejection-reasons');
  }

  @override
  void dispose() {
    newText.dispose();
    super.dispose();
  }

  Future<void> call(String path, {String method = 'GET', Object? body}) async {
    setState(() => busy = true);
    try {
      final res = await api(path, method: method, body: body);
      if (!mounted) return;
      setState(() {
        custom = res['custom'] == true;
        reasons = (res['reasons'] as List).cast<J>();
      });
    } on ApiError catch (e) {
      if (mounted) notify(context, t('خطأ'), e.message);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> add() async {
    final text = newText.text.trim();
    if (text.isEmpty) return;
    await call('/rejection-reasons', method: 'POST', body: {'text': text, 'keep_defaults': true});
    if (mounted && reasons != null && reasons!.any((r) => r['text'] == text)) newText.clear();
  }

  Future<void> move(int from, int by) async {
    final ids = [for (final r in reasons!) r['id']];
    ids.insert(from + by, ids.removeAt(from));
    await call('/rejection-reasons/order', method: 'PATCH', body: {'ids': ids});
  }

  Future<void> edit(J r) async {
    final c = TextEditingController(text: '${r['text']}');
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('تعديل السبب')),
        content: TextField(controller: c, maxLength: 150, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(t('حفظ'))),
        ],
      ),
    );
    c.dispose();
    if (value != null && value.isNotEmpty && value != r['text']) await call('/rejection-reasons/${r['id']}', method: 'PATCH', body: {'text': value});
  }

  Widget arrow(IconData icon, String label, VoidCallback? onTap) => IconButton(
        icon: Icon(icon, size: 22),
        tooltip: label,
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 36),
        padding: EdgeInsets.zero,
      );

  @override
  Widget build(BuildContext context) {
    final list = reasons;
    return Directionality(
      textDirection: l10n.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(title: Text(t('أسباب رفض الطلب')), backgroundColor: C.card, foregroundColor: C.text, elevation: 0),
        body: list == null
            ? const Center(child: CircularProgressIndicator(color: C.primary))
            : ListView(padding: const EdgeInsets.all(16), children: [
                Text(t('تظهر هذه الأسباب في قائمة منسدلة عند رفض طلب، ويصل السبب المختار للعميل.'), style: const TextStyle(color: C.muted, fontSize: 13)),
                const SizedBox(height: 12),
                CardBox(gap: 8, children: [
                  Text(t('سبب جديد'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextField(controller: newText, maxLength: 150, decoration: inputDeco(hint: t('مثال: لا نوصّل بعد الساعة 11 مساءً'))),
                  Btn(t('إضافة'), busy ? null : add, loading: busy),
                  Text(t('السبب الذي تكتبه يصل للعميل كما هو، بلا ترجمة.'), style: const TextStyle(color: C.muted, fontSize: 12)),
                ]),
                const SizedBox(height: 12),
                if (!custom) ...[
                  Text(t('تستخدم الآن الأسباب الافتراضية'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  for (final r in list) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('• ${r['text']}', style: const TextStyle(color: C.muted))),
                  const SizedBox(height: 8),
                  Btn(t('تخصيص الأسباب (نسخ الافتراضية لتعدّلها)'), busy ? null : () => call('/rejection-reasons/customize', method: 'POST'), outline: true),
                ] else ...[
                  Text(t('رتّبها بالأسهم ليكون الأكثر استعمالاً في الأعلى.'), style: const TextStyle(color: C.muted, fontSize: 13)),
                  const SizedBox(height: 8),
                  for (final (i, r) in list.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: CardBox(gap: 0, children: [
                        Row(children: [
                          Column(children: [
                            arrow(Icons.keyboard_arrow_up, t('تحريك لأعلى'), busy || i == 0 ? null : () => move(i, -1)),
                            arrow(Icons.keyboard_arrow_down, t('تحريك لأسفل'), busy || i == list.length - 1 ? null : () => move(i, 1)),
                          ]),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${r['text']}'),
                              if (r['ready'] != null) Text(r['ready'] == true ? t('جاهز، يُترجم تلقائياً') : t('خاص بمتجرك'), style: TextStyle(color: r['ready'] == true ? C.muted : C.primary, fontSize: 12)),
                            ]),
                          ),
                          IconButton(icon: const Icon(Icons.edit_outlined, size: 20), onPressed: busy ? null : () => edit(r)),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20, color: C.danger),
                            onPressed: busy ? null : () => confirmAction(context, t('حذف هذا السبب؟'), '${r['text']}', t('حذف'), () => call('/rejection-reasons/${r['id']}', method: 'DELETE'), destructive: true),
                          ),
                        ]),
                      ]),
                    ),
                  const SizedBox(height: 8),
                  Btn(
                    t('↩️ العودة للأسباب الافتراضية'),
                    busy ? null : () => confirmAction(context, t('العودة للأسباب الافتراضية'), t('حذف أسبابك المخصصة والعودة للأسباب الافتراضية؟'), t('نعم'), () => call('/rejection-reasons/reset', method: 'POST')),
                    outline: true,
                  ),
                ],
              ]),
      ),
    );
  }
}
