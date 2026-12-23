import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core.dart';
import '../ui.dart';

/// صورة وصل التحويل في تفاصيل الطلب؛ الضغط عليها يفتحها كاملة مع التكبير بالأصابع.
class ReceiptImage extends StatelessWidget {
  const ReceiptImage({super.key, required this.bytes, required this.failed});
  final Uint8List? bytes;
  final bool failed;

  Widget _message(String text) => SizedBox(height: 80, child: Center(child: Text(text, style: const TextStyle(color: C.muted))));

  @override
  Widget build(BuildContext context) {
    final data = bytes;
    if (data == null) return failed ? _message(t('تعذر تحميل صورة الوصل.')) : _message(t('جاري التحميل…'));
    return Semantics(
      button: true,
      label: t('اضغط على الصورة لتكبيرها'),
      child: GestureDetector(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiptScreen(bytes: data))),
        child: Column(children: [
          Container(
            width: double.infinity,
            height: 260,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: C.bg, border: Border.all(color: C.border), borderRadius: BorderRadius.circular(10)),
            child: Image.memory(data, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, __, ___) => _message(t('تعذر تحميل صورة الوصل.'))),
          ),
          const SizedBox(height: 4),
          ExcludeSemantics(child: Text(t('اضغط على الصورة لتكبيرها'), style: const TextStyle(color: C.muted, fontSize: 12))),
        ]),
      ),
    );
  }
}

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key, required this.bytes});
  final Uint8List bytes;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: Text(t('صورة وصل التحويل'))),
        body: InteractiveViewer(maxScale: 6, child: SizedBox.expand(child: Image.memory(bytes, fit: BoxFit.contain))),
      );
}

/// يعيد سبب رفض الوصل (قد يكون فارغاً)، أو null إن تراجع.
class RejectReceiptDialog extends StatefulWidget {
  const RejectReceiptDialog({super.key});
  @override
  State<RejectReceiptDialog> createState() => _RejectReceiptDialogState();
}

class _RejectReceiptDialogState extends State<RejectReceiptDialog> {
  final reason = TextEditingController();

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(t('رفض الوصل')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('سيُطلب من العميل إرسال وصل جديد.')),
            const SizedBox(height: 12),
            TextField(controller: reason, maxLength: 200, decoration: inputDeco(hint: t('سبب الرفض (اختياري، يصل للعميل)'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(t('إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(context, reason.text.trim()), child: Text(t('رفض الوصل'), style: const TextStyle(color: C.danger))),
        ],
      );
}
