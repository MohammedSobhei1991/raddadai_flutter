import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart';
import '../motion.dart';
import '../ui.dart';

/// منتجات المطعم: «نفد الصنف» بضغطة (يخفيه عن البوت والعملاء) وإعادته متوفراً.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key});
  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  List<J>? products;
  String currency = '';
  String query = '';
  bool failed = false;
  final busy = <int>{};
  final seen = <Object>{};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final res = await api('/products');
      if (!mounted) return;
      setState(() {
        currency = '${res['currency'] ?? ''}';
        products = (res['products'] as List).cast<J>();
        failed = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => failed = true);
      notify(context, t('خطأ'), e.message);
    }
  }

  Future<void> setAvailable(J p, bool value) async {
    HapticFeedback.lightImpact();
    final id = p['id'] as int;
    setState(() {
      busy.add(id);
      p['available'] = value;
    });
    try {
      await api('/products/$id/availability', method: 'PATCH', body: {'available': value});
    } on ApiError catch (e) {
      if (mounted) {
        setState(() => p['available'] = !value);
        notify(context, t('خطأ'), e.message);
      }
    }
    if (mounted) setState(() => busy.remove(id));
  }

  @override
  Widget build(BuildContext context) {
    final list = products;
    final shown = list?.where((p) => query.isEmpty || '${p['name']}'.contains(query)).toList();
    final soldOut = list?.where((p) => p['available'] != true).length ?? 0;
    return Directionality(
      textDirection: l10n.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(title: Text(t('المنتجات')), backgroundColor: C.card, foregroundColor: C.text, elevation: 0),
        body: list == null
            ? (failed ? Empty(t('تعذر تحميل المنتجات.')) : const SingleChildScrollView(child: Skeleton(rows: 9)))
            : Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: TextField(decoration: inputDeco(hint: t('بحث…')), onChanged: (v) => setState(() => query = v.trim())),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(soldOut > 0 ? t('{n} صنف نافد', {'n': soldOut}) : t('كل الأصناف متوفرة'), style: const TextStyle(color: C.muted, fontSize: 13)),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: load,
                    child: shown!.isEmpty
                        ? ListView(children: [Empty(t('لا توجد منتجات.'))])
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                            itemCount: shown.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final p = shown[i];
                              final on = p['available'] == true;
                              return Appear(key: ValueKey(p['id']), index: i, seen: seen, id: p['id'] as Object, child: CardBox(gap: 0, border: on ? C.border : const Color(0xFFFCD34D), children: [
                                Row(children: [
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text('${p['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: on ? C.text : C.muted)),
                                      Text('${money(n(p['price']), currency)}${p['category'] != null ? ' · ${p['category']}' : ''}${p['has_options'] == true ? ' · ${t('له خيارات')}' : ''}', style: const TextStyle(color: C.muted, fontSize: 12)),
                                    ]),
                                  ),
                                  Text(on ? t('متوفر') : t('نفد'), style: TextStyle(fontSize: 12, color: on ? C.primary : const Color(0xFF92400E))),
                                  Switch(value: on, activeColor: C.primary, onChanged: busy.contains(p['id']) ? null : (v) => setAvailable(p, v)),
                                ]),
                              ]));
                            },
                          ),
                  ),
                ),
              ]),
      ),
    );
  }
}
