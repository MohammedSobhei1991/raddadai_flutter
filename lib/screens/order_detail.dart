import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth.dart';
import '../core.dart';
import '../motion.dart';
import '../ui.dart';
import 'conversation_detail.dart';
import 'receipt.dart';

class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.id});
  final int id;
  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends PollState<OrderScreen> {
  J? order;
  bool notifyCustomer = true, paying = false, deciding = false;
  String? saving;
  final reason = TextEditingController();
  static const otherReason = '__other__';
  List<String> reasonOptions = [];
  String? reasonChoice;

  @override
  Duration get every => const Duration(seconds: 15);

  @override
  Future<void> load() async {
    final r = await api('/orders/${widget.id}');
    safeSet(() => order = r['data'] as J);
    syncDriver();
    loadProof();
    if (reasonOptions.isEmpty && (r['data'] as J)['status'] == 'pending') loadReasons();
  }

  // صورة الوصل: تُحمَّل مرة، ومن جديد إن رفع العميل وصلاً آخر
  Uint8List? proof;
  String proofKey = '';
  bool proofFailed = false;

  Future<void> loadProof() async {
    final o = order;
    final key = o?['has_payment_proof'] == true ? '${o!['payment_proof_at']}' : '';
    if (key == proofKey) return;
    proofKey = key;
    safeSet(() {
      proof = null;
      proofFailed = false;
    });
    if (key.isEmpty) return;
    final bytes = await apiBytes('/orders/${widget.id}/proof');
    if (proofKey != key) return;
    // فشل التحميل: نعيد المحاولة مع التحديث التالي
    if (bytes == null) proofKey = '';
    safeSet(() {
      proof = bytes;
      proofFailed = bytes == null;
    });
  }

  // الفروع لتحويل طلب لم يُقبل بعد؛ موظف الفرع لا يحوّل
  List<J>? branches;
  bool transferring = false;

  Future<void> loadBranches() async {
    try {
      final res = await api('/branches');
      safeSet(() => branches = res['own_branch'] == null ? (res['data'] as List).cast<J>() : <J>[]);
    } catch (_) {}
  }

  Widget branchCard(J o) {
    final current = o['branch'] as J;
    if (branches == null) loadBranches();
    final others = [for (final b in branches ?? <J>[]) if (b['id'] != current['id']) b];
    return CardBox(gap: 10, children: [
      Text('🏬 ${current['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
      if (o['status'] == 'pending')
        for (final b in others)
          Btn(t('تحويل إلى {branch}', {'branch': '${b['name']}'}), transferring ? null : () => call('/orders/${widget.id}/branch', {'branch_id': b['id']}, (v) => safeSet(() => transferring = v)), outline: true),
    ]);
  }

  // المندوبون لقائمة الإسناد؛ اختيار لم يُحفظ لا يضيع مع التحديث الدوري
  List<J>? drivers;
  int? driverChoice, savedDriver;
  bool assigning = false, copied = false;

  bool get canAssign => order?.containsKey('can_send_out') == true && order?['fulfillment'] == 'delivery' && ['pending', 'accepted'].contains(order?['status']) && !held;

  void syncDriver() {
    final id = (order?['driver'] as J?)?['id'] as int?;
    if (id != savedDriver) safeSet(() => driverChoice = savedDriver = id);
    if (drivers == null && canAssign) loadDrivers();
  }

  Future<void> loadDrivers() async {
    try {
      final res = await api('/drivers');
      safeSet(() => drivers = (res['data'] as List).cast<J>());
    } catch (_) {}
  }

  Future<void> copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    safeSet(() => copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    safeSet(() => copied = false);
  }

  Widget driverCard(J o) {
    final d = o['driver'] as J?, link = o['driver_link'] as J?;
    // مندوب أُوقف بعد إسناده يبقى ظاهراً في القائمة
    final options = [...?drivers, if (d != null && !(drivers ?? []).any((x) => x['id'] == d['id'])) d];
    return CardBox(gap: 10, children: [
      Text(t('🛵 مندوب التوصيل'), style: const TextStyle(fontWeight: FontWeight.w700)),
      if (!canAssign)
        Text(d == null ? '—' : '${d['name']} · ${ltr('${d['phone']}')}')
      else if (drivers == null && d == null)
        Text(t('جارٍ التحميل…'), style: const TextStyle(color: C.muted))
      else if (options.isEmpty)
        Text(t('لا يوجد مندوبون. أضفهم من لوحة المتجر على الموقع.'), style: const TextStyle(color: C.muted))
      else ...[
        DropdownButtonFormField<int?>(
          value: driverChoice,
          isExpanded: true,
          decoration: inputDeco(),
          items: [
            DropdownMenuItem(value: null, child: Text(t('بلا مندوب'), style: const TextStyle(color: C.muted))),
            for (final x in options) DropdownMenuItem(value: x['id'] as int, child: Text('${x['name']} · ${ltr('${x['phone']}')}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() => driverChoice = v),
        ),
        if (driverChoice != savedDriver || d == null)
          Btn(t('حفظ الإسناد'), assigning || driverChoice == savedDriver ? null : () => call('/orders/${widget.id}/driver', {'driver_id': driverChoice}, (b) => safeSet(() => assigning = b)), loading: assigning)
        else if (link != null) ...[
          Text(t('أرسل الرابط للمندوب: يرى العنوان والمبلغ، ويسجّل خروجه وتسليمه بنفسه.'), style: const TextStyle(color: C.muted, fontSize: 13)),
          if (link['whatsapp'] != null) Btn(t('إرسال الرابط على واتساب'), () => openLink('${link['whatsapp']}', t('تعذر فتح واتساب.'))),
          Btn(copied ? t('تم النسخ ✓') : t('نسخ رابط المندوب'), () => copyLink('${link['url']}'), outline: true),
        ],
      ],
      if (o['out_for_delivery_at'] != null) Text(t('خرج للتوصيل في {time}', {'time': dateTime(o['out_for_delivery_at'])}), style: const TextStyle(color: C.muted, fontSize: 13)),
    ]);
  }

  // شركة التوصيل: المتجر يحوّل الطلب إليها وهي تسند سائقها. اختيار لم يُرسل لا يضيع مع التحديث الدوري
  int? companyChoice;
  bool movingCompany = false;

  J? get delivery => order?['delivery_company'] as J?;
  bool get held => delivery?['held'] == true;

  void sendToCompany(int? id) {
    run() => call('/orders/${widget.id}/delivery-company', {'company_id': id}, (b) => safeSet(() => movingCompany = b));
    if (id == null) {
      confirmAction(context, t('سحب الطلب من شركة التوصيل؟'), t('يعود الطلب إليك لتسنده لمندوبك أو لشركة أخرى.'), t('سحب الطلب'), run, destructive: true);
    } else {
      run();
    }
  }

  Widget companyCard(J d, String cur) {
    final job = d['job'] as J?, companies = ((d['companies'] as List?) ?? []).cast<J>();
    String fee(Object? v) => v == null ? t('غير مسعّرة') : money(n(v), cur);
    final choice = companies.any((c) => c['id'] == companyChoice) ? companyChoice : null;
    final (label, color) = switch ('${job?['status']}') {
      'requested' => (t('بانتظار قبول الشركة'), const Color(0xFFB45309)),
      'accepted' => (t('قبلت الشركة'), C.primaryDark),
      _ => (t('اعتذرت الشركة'), C.danger),
    };
    return CardBox(gap: 10, children: [
      Text(t('🚚 شركة التوصيل'), style: const TextStyle(fontWeight: FontWeight.w700)),
      if (job != null) ...[
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Expanded(child: Text('${(job['company'] as J)['name']} · ${ltr('${(job['company'] as J)['phone']}')}')),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13)),
        ]),
        if (job['status'] != 'rejected')
          Text(t('أجرة الشركة: {fee}', {'fee': job['fee'] == null ? t('تحددها الشركة عند القبول') : money(n(job['fee']), cur)}), style: const TextStyle(color: C.muted, fontSize: 13))
        else if ('${job['reason'] ?? ''}'.isNotEmpty)
          Text(t('السبب: {reason}', {'reason': '${job['reason']}'}), style: const TextStyle(color: C.muted, fontSize: 13)),
      ],
      if (companies.isNotEmpty) ...[
        DropdownButtonFormField<int?>(
          value: choice,
          isExpanded: true,
          decoration: inputDeco(hint: t('اختر شركة التوصيل')),
          items: [for (final c in companies) DropdownMenuItem(value: c['id'] as int, child: Text('${c['name']} · ${fee(c['fee'])}', overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => companyChoice = v),
        ),
        Btn(t('تحويل الطلب للشركة'), movingCompany || choice == null ? null : () => sendToCompany(choice), loading: movingCompany),
      ],
      if (d['can_withdraw'] == true) Btn(t('سحب الطلب من الشركة'), movingCompany ? null : () => sendToCompany(null), loading: movingCompany, outline: true),
    ]);
  }

  // أسباب الرفض الخاصة بالمطعم (أو الافتراضية)
  Future<void> loadReasons() async {
    try {
      final res = await api('/rejection-reasons');
      safeSet(() => reasonOptions = [for (final x in (res['reasons'] as List)) '${(x as Map)['text']}']);
    } catch (_) {}
  }

  Future<void> call(String path, Object body, void Function(bool) busy) async {
    busy(true);
    try {
      final r = await api(path, method: 'PATCH', body: body);
      safeSet(() => order = r['data'] as J);
      syncDriver();
      if (mounted) success(context, r['message'] as String?);
    } on ApiError catch (e) {
      if (mounted) notify(context, t('خطأ'), e.message);
    } catch (_) {
      if (mounted) notify(context, t('خطأ'), t('حدث خطأ.'));
    }
    busy(false);
  }

  void update(String status) {
    run() => call('/orders/${widget.id}/status', {'status': status, 'notify': notifyCustomer, if (status == 'rejected') 'rejection_reason': reasonChoice == otherReason ? reason.text : (reasonChoice ?? '')}, (b) => safeSet(() => saving = b ? status : null));
    if (status == 'rejected') {
      confirmAction(context, t('رفض الطلب؟'), t('سيُبلَّغ العميل إذا كان الإشعار مفعلاً.'), t('رفض'), run, destructive: true);
    } else {
      run();
    }
  }

  void decide(String decision) {
    run() => call('/orders/${widget.id}/cancellation', {'decision': decision, 'notify': notifyCustomer}, (b) => safeSet(() => deciding = b));
    if (decision == 'approve') {
      confirmAction(context, t('إلغاء الطلب؟'), t('سيُلغى الطلب ويُبلَّغ العميل.'), t('نعم، ألغِ الطلب'), run, destructive: true);
    } else {
      run();
    }
  }

  void pay(String action, {String? why}) {
    run() => call('/orders/${widget.id}/payment', {'action': action, if (why != null && why.isNotEmpty) 'reason': why}, (b) => safeSet(() => paying = b));
    final transfer = order?['payment_method'] == 'transfer';
    if (action == 'paid') {
      confirmAction(context, t('تأكيد الدفع'), transfer ? t('تأكدت من وصول {amount} إلى حسابك؟', {'amount': money(n(order?['total']), auth.currency)}) : t('تأكدت من وصول المبلغ إلى محفظة جوال بي؟'), t('نعم، وصل'), run);
    } else if (action == 'deposit_received') {
      confirmAction(context, t('استلام العربون'), t('تأكدت من وصول {amount} إلى حسابك؟', {'amount': money(n(order?['amount_due']), auth.currency)}), t('نعم، وصل'), run);
    } else {
      run();
    }
  }

  Future<void> rejectReceipt() async {
    final why = await showDialog<String>(context: context, builder: (_) => const RejectReceiptDialog());
    if (why != null && mounted) pay('not_received', why: why);
  }

  Widget info(String text) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xFFF0F9FF), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: const TextStyle(color: Color(0xFF075985), fontSize: 13)),
      );

  Widget paymentCard(J o, String cur) {
    final ps = '${o['payment_status']}', transfer = o['payment_method'] == 'transfer';
    final total = n(o['total']), deposit = n(o['deposit_amount']), due = n(o['amount_due'] ?? o['total']);
    final hasDeposit = deposit > 0 && deposit < total, depositPaid = o['deposit_paid_at'] != null;
    final open = !['cancelled', 'rejected'].contains(o['status']) && !['paid', 'refunded'].contains(ps);
    final sender = '${o['payment_sender'] ?? ''}', rejected = '${o['payment_reject_reason'] ?? ''}';
    return CardBox(gap: 10, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(t('الدفع'), style: const TextStyle(fontWeight: FontWeight.w700)), Badge2(paymentTone(ps))]),
      Text(paymentMethod('${o['payment_method']}'), style: const TextStyle(color: C.muted)),
      if (hasDeposit) ...[
        info(t('العربون {deposit}، والمتبقي عند الاستلام {rest}', {'deposit': money(deposit, cur), 'rest': money(total - deposit, cur)})),
        if (depositPaid) Text(t('✅ استُلم العربون في {time}', {'time': dateTime(o['deposit_paid_at'])}), style: const TextStyle(color: C.primaryDark, fontSize: 13)),
      ],
      if (o['has_payment_proof'] == true) ...[
        ReceiptImage(bytes: proof, failed: proofFailed),
        Text(t('رُفع الوصل في {time}', {'time': dateTime(o['payment_proof_at'])}), style: const TextStyle(color: C.muted, fontSize: 12)),
        if (sender.isNotEmpty) Text(t('المحوِّل: {name}', {'name': sender})),
      ],
      if (transfer && ps == 'awaiting' && open) info(o['payment_reject_reason'] != null ? '${t('رُفض الوصل، وننتظر من العميل وصلاً جديداً.')}${rejected.isEmpty ? '' : '\n${t('السبب: {reason}', {'reason': rejected})}'}' : t('ننتظر من العميل التحويل وإرسال الوصل.')),
      if (o['can_confirm_payment'] == true) ...[
        if (ps == 'proof_sent')
          info(o['has_payment_proof'] == true
              ? t('افتح حسابك وتأكد من وصول {amount} قبل التأكيد؛ الصورة وحدها لا تكفي.', {'amount': money(due, cur)})
              : transfer
                  ? t('أرسل العميل صورة الوصل في المحادثة. تحقق من وصول {amount} إلى حسابك.', {'amount': money(due, cur)})
                  : t('أرسل العميل صورة التحويل. تحقق من وصول {amount} إلى محفظتك.', {'amount': money(due, cur)})),
        if (hasDeposit && !depositPaid) Btn(t('وصل العربون ✓'), paying ? null : () => pay('deposit_received'), loading: paying),
        IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: Btn(hasDeposit ? t('وصل المبلغ كاملاً ✓') : t('وصل التحويل ✓'), paying ? null : () => pay('paid'), loading: paying && !hasDeposit, outline: hasDeposit)),
          if (!transfer || ps == 'proof_sent') ...[
            const SizedBox(width: 8),
            Expanded(child: Btn(transfer ? t('رفض الوصل') : t('لم يصل'), paying ? null : (transfer ? rejectReceipt : () => pay('not_received')), outline: true)),
          ],
        ])),
      ] else if (hasDeposit && open)
        Btn(depositPaid ? t('تراجع عن استلام العربون') : t('وصل العربون ✓'), paying ? null : () => pay(depositPaid ? 'deposit_undo' : 'deposit_received'), loading: paying, outline: depositPaid),
    ]);
  }

  Future<void> openLink(String url, String failed) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok && mounted) notify(context, t('خطأ'), failed);
  }

  Widget line(String label, String value, {Color? color, bool bold = false, double size = 15}) => Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: TextStyle(color: color ?? (bold ? C.text : C.muted), fontWeight: bold ? FontWeight.w700 : null)),
        Text(value, style: TextStyle(color: color ?? (bold ? C.text : C.muted), fontWeight: bold ? FontWeight.w700 : null, fontSize: size)),
      ]);

  @override
  Widget build(BuildContext context) {
    final o = order;
    if (o == null) return Scaffold(appBar: AppBar(title: Text(t('طلب'))), body: const SingleChildScrollView(child: Skeleton(rows: 7)));
    final cur = auth.currency;
    final status = '${o['status']}', fulfil = '${o['fulfillment']}';
    final finished = ['delivered', 'rejected', 'cancelled'].contains(status);
    final items = ((o['items'] as List?) ?? []).cast<J>();
    final customer = o['customer'] as J?;
    final ps = '${o['payment_status']}';
    return Scaffold(
      appBar: AppBar(title: Text(t('طلب #{number}', {'number': o['number']}))),
      body: ListView(padding: const EdgeInsets.all(16), children: Appear.all([
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(dateTime(o['created_at']), style: const TextStyle(color: C.muted)),
          Badge2(orderTone(status, fulfil, out: o['out_for_delivery_at'] != null)),
        ]),
        const SizedBox(height: 14),
        CardBox(gap: 10, children: [
          for (final it in items) line('${it['quantity']} × ${it['name']}', money(n(it['unit_price']) * n(it['quantity']), cur), color: C.text),
          const Divider(height: 1),
          line(t('مجموع الأصناف'), money(n(o['subtotal']), cur)),
          line(t('التوصيل'), !isDelivery(fulfil) ? '—' : (n(o['delivery_fee']) > 0 ? money(n(o['delivery_fee']), cur) : t('مجاني'))),
          if (n(o['discount']) > 0) line(t('خصم'), '−${money(n(o['discount']), cur)}', color: C.primary),
          line(t('الإجمالي'), money(n(o['total']), cur), bold: true, size: 18),
          if (o['notes'] != null && '${o['notes']}'.isNotEmpty) Text(t('ملاحظات: {notes}', {'notes': '${o['notes']}'}), style: const TextStyle(color: C.muted)),
        ]),
        if (o['invoice_url'] != null) ...[
          const SizedBox(height: 14),
          Btn(t('🖨️ طباعة الفاتورة'), () => openLink('${o['invoice_url']}', t('تعذر فتح الفاتورة.')), outline: true),
        ],
        const SizedBox(height: 14),
        CardBox(gap: 6, children: [
          Text(customerName(customer), style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(ltr(customer?['phone'] as String?), style: const TextStyle(color: C.muted)),
          Text(fulfillmentText(o)),
          if (isDelivery(fulfil) && '${o['delivery_zone'] ?? ''}'.isNotEmpty) Text(t('المنطقة: {zone}', {'zone': '${o['delivery_zone']}'}), style: const TextStyle(color: C.muted)),
          if (o['scheduled_for'] != null) Text(t('🕒 موعد الطلب: {time}', {'time': dateTime(o['scheduled_for'])}), style: const TextStyle(fontWeight: FontWeight.w700)),
          if (isDelivery(fulfil) && o['map_url'] != null) Btn(t('📍 فتح الموقع على الخريطة'), () => openLink('${o['map_url']}', t('تعذر فتح الخريطة.'))),
          if (o['conversation_id'] != null)
            Btn(t('فتح المحادثة'), () => Navigator.push(context, MaterialPageRoute(builder: (_) => ConversationScreen(id: o['conversation_id'] as int))), outline: true),
        ]),
        if (o['branch'] != null) ...[const SizedBox(height: 14), branchCard(o)],
        if (delivery != null) ...[const SizedBox(height: 14), companyCard(delivery!, cur)],
        if (canAssign || o['driver'] != null) ...[const SizedBox(height: 14), driverCard(o)],
        const SizedBox(height: 14),
        paymentCard(o, cur),
        if (o['cancel_requested'] == true) ...[
          const SizedBox(height: 14),
          CardBox(gap: 10, border: const Color(0xFFFCD34D), fill: const Color(0xFFFFFBEB), children: [
            Text(t('⚠️ العميل يطلب إلغاء هذا الطلب'), style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF92400E))),
            if (o['cancel_request_reason'] != null) Text(t('السبب: {reason}', {'reason': '${o['cancel_request_reason']}'}), style: const TextStyle(color: Color(0xFF92400E))),
            if (ps == 'paid' || ps == 'proof_sent') Text(t('الطلب مدفوع: عند الموافقة أعِد المبلغ للعميل.'), style: const TextStyle(color: Color(0xFF92400E))),
            Row(children: [
              Expanded(child: Btn(t('الموافقة على الإلغاء'), deciding ? null : () => decide('approve'), color: C.danger, loading: deciding)),
              const SizedBox(width: 8),
              Expanded(child: Btn(t('رفض الإلغاء'), deciding ? null : () => decide('decline'), outline: true)),
            ]),
          ]),
        ],
        const SizedBox(height: 14),
        CardBox(gap: 12, children: [
          Text(t('تحديث الحالة'), style: const TextStyle(fontWeight: FontWeight.w700)),
          if (status == 'pending') ...[
            Row(children: [
              if (o['awaiting_payment_check'] != true) ...[
                Expanded(child: Btn(t('قبول'), saving != null || o['awaiting_online_payment'] == true ? null : () => update('accepted'), color: const Color(0xFF0284C7), loading: saving == 'accepted')),
                const SizedBox(width: 8),
              ],
              Expanded(child: Btn(t('رفض'), saving != null ? null : () => update('rejected'), color: C.danger, loading: saving == 'rejected')),
            ]),
            if (o['awaiting_payment_check'] == true) Text(t('🧾 يظهر زر القبول بعد أن تؤكد وصول الدفعة من قسم الدفع.'), style: const TextStyle(color: Color(0xFFB45309))),
            if (o['awaiting_online_payment'] == true) Text(t('💳 بانتظار الدفع الإلكتروني: يصبح القبول متاحاً بعد أن يدفع العميل عبر لحظة.'), style: const TextStyle(color: Color(0xFFB45309))),
            DropdownButtonFormField<String>(
              value: reasonChoice,
              isExpanded: true,
              decoration: inputDeco(hint: t('سبب الرفض (اختياري، يصل للعميل)')),
              items: [
                DropdownMenuItem(value: '', child: Text(t('— بدون سبب —'), style: const TextStyle(color: C.muted))),
                for (final x in reasonOptions) DropdownMenuItem(value: x, child: Text(x, overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: otherReason, child: Text(t('سبب آخر (أكتبه)…'))),
              ],
              onChanged: (v) => setState(() => reasonChoice = v),
            ),
            if (reasonChoice == otherReason) TextField(controller: reason, maxLength: 255, decoration: inputDeco(hint: t('اكتب السبب'))),
          ],
          if (o['can_send_out'] == true)
            Btn(t('خرج للتوصيل'), saving != null ? null : () => call('/orders/${widget.id}/out', {'notify': notifyCustomer}, (b) => safeSet(() => saving = b ? 'out' : null)), loading: saving == 'out'),
          if (status == 'accepted') Btn(isDelivery(fulfil) ? t('تم التوصيل') : t('تم التسليم'), saving != null ? null : () => update('delivered'), loading: saving == 'delivered', outline: o['can_send_out'] == true),
          if (finished) ...[
            Text(t('الطلب منتهٍ، ولا يمكن تغيير حالته.'), style: const TextStyle(color: C.muted)),
            if (o['rejection_reason'] != null) Text(t('سبب الرفض: {reason}', {'reason': '${o['rejection_reason']}'}), style: const TextStyle(color: C.muted)),
          ],
          if (!finished)
            Row(children: [
              Expanded(child: Text(t('إرسال إشعار للعميل على واتساب'))),
              Switch(value: notifyCustomer, activeColor: C.primary, onChanged: (v) => setState(() => notifyCustomer = v)),
            ]),
        ]),
      ])),
    );
  }
}
