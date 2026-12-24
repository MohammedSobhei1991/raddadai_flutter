import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:raddad_merchant/auth.dart';
import 'package:raddad_merchant/core.dart';
import 'package:raddad_merchant/motion.dart';
import 'package:raddad_merchant/screens/login.dart';
import 'package:raddad_merchant/screens/orders.dart';
import 'package:raddad_merchant/screens/shell.dart';
import 'package:raddad_merchant/ui.dart';

const shots = String.fromEnvironment('SHOTS');
Future<void> shot(String name) async {
  if (shots.isNotEmpty) await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$shots/$name.png')));
}

List<J> rows = [];
J stats = {};
final client = MockClient((r) async {
  final p = r.url.path;
  final body = p.endsWith('/stats')
      ? stats
      : p.endsWith('/orders')
          ? {'data': rows, 'counts': {'': rows.length}}
          : p.endsWith('/user') || p.endsWith('/me')
              ? {'user': auth.user, 'merchant': auth.merchant}
              : {'data': []};
  return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
});
J row(int id) => {'id': id, 'number': id, 'status': 'delivered', 'fulfillment': 'pickup', 'total': 43, 'items_count': 2, 'customer': {'name': 'سعيد $id'}, 'created_at': DateTime.now().toIso8601String()};

Future<void> show(WidgetTester tester, Widget home, {bool reduce = false}) async {
  tester.view.physicalSize = const Size(780, 1600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(useMaterial3: true, fontFamily: 'CoconNextArabic', colorScheme: ColorScheme.fromSeed(seedColor: C.primary, primary: C.primary), scaffoldBackgroundColor: C.bg),
    builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: reduce), child: Directionality(textDirection: TextDirection.rtl, child: child!)),
    home: home,
  ));
}

Future<void> net(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.pump();
}

double opacityOf(WidgetTester tester, String text) => tester.widgetList<Opacity>(find.ancestor(of: find.text(text), matching: find.byType(Opacity))).fold(1, (a, o) => a * o.opacity);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await (FontLoader('CoconNextArabic')..addFont(rootBundle.load('assets/fonts/cocon-next-arabic.ttf'))).load();
    l10n.locale = 'ar';
    auth.user = {'name': 'سامر', 'merchant': {'currency': 'ILS', 'name': 'حلويات النخيل', 'status': 'active', 'plan_label': 'الأساسية', 'listed_on_platform': true}};
  });
  setUp(() {
    rows = [for (var i = 40; i > 34; i--) row(i)];
    stats = {'orders_today': 12, 'sales_today': 1345.5, 'pending_orders': 3, 'needs_human': 1, 'unread_notifications': 2, 'currency': 'ILS', 'bot_enabled': true, 'hours': {'open': true}};
  });

  void screenTest(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) => http.runWithClient(() async {
        await body(tester);
        await tester.pumpWidget(const SizedBox());
      }, () => client));

  screenTest('الأرقام تعدّ وتنتهي بالقيمة نفسها، ثم تنتقل من القديمة إلى الجديدة', (tester) async {
    String f(num v) => money(v, 'ILS');
    await show(tester, CountUp(1345.5, format: f));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1345.50 ILS'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('1345.50 ILS'), findsOneWidget);
    await show(tester, CountUp(1400, format: f));
    await tester.pumpAndSettle();
    expect(find.text('1400.00 ILS'), findsOneWidget);
  });

  screenTest('الطلبات: هيكل لامع، ثم تظهر تباعاً، ولا تعيد الحركة مع التحديث إلا للجديد', (tester) async {
    await show(tester, const Scaffold(body: OrdersTab()));
    expect(find.byType(Skeleton), findsOneWidget);
    await shot('orders_loading');
    await net(tester);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(Skeleton), findsNothing);
    expect(opacityOf(tester, '#35 · سعيد 35'), lessThan(.5));
    await shot('orders_mid');
    await tester.pump(const Duration(seconds: 1));
    expect(opacityOf(tester, '#35 · سعيد 35'), 1);
    rows = [row(41), ...rows];
    await tester.pump(const Duration(seconds: 10));
    await net(tester);
    expect(opacityOf(tester, '#41 · سعيد 41'), lessThan(.5));
    expect(opacityOf(tester, '#40 · سعيد 40'), 1);
    await tester.pump(const Duration(seconds: 1));
    expect(opacityOf(tester, '#41 · سعيد 41'), 1);
  });

  screenTest('«تقليل الحركة» في الجهاز: يظهر كل شيء فوراً', (tester) async {
    await show(tester, const Scaffold(body: OrdersTab()), reduce: true);
    await net(tester);
    expect(opacityOf(tester, '#35 · سعيد 35'), 1);
    await show(tester, CountUp(7, format: (v) => '$v'), reduce: true);
    expect(find.text('7'), findsOneWidget);
  });

  screenTest('الشاشة الرئيسية والتنقل بين التبويبات', (tester) async {
    await show(tester, const Shell());
    await net(tester);
    await tester.pump(const Duration(milliseconds: 250));
    await shot('home_mid');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1345.50 ILS'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    await shot('home');
    await tester.tap(find.text('🧾'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('#40 · سعيد 40').hitTestable(), findsOneWidget);
    await shot('orders');
  });

  screenTest('رسالة النجاح تظهر بعلامة الصح وتغلق بزرها', (tester) async {
    await show(tester, Scaffold(body: Builder(builder: (c) => Btn('جرّب', () => success(c, 'تم تحديث الطلب.')))));
    await tester.tap(find.text('جرّب'));
    await tester.pumpAndSettle();
    expect(find.byType(DoneMark), findsOneWidget);
    expect(find.text('تم تحديث الطلب.'), findsOneWidget);
    await shot('done');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(DoneMark), findsNothing);
  });

  screenTest('شاشة الدخول', (tester) async {
    await show(tester, const LoginScreen());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('دخول').hitTestable(), findsOneWidget);
  });

  testWidgets('علامة القبول تمر فوق الشاشة وتختفي وحدها ولا تمنع الضغط', (tester) async {
    var taps = 0;
    await show(tester, Scaffold(body: Center(child: Builder(builder: (c) => TextButton(onPressed: () { taps++; flashDone(Navigator.of(c)); }, child: const Text('قبول'))))));
    await tester.tap(find.text('قبول'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('قبول'), warnIfMissed: false);
    expect(taps, 2);
    await tester.pumpAndSettle();
    expect(find.byType(DoneMark), findsNothing);
  });
}
