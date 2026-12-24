import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core.dart';
import '../motion.dart';
import '../order_alert.dart';
import '../push.dart';
import '../ui.dart';
import 'conversations.dart';
import 'home.dart';
import 'notifications.dart';
import 'orders.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends PollState<Shell> {
  int index = 0;
  J? stats;
  int? lastSeen;

  @override
  Duration get every => const Duration(seconds: 15);

  @override
  Future<void> load() async {
    PushService.flush(); // إشعار ضُغط عليه والتطبيق مغلق: افتح الطلب الآن بعد الدخول
    try {
      final s = await api('/stats');
      safeSet(() => stats = s);
      if (!OrderAlerts.isOpen) {
        final rows = ((s['pending_orders'] as int?) ?? 0) > 0 ? ((await api('/orders?status=pending'))['data'] as List).cast<J>() : <J>[];
        if (!OrderAlerts.isOpen) OrderAlerts.setWaiting(rows);
      }
    } catch (_) {}
    // تنبيه محلي لكل إشعار جديد
    try {
      final latest = (((await api('/notifications'))['data']) as List).cast<J>();
      if (latest.isEmpty) return;
      final newest = latest.first['id'] as int;
      if (lastSeen != null && newest > lastSeen!) {
        for (final x in latest.where((x) => (x['id'] as int) > lastSeen! && x['read'] != true).toList().reversed) {
          final isNew = const ['order_new', 'order_waiting'].contains(x['kind']);
          if (isNew && x['target_id'] is int && OrderAlerts.add(x['target_id'] as int)) continue;
          await LocalAlerts.show('${x['icon']} ${x['title']}', x['body'] as String?, payload: '${x['target_type']}:${x['target_id']}', order: isNew);
        }
      }
      lastSeen = newest > (lastSeen ?? 0) ? newest : lastSeen;
    } catch (_) {}
  }

  void go(int i) {
    if (i == index) return;
    HapticFeedback.selectionClick();
    setState(() => index = i);
  }

  Widget badge(int? count, Widget icon) => Bump(value: count, child: count == null || count == 0 ? icon : Badge(label: Text('$count'), child: icon));

  @override
  Widget build(BuildContext context) {
    final titles = [t('الرئيسية'), t('المحادثات'), t('الطلبات'), t('الإشعارات')];
    return Scaffold(
      appBar: AppBar(title: Text(titles[index]), actions: const [LogoutButton()]),
      body: IndexedStack(index: index, children: [
        for (final (i, tab) in [Home(onGo: go), const ConversationsTab(), const OrdersTab(), const NotificationsTab()].indexed) TabEnter(active: i == index, child: tab),
      ]),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        const WaitingOrdersBar(),
        NavigationBar(
        selectedIndex: index,
        onDestinationSelected: go,
        destinations: [
          NavigationDestination(icon: const Text('🏠', style: TextStyle(fontSize: 20)), label: titles[0]),
          NavigationDestination(icon: badge(stats?['needs_human'] as int?, const Text('💬', style: TextStyle(fontSize: 20))), label: titles[1]),
          NavigationDestination(icon: badge(stats?['pending_orders'] as int?, const Text('🧾', style: TextStyle(fontSize: 20))), label: titles[2]),
          NavigationDestination(icon: badge(stats?['unread_notifications'] as int?, const Text('🔔', style: TextStyle(fontSize: 20))), label: titles[3]),
        ],
        ),
      ]),
    );
  }
}
