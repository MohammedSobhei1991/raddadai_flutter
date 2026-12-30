import 'package:flutter/material.dart';

import '../auth.dart';
import '../core.dart';
import '../motion.dart';
import '../ui.dart';
import 'order_detail.dart';

class OrdersTab extends StatefulWidget {
  const OrdersTab({super.key});
  @override
  State<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends PollState<OrdersTab> {
  String filter = '';
  List<J>? items;
  final seen = <Object>{};
  Map counts = {};
  // فروع المتجر: فارغة لمتجر بلا فروع أو لموظف مربوط بفرع
  List<J> branches = [];
  int branch = 0;
  bool askedBranches = false;

  @override
  Duration get every => const Duration(seconds: 10);

  @override
  Future<void> load() async {
    if (!askedBranches) {
      try {
        final b = await api('/branches');
        askedBranches = true;
        if (b['own_branch'] == null) safeSet(() => branches = (b['data'] as List).cast<J>());
      } catch (_) {}
    }
    final query = [if (filter.isNotEmpty) 'status=$filter', if (branch != 0) 'branch=$branch'].join('&');
    final r = await api('/orders${query.isEmpty ? '' : '?$query'}');
    safeSet(() {
      items = ((r['data'] as List?) ?? []).cast<J>();
      counts = (r['counts'] as Map?) ?? {};
    });
  }

  @override
  Widget build(BuildContext context) {
    final filters = [
      ('', t('الكل')),
      ('pending', t('بانتظار القبول')),
      ('cancel_requested', t('⚠️ طلبات إلغاء')),
      ('accepted', t('مقبولة')),
      ('delivered', t('تم التوصيل')),
      ('rejected', t('مرفوضة')),
      ('cancelled', t('ألغاها العميل')),
    ];
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(children: [
        Chips<String>(
          options: [for (final (v, l) in filters) (v, '$l (${counts[v] ?? 0})')],
          value: filter,
          onChange: (v) {
            setState(() {
              filter = v;
              items = null;
              seen.clear();
            });
            load();
          },
        ),
        if (branches.length > 1)
          Chips<int>(
            options: [(0, t('كل الفروع')), for (final b in branches) (b['id'] as int, '🏬 ${b['name']}')],
            value: branch,
            onChange: (v) {
              setState(() {
                branch = v;
                items = null;
                seen.clear();
              });
              load();
            },
          ),
        if (items == null) const Skeleton() else if (items!.isEmpty) Empty(t('لا توجد طلبات.')),
        for (final (i, o) in (items ?? <J>[]).indexed)
          Appear(key: ValueKey(o['id']), index: i, seen: seen, id: o['id'] as Object, child: InkWell(
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OrderScreen(id: o['id'] as int))),
            child: Container(
              color: C.card,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              margin: const EdgeInsets.only(bottom: 1),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('#${o['number']} · ${customerName(o['customer'] as J?)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      '${t('{n} أصناف', {'n': o['items_count'] ?? 0})} · ${fulfillmentText(o, short: true)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: C.muted, fontSize: 13),
                    ),
                    if (o['branch'] != null) Text('🏬 ${(o['branch'] as J)['name']}', style: const TextStyle(color: C.muted, fontSize: 12)),
                  ]),
                ),
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(money(n(o['total']), auth.currency), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Badge2(orderTone('${o['status']}', '${o['fulfillment']}', out: o['out_for_delivery_at'] != null)),
                  // وصل ينتظر التحقق: أهم ما يحتاج المتجر رؤيته من القائمة
                  if (o['payment_status'] == 'proof_sent' && o['can_confirm_payment'] == true) ...[const SizedBox(height: 4), Badge2(Tone(t('🧾 وصل للمراجعة'), const Color(0xFFE0F2FE), const Color(0xFF075985)))],
                  if (o['cancel_requested'] == true) ...[const SizedBox(height: 4), Badge2(Tone(t('⚠️ طلب إلغاء'), const Color(0xFFFEF3C7), const Color(0xFF92400E)))],
                  Text(timeAgo(o['created_at'] as String?), style: const TextStyle(color: C.muted, fontSize: 11)),
                ]),
              ]),
            ),
          )),
      ]),
    );
  }
}
