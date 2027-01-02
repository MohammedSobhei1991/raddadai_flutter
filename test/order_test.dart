// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:raddad_merchant/auth.dart';
import 'package:raddad_merchant/core.dart';
import 'package:raddad_merchant/i18n_en.dart';
import 'package:raddad_merchant/i18n_tr.dart';
import 'package:raddad_merchant/screens/order_detail.dart';
import 'package:raddad_merchant/screens/orders.dart';

/// خادم وهمي: لا اتصال حقيقي. الطلبات المرسلة تُجمع في [sent].
final sent = <(String, Map<String, dynamic>)>[];
late J order;
late List<J> reasons;
const companies = [{'id': 5, 'name': 'سريع', 'fee': 7}, {'id': 6, 'name': 'البرق', 'fee': null}];
final receipt = File('assets/logo.png').readAsBytesSync();

J baseOrder([J over = const {}]) => {
      'id': 7, 'number': 20, 'status': 'accepted', 'fulfillment': 'delivery', 'subtotal': 60, 'delivery_fee': 10, 'discount': 0, 'total': 70,
      'payment_method': 'transfer', 'payment_status': 'awaiting', 'can_confirm_payment': true, 'delivery_address': 'شارع الجلاء', 'created_at': '2026-12-23T09:33:35Z',
      'customer': {'name': 'سامي', 'phone': '+970599000000'}, 'items_count': 1, 'items': [{'name': 'بيتزا', 'quantity': 2, 'unit_price': 30}],
      'deposit_amount': 0, 'amount_due': 70, 'has_payment_proof': false, 'payment_reject_reason': null, ...over,
    };

http.Response reply(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

final client = MockClient((r) async {
  final path = r.url.path.replaceFirst('/api/v1', '');
  if (path.endsWith('/proof')) return http.Response.bytes(receipt, 200);
  final body = r.body.isEmpty ? <String, dynamic>{} : jsonDecode(r.body) as J;
  if (r.method != 'GET') sent.add((path, body));
  if (path.startsWith('/rejection-reasons')) return reply({'custom': true, 'max': 30, 'reasons': reasons});
  if (path.endsWith('/delivery-company')) {
    order = {...order, 'can_send_out': false, 'delivery_company': {'held': true, 'can_retry': false, 'job': {'status': 'requested', 'fee': 7, 'reason': null, 'company': {'name': 'سريع', 'phone': '0599888777'}}}};
  }
  if (path.endsWith('/out')) order = {...order, 'can_send_out': false, 'out_for_delivery_at': '2026-12-23T10:00:00Z'};
  if (path == '/orders') return reply({'data': [order], 'counts': {}});
  return reply({'data': order, 'message': 'تم الحفظ'});
});

Future<void> show(WidgetTester tester, Widget screen, {String lang = 'ar'}) async {
  tester.view.physicalSize = const Size(390 * 2, 1500 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  l10n.locale = lang;
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: Locale(lang),
    supportedLocales: const [Locale('ar'), Locale('tr'), Locale('en')],
    localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
    theme: ThemeData(useMaterial3: true, fontFamily: 'CoconNextArabic', colorScheme: ColorScheme.fromSeed(seedColor: C.primary, primary: C.primary), scaffoldBackgroundColor: C.bg),
    home: screen,
  ));
  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await settle(tester);
}

/// صورة للشاشة عند تشغيل: flutter test --dart-define=SHOTS=/path
const shots = String.fromEnvironment('SHOTS');
Future<void> shot(WidgetTester tester, String name) async {
  if (shots.isNotEmpty) await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$shots/$name.png')));
}

class FakeLauncher extends UrlLauncherPlatform {
  FakeLauncher(this.onLaunch);
  final void Function(String) onLaunch;
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    onLaunch(url);
    return true;
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await (FontLoader('CoconNextArabic')..addFont(rootBundle.load('assets/fonts/cocon-next-arabic.ttf'))).load();
    auth.user = {'merchant': {'currency': 'ILS'}};
  });
  setUp(() {
    sent.clear();
    order = baseOrder();
    reasons = [{'id': 1, 'text': 'الصنف نفد', 'ready': true}, {'id': 2, 'text': 'لا نوصّل بعد 11', 'ready': false}, {'id': 3, 'text': 'الطلب مكرر', 'ready': true}];
  });

  void screenTest(String name, Future<void> Function(WidgetTester) body) => testWidgets(name, (tester) => http.runWithClient(() async {
        await body(tester);
        await tester.pumpWidget(const SizedBox());
      }, () => client));

  screenTest('طلب التحويل لا يظهر نقداً، ولا يُرفض وصل لم يُرسل بعد', (tester) async {
    await show(tester, const OrderScreen(id: 7));
    expect(find.text('🏦 تحويل بنكي أو محفظة'), findsOneWidget);
    expect(find.text('💵 نقداً عند الاستلام'), findsNothing);
    expect(find.text('ننتظر من العميل التحويل وإرسال الوصل.'), findsOneWidget);
    expect(find.text('رفض الوصل'), findsNothing);
  });

  screenTest('الوصل يظهر ويُرفض بسبب', (tester) async {
    order = baseOrder({'payment_status': 'proof_sent', 'has_payment_proof': true, 'payment_proof_at': '2026-12-23T09:38:13Z', 'payment_sender': 'أحمد', 'address_type': 'home', 'delivery_zone': 'الرمال', 'map_url': 'https://www.google.com/maps?q=31.5,34.4'});
    await show(tester, const OrderScreen(id: 7));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('المحوِّل: أحمد'), findsOneWidget);
    expect(find.textContaining('البيت · شارع الجلاء'), findsOneWidget);
    expect(find.text('📍 فتح الموقع على الخريطة'), findsOneWidget);
    await shot(tester, 'receipt');
    await tapText(tester, 'رفض الوصل');
    await tester.enterText(find.byType(TextField).last, 'المبلغ ناقص');
    await shot(tester, 'reject');
    await tapText(tester, 'رفض الوصل');
    expect(sent.single.$1, '/orders/7/payment');
    expect(sent.single.$2, {'action': 'not_received', 'reason': 'المبلغ ناقص'});
  });

  screenTest('العربون: تأكيده وحده ثم التراجع عنه', (tester) async {
    order = baseOrder({'payment_status': 'proof_sent', 'deposit_amount': 20, 'amount_due': 20});
    await show(tester, const OrderScreen(id: 7), lang: 'tr');
    await shot(tester, 'deposit_tr');
    await tapText(tester, 'Kapora ulaştı ✓');
    expect(find.textContaining('20.00 ILS tutarının hesabınıza'), findsWidgets);
    await tapText(tester, 'Evet, ulaştı');
    expect(sent.single.$2, {'action': 'deposit_received'});
    await tester.pumpWidget(const SizedBox()); // يغلق رسالة النجاح
    order = baseOrder({'payment_status': 'unpaid', 'can_confirm_payment': false, 'deposit_amount': 20, 'amount_due': 20, 'deposit_paid_at': '2026-12-23T10:00:00Z'});
    await show(tester, OrderScreen(key: UniqueKey(), id: 7));
    await tapText(tester, 'تراجع عن استلام العربون');
    expect(sent.last.$2, {'action': 'deposit_undo'});
  });

  screenTest('تناول في المطعم ليس توصيلاً', (tester) async {
    order = baseOrder({'fulfillment': 'dine_in', 'table_label': '5', 'delivery_address': null, 'delivery_fee': 0, 'payment_method': 'cash', 'payment_status': 'unpaid', 'can_confirm_payment': false});
    await show(tester, const OrderScreen(id: 7));
    expect(find.text('🍽️ طاولة 5'), findsOneWidget);
    expect(find.text('تم التسليم'), findsOneWidget);
    expect(find.textContaining('🛵'), findsNothing);
    await show(tester, const Scaffold(body: OrdersTab()));
    expect(find.textContaining('🍽️ طاولة 5'), findsOneWidget);
  });

  screenTest('خادم قديم بلا الحقول الجديدة لا يعطل الشاشة', (tester) async {
    order = baseOrder({'payment_status': 'proof_sent'})..removeWhere((k, _) => ['deposit_amount', 'amount_due', 'has_payment_proof', 'payment_reject_reason'].contains(k));
    await show(tester, const OrderScreen(id: 7));
    expect(find.textContaining('70.00 ILS'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  screenTest('رفض الطلب بسبب من قائمة المتجر', (tester) async {
    order = baseOrder({'status': 'pending', 'payment_method': 'cash', 'payment_status': 'unpaid', 'can_confirm_payment': false});
    await show(tester, const OrderScreen(id: 7));
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await settle(tester);
    await tester.tap(find.text('${reasons[1]['text']}').last);
    await settle(tester);
    await shot(tester, 'reject');
    await tester.tap(find.text('رفض').last);
    await settle(tester);
    await tester.tap(find.text('رفض').last);
    await settle(tester);
    expect(sent.single.$1, '/orders/7/status');
    expect(sent.single.$2['rejection_reason'], reasons[1]['text']);
  });

  const company = {'name': 'سريع', 'phone': '0599888777'};
  for (final lang in ['ar', 'tr', 'en']) {
    screenTest('لا شركة للطلب: إعادة البحث، ولا اختيار شركة أو مندوب ($lang)', (tester) async {
      order = baseOrder({'can_send_out': true, 'driver': null, 'out_for_delivery_at': null, 'delivery_zone': 'الرمال', 'delivery_company': {'job': {'status': 'rejected', 'fee': 7, 'reason': 'لا سائق متاح', 'company': company}, 'held': false, 'can_retry': true}});
      await show(tester, const OrderScreen(id: 7), lang: lang);
      expect(find.text(t('اعتذرت الشركة')), findsOneWidget);
      expect(find.textContaining('لا سائق متاح'), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<int?>), findsNothing);
      expect(find.text(t('🛵 مندوب التوصيل')), findsNothing);
      await shot(tester, 'company_retry_$lang');
      await tapText(tester, t('البحث عن شركة توصيل'));
      expect(sent.single.$1, '/orders/7/delivery-company');
      await tapText(tester, MaterialLocalizations.of(tester.element(find.byType(AlertDialog))).okButtonLabel);
      await shot(tester, 'company_held_$lang');
      expect(find.text(t('بانتظار قبول الشركة')), findsOneWidget);
      expect(find.text(t('البحث عن شركة توصيل')), findsNothing);
      expect(find.text(t('خرج للتوصيل')), findsNothing);
    });
  }

  screenTest('سائق الشركة يظهر باسمه ورقمه', (tester) async {
    order = baseOrder({'can_send_out': false, 'driver': {'id': 3, 'name': 'أحمد السائق', 'phone': '0599123456'}, 'delivery_company': {'held': true, 'can_retry': false, 'job': {'status': 'accepted', 'fee': 7, 'reason': null, 'company': company}}});
    await show(tester, const OrderScreen(id: 7));
    expect(find.textContaining('أحمد السائق'), findsOneWidget);
    expect(find.text('قبلت الشركة'), findsOneWidget);
  });

  screenTest('بلا شركة: المتجر يسجّل الخروج بنفسه', (tester) async {
    order = baseOrder({'payment_method': 'cash', 'payment_status': 'unpaid', 'can_confirm_payment': false, 'can_send_out': true, 'out_for_delivery_at': null, 'driver': null, 'delivery_company': {'job': null, 'held': false, 'can_retry': true}});
    await show(tester, const OrderScreen(id: 7));
    await tapText(tester, 'خرج للتوصيل');
    expect(sent.single.$1, '/orders/7/out');
  });

  screenTest('لا بطاقة توصيل للاستلام ولا مع خادم قديم', (tester) async {
    order = baseOrder({'fulfillment': 'pickup', 'can_send_out': false, 'driver': null});
    await show(tester, const OrderScreen(id: 7));
    expect(find.text('🚚 شركة التوصيل'), findsNothing);
    order = baseOrder();
    await show(tester, const OrderScreen(key: ValueKey('old'), id: 7));
    expect(find.text('🚚 شركة التوصيل'), findsNothing);
  });

  test('كل نصوص التطبيق مترجمة للتركية والإنجليزية', () {
    final used = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => !f.path.contains('i18n_'))) {
      used.addAll(RegExp(r"\bt\('((?:[^'\\]|\\.)*)'").allMatches(f.readAsStringSync()).map((m) => m[1]!));
    }
    expect(used.where((k) => !enStrings.containsKey(k)), isEmpty);
    expect(used.where((k) => !trStrings.containsKey(k)), isEmpty);
  });
}
