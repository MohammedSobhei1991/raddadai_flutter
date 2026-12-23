import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:raddad_merchant/auth.dart';
import 'package:raddad_merchant/core.dart';
import 'package:raddad_merchant/order_alert.dart';
import 'package:raddad_merchant/push.dart';
import 'package:raddad_merchant/screens/alert_test.dart';
import 'package:raddad_merchant/screens/order_detail.dart';

final orders = <int, J>{};
final sent = <String>[];
final sound = <String>[];
J pushReply = {'ok': true, 'message': 'x'};

J make(int id, [J over = const {}]) => {
      'id': id, 'number': id, 'status': 'pending', 'fulfillment': 'delivery', 'subtotal': 75, 'delivery_fee': 10, 'discount': 0, 'total': 85, 'payment_method': 'cash', 'payment_status': 'unpaid',
      'delivery_address': 'شارع الجلاء', 'created_at': '2026-12-23T09:33:35Z', 'customer': {'name': 'سامي', 'phone': '+970599000000'},
      'items': [{'name': 'بيتزا خضار', 'quantity': 2, 'unit_price': 30}, {'name': 'بيبسي', 'quantity': 3, 'unit_price': 5}], ...over,
    };

final client = MockClient((r) async {
  final path = r.url.path.replaceFirst('/api/v1', '');
  if (r.method != 'GET') sent.add('$path ${r.body}');
  final id = int.tryParse(path.split('/').elementAtOrNull(2) ?? '');
  Object body = {'reasons': [], 'data': []};
  if (path == '/push-test') body = pushReply;
  if (id != null && orders[id] != null) {
    if (path.endsWith('/status')) orders[id]!['status'] = 'accepted';
    body = {'data': orders[id], 'message': 'ok'};
  }
  return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
});

const shots = String.fromEnvironment('SHOTS');
Future<void> shot(String name) async {
  if (shots.isNotEmpty) await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$shots/$name.png')));
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> app(WidgetTester tester, {String lang = 'ar', Widget? home}) async {
  tester.view.physicalSize = const Size(780, 1600);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  l10n.locale = lang;
  await tester.pumpWidget(MaterialApp(
    navigatorKey: navigatorKey, debugShowCheckedModeBanner: false, locale: Locale(lang), supportedLocales: const [Locale('ar'), Locale('tr'), Locale('en')],
    localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
    theme: ThemeData(useMaterial3: true, fontFamily: 'CoconNextArabic', colorScheme: ColorScheme.fromSeed(seedColor: C.primary, primary: C.primary), scaffoldBackgroundColor: C.bg),
    home: home ?? const Scaffold(body: Text('الرئيسية هنا')),
  ));
  await settle(tester);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await (FontLoader('CoconNextArabic')..addFont(rootBundle.load('assets/fonts/cocon-next-arabic.ttf'))).load();
    auth.user = {'merchant': {'currency': 'ILS'}};
    OrderSound.start = ({required bool loop}) async => sound.add(loop ? 'loop' : 'once');
    OrderSound.stop = () async => sound.add('stop');
  });
  setUp(() {
    OrderAlerts.forget();
    orders..clear()..addAll({7: make(7), 8: make(8)});
    sent.clear();
    sound.clear();
  });

  void t2(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) => http.runWithClient(() async {
        await body(tester);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 21));
      }, () => client));

  for (final lang in ['ar', 'tr']) {
    t2('الطلب الجديد يظهر بنغمة متكررة حتى القبول ($lang)', (tester) async {
      await app(tester, lang: lang);
      expect(OrderAlerts.add(7), true);
      expect(OrderAlerts.add(7), true); // نفس الطلب من FCM ومن التحديث الدوري
      await settle(tester);
      expect(OrderAlerts.queue.value, [7]);
      expect(find.textContaining('#7'), findsOneWidget);
      expect(sound, ['loop']);
      await shot('alert_$lang');
      await tester.tap(find.text(t('قبول الطلب')));
      await settle(tester);
      expect(sent.single, contains('/orders/7/status {"status":"accepted"'));
      expect(find.byType(OrderAlertScreen), findsNothing);
      expect(sound.last, 'stop');
    });
  }

  t2('طلبان معاً: يعرضهما واحداً بعد الآخر', (tester) async {
    await app(tester);
    OrderAlerts.add(7);
    OrderAlerts.add(8);
    await settle(tester);
    expect(find.text(t('ومعه {n} طلبات أخرى', {'n': 1})), findsOneWidget);
    await tester.tap(find.text('قبول الطلب'));
    await settle(tester);
    expect(find.textContaining('#8'), findsOneWidget);
    expect(sound.last, 'loop');
    await tester.tap(find.text('لاحقاً'));
    await settle(tester);
    expect(find.byType(OrderAlertScreen), findsNothing);
    expect(sent.length, 1);
  });

  t2('يُغلق وحده إن رد عليه زميل، ويبقى المقبول تلقائياً بنغمة واحدة', (tester) async {
    await app(tester);
    OrderAlerts.add(7);
    await settle(tester);
    orders[7]!['status'] = 'accepted';
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    expect(find.byType(OrderAlertScreen), findsNothing);

    orders[8]!['status'] = 'accepted';
    OrderAlerts.add(8);
    await settle(tester);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text('قُبل تلقائياً'), findsOneWidget);
    expect(find.text('قبول الطلب'), findsNothing);
    expect(sound.last, 'once');
    await tester.tap(find.text('عرض الطلب'));
    await settle(tester);
    expect(find.byType(OrderScreen), findsOneWidget);
  });

  t2('والتطبيق في الخلفية لا تُفتح الشاشة', (tester) async {
    await app(tester);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(OrderAlerts.add(7), false);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
  });

  t2('تجربة التنبيه توضح النتيجة', (tester) async {
    PushProblem? problem = PushProblem.denied;
    await app(tester, home: AlertTestScreen(check: () async => problem));
    Future<void> tapSend() async {
      await tester.tap(find.text('أرسل تنبيهاً تجريبياً'));
      await settle(tester);
    }

    await tapSend();
    expect(find.textContaining('الإشعارات مغلقة لهذا التطبيق'), findsOneWidget);
    expect(sent, isEmpty);
    await shot('test_denied');

    problem = null;
    pushReply = {'ok': false, 'message': 'رمز THIRD_PARTY'};
    await tapSend();
    expect(find.text('رمز THIRD_PARTY'), findsOneWidget);

    pushReply = {'ok': true, 'message': 'x'};
    await tester.tap(find.byType(InkWell).last);
    await settle(tester);
    PushService.testArrived.value++;
    await tester.pump();
    expect(find.textContaining('وصل التنبيه. إن لم'), findsOneWidget);
    await shot('test_ok');

    await tapSend();
    await tester.pump(const Duration(seconds: 21));
    expect(find.textContaining('ولم يصل خلال 20 ثانية'), findsOneWidget);
  });

  test('النغمة موجودة في أندرويد وآيفون والتطبيق', () {
    for (final f in ['assets/sounds/new_order.wav', 'android/app/src/main/res/raw/new_order.wav', 'ios/Runner/new_order.wav']) {
      expect(File(f).lengthSync(), greaterThan(100000));
    }
    expect(File('android/app/src/main/res/raw/keep.xml').readAsStringSync(), contains('@raw/new_order'));
  });
}
