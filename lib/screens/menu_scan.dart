import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core.dart';
import '../ui.dart';

/// مسح المنيو: صور ← قراءة بالذكاء الاصطناعي على الخادم ← مراجعة وتعديل ← حفظ المحدد.
class MenuScanScreen extends StatefulWidget {
  const MenuScanScreen({super.key});
  @override
  State<MenuScanScreen> createState() => _MenuScanScreenState();
}

class _Row {
  _Row(J item)
      : name = TextEditingController(text: '${item['name']}'),
        category = TextEditingController(text: '${item['category'] ?? ''}'),
        price = TextEditingController(text: n(item['price']) == 0 ? '' : '${n(item['price'])}'),
        exists = item['exists'] == true,
        include = item['exists'] != true;
  final TextEditingController name, category, price;
  final bool exists;
  bool include;
  String description = '';
  void dispose() {
    name.dispose();
    category.dispose();
    price.dispose();
  }
}

class _MenuScanScreenState extends State<MenuScanScreen> {
  static const maxImages = 5;
  final picker = ImagePicker();
  final List<String> images = [];
  List<_Row>? rows;
  bool busy = false;

  @override
  void dispose() {
    for (final r in rows ?? const <_Row>[]) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> addImages(ImageSource source) async {
    try {
      if (source == ImageSource.camera) {
        final f = await picker.pickImage(source: source, maxWidth: 2400, imageQuality: 85);
        if (f != null) setState(() => images.add(f.path));
      } else {
        final list = await picker.pickMultiImage(maxWidth: 2400, imageQuality: 85);
        setState(() => images.addAll(list.map((f) => f.path)));
      }
      if (images.length > maxImages) setState(() => images.removeRange(maxImages, images.length));
    } catch (_) {
      if (mounted) notify(context, t('خطأ'), t('تعذر الوصول للكاميرا أو الصور. تحقق من أذونات التطبيق.'));
    }
  }

  Future<void> scan() async {
    setState(() => busy = true);
    try {
      final res = await apiUpload('/menu/scan', 'images', images);
      final items = (res['items'] as List).cast<J>();
      for (final r in rows ?? const <_Row>[]) {
        r.dispose();
      }
      setState(() => rows = items.map((i) => _Row(i)..description = '${i['description'] ?? ''}').toList());
    } on ApiError catch (e) {
      if (mounted) notify(context, t('خطأ'), e.message);
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> save() async {
    final chosen = rows!.where((r) => r.include).toList();
    if (chosen.any((r) => r.name.text.trim().isEmpty || double.tryParse(r.price.text.trim().replaceAll(',', '.')) == null)) {
      return notify(context, t('خطأ'), t('أدخل اسماً وسعراً صحيحاً لكل صنف محدد.'));
    }
    setState(() => busy = true);
    try {
      final res = await api('/menu/import', method: 'POST', body: {
        'items': [
          for (final r in chosen)
            {
              'name': r.name.text.trim(),
              'category': r.category.text.trim(),
              'price': double.parse(r.price.text.trim().replaceAll(',', '.')),
              'description': r.description,
            }
        ],
      });
      if (!mounted) return;
      final extra = [
        if (n(res['skipped']) > 0) t('تجاهلنا {n} موجودة مسبقاً.', {'n': n(res['skipped']).toInt()}),
        if (n(res['over_limit']) > 0) t('لم نضف {n} لوصولك حد الباقة.', {'n': n(res['over_limit']).toInt()}),
      ].join(' ');
      await notify(context, t('تم'), '${t('تمت إضافة {n} صنفاً.', {'n': n(res['added']).toInt()})} $extra'.trim());
      if (mounted) Navigator.of(context).pop();
    } on ApiError catch (e) {
      if (mounted) notify(context, t('خطأ'), e.message);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final list = rows;
    return Directionality(
      textDirection: l10n.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(title: Text(t('مسح المنيو')), backgroundColor: C.card, foregroundColor: C.text, elevation: 0),
        body: list == null ? pickStep() : reviewStep(list),
      ),
    );
  }

  Widget pickStep() => ListView(padding: const EdgeInsets.all(16), children: [
        CardBox(gap: 10, children: [
          Text(t('صوّر صفحات المنيو'), style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(t('حتى {n} صور. استخدم إضاءة جيدة وصوّر كل صفحة على حدة لتكون الأسعار واضحة.', {'n': maxImages}), style: const TextStyle(color: C.muted, fontSize: 13)),
          Row(children: [
            Expanded(child: Btn(t('الكاميرا'), busy || images.length >= maxImages ? null : () => addImages(ImageSource.camera))),
            const SizedBox(width: 10),
            Expanded(child: Btn(t('من المعرض'), busy || images.length >= maxImages ? null : () => addImages(ImageSource.gallery), outline: true)),
          ]),
        ]),
        if (images.isNotEmpty) ...[
          const SizedBox(height: 16),
          SizedBox(
            height: 110,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: images.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => Stack(children: [
                ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(File(images[i]), width: 90, height: 110, fit: BoxFit.cover)),
                PositionedDirectional(
                  top: 2,
                  end: 2,
                  child: GestureDetector(
                    onTap: busy ? null : () => setState(() => images.removeAt(i)),
                    child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          Btn(t('قراءة المنيو'), scan, loading: busy),
          if (busy) Padding(padding: const EdgeInsets.only(top: 12), child: Text(t('قد تستغرق القراءة حتى دقيقتين للمنيو الكبير...'), textAlign: TextAlign.center, style: const TextStyle(color: C.muted, fontSize: 13))),
        ],
      ]);

  Widget reviewStep(List<_Row> list) {
    final selected = list.where((r) => r.include).length;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(t('راجع الأصناف وصحّح الأسعار قبل الحفظ ({n} محدد)', {'n': selected}), style: const TextStyle(color: C.muted, fontSize: 13)),
      ),
      Expanded(
        child: ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, i) {
            final r = list[i];
            return CardBox(gap: 8, border: r.exists ? const Color(0xFFFCD34D) : C.border, children: [
              Row(children: [
                Checkbox(value: r.include, activeColor: C.primary, onChanged: (v) => setState(() => r.include = v ?? false)),
                Expanded(child: TextField(controller: r.name, decoration: inputDeco(hint: t('اسم الصنف')))),
              ]),
              Row(children: [
                Expanded(child: TextField(controller: r.category, decoration: inputDeco(hint: t('القسم')))),
                const SizedBox(width: 8),
                SizedBox(width: 100, child: TextField(controller: r.price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: inputDeco(hint: t('السعر')))),
              ]),
              if (r.exists) Text(t('موجود مسبقاً بنفس الاسم، سيُتجاهل.'), style: const TextStyle(color: Color(0xFF92400E), fontSize: 12)),
            ]);
          },
        ),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(child: Btn(t('إعادة المسح'), busy ? null : () => setState(() => rows = null), outline: true)),
            const SizedBox(width: 10),
            Expanded(flex: 2, child: Btn(t('حفظ المحدد'), selected == 0 ? null : save, loading: busy)),
          ]),
        ),
      ),
    ]);
  }
}
