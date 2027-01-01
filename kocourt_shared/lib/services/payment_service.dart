import 'dart:async';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cashfree_pg_sdk/api/cferrorresponse/cferrorresponse.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpaymentgateway/cfpaymentgatewayservice.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpayment/cfwebcheckoutpayment.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfsession/cfsession.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfenums.dart';
import '../core/api.dart';
import '../core/theme.dart';
import '../core/fonts.dart';
import '../core/format.dart';
import 'offer_sheet.dart';
import '../widgets/trust.dart';

class PaymentResult {
  final bool success;
  final String? orderId;
  final String? error;
  final Map<String, dynamic>? verifyData;

  PaymentResult({required this.success, this.orderId, this.error, this.verifyData});
}

/// The place on the review sheet: its photo, kind, name and area.
class ReviewPlace {
  const ReviewPlace({required this.name, this.kind, this.area, this.photo});
  final String name;
  final String? kind;
  final String? area;
  final String? photo;
}

class PaymentService {
  static bool? _isDemo;

  /// The customer app's translator (English → the chosen language); words pass through without it.
  static String Function(String) translate = _same;
  static String _same(String s) => s;
  /// True when the customer reads Tamil: offers come from the server in both languages.
  static bool Function() inTamil = _english;
  static bool _english() => false;
  /// The English or Tamil one of a server's pair, e.g. title and title_ta.
  static String pick(Map m, String key) {
    final ta = '${m['${key}_ta'] ?? ''}';
    return inTamil() && ta.isNotEmpty ? ta : '${m[key] ?? ''}';
  }
  static String t(String english, [List<Object?> values = const []]) => _t(english, values);
  static String _t(String english, [List<Object?> values = const []]) {
    var out = translate(english);
    for (var i = 0; i < values.length; i++) {
      out = out.replaceAll('{$i}', '${values[i] ?? ''}');
    }
    return out;
  }

  /// Check if backend is in demo mode (no Cashfree credentials)
  static Future<bool> isDemoMode() async {
    if (_isDemo != null) return _isDemo!;
    try {
      final res = await Api().get('/payments/config');
      _isDemo = res.data['demo'] == true;
    } catch (_) {
      _isDemo = true;
    }
    return _isDemo!;
  }

  /// Clear cached demo mode (e.g. on logout)
  static void clearCache() => _isDemo = null;

  /// Refund policy as short lines instead of one paragraph: shown at checkout and again before cancelling.
  static List<String> refundTermLines(Map policy, {bool membership = false}) => [
        if (membership) 'Membership cancellations are reviewed by support.'
        else if (policy['cancellation.enabled'] == true) ...[
          'Full refund up to ${policy['cancellation.full_hours']} h before play',
          '${policy['cancellation.partial_percent']}% refund up to ${policy['cancellation.partial_hours']} h before',
          num.tryParse('${policy['cancellation.late_percent']}') == 0 ? 'No refund after that' : '${policy['cancellation.late_percent']}% refund after that',
        ] else
          'This venue does not allow cancellations by players',
        'If the venue cancels, you get the full amount back',
        'Refunds reach your payment method in about ${policy['refund.expected_days']} working days',
      ];

  /// A hall's cancellation terms as dates before the event: "Cancel by Mon 18 Jan 2027: full refund".
  /// Hours in the policy count back from the start of the first session.
  /// With [now], deadlines already passed are left out (a booking's ticket, later on).
  static List<String> dayTermLines(Map policy, DateTime eventStart, {DateTime? now}) {
    if (policy['cancellation.enabled'] != true) {
      return ['This place does not take cancellations in the app', 'If the place cancels, you get the full amount back'];
    }
    String day(num hours) {
      final d = eventStart.subtract(Duration(hours: hours.round()));
      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]} ${d.year}';
    }

    final full = num.tryParse('${policy['cancellation.full_hours']}') ?? 0;
    final partial = num.tryParse('${policy['cancellation.partial_hours']}') ?? 0;
    final partialPct = num.tryParse('${policy['cancellation.partial_percent']}') ?? 0;
    final late = num.tryParse('${policy['cancellation.late_percent']}') ?? 0;
    bool open(num hours) => now == null || eventStart.subtract(Duration(hours: hours.round())).isAfter(now);
    final fullOpen = open(full);
    final partialOpen = partial > 0 && partial < full && partialPct > 0 && open(partial);
    final lateLine = late == 0 ? 'no refund' : '$late% refund';
    return [
      if (fullOpen) 'Cancel by ${day(full)}: full refund',
      if (partialOpen) 'Cancel by ${day(partial)}: $partialPct% refund',
      fullOpen || partialOpen ? 'After that: $lateLine' : 'Cancel now: $lateLine',
      'If the place cancels, you get the full amount back',
      'Refunds reach your payment method in about ${policy['refund.expected_days']} working days',
    ];
  }

  static bool _busy = false;

  /// A fresh key for one checkout. The server gives back the same order for the same key,
  /// so a double tap or a retry after a lost answer never starts a second payment.
  static String newIdempotencyKey() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// create-order, asked again once with the same key if the answer was lost on the way.
  static Future<Response> _createOrder(Map<String, dynamic> data) async {
    try {
      return await Api().post('/payments/create-order', data: data);
    } on DioException catch (e) {
      const lost = [DioExceptionType.connectionTimeout, DioExceptionType.receiveTimeout, DioExceptionType.connectionError, DioExceptionType.unknown];
      if (e.response != null || !lost.contains(e.type)) rethrow;
      return Api().post('/payments/create-order', data: data);
    }
  }

  /// Create order and process payment. A second call while one is running is refused,
  /// so a double tap on Pay never opens two payments.
  static Future<PaymentResult> processPayment({
    required BuildContext context,
    required double amount,
    required String type,
    required Map<String, dynamic> payload,
    List<String> summary = const [],
    DateTime? eventStart,
    ReviewPlace? place,
    DateTime? start,
    DateTime? end,
  }) async {
    if (_busy) return PaymentResult(success: false, error: 'A payment is already in progress');
    _busy = true;
    try {
      return await _processPayment(context: context, amount: amount, type: type, payload: payload, summary: summary, eventStart: eventStart, place: place, start: start, end: end);
    } finally {
      _busy = false;
    }
  }

  static Future<PaymentResult> _processPayment({
    required BuildContext context,
    required double amount,
    required String type,
    required Map<String, dynamic> payload,
    /// What is being paid for, e.g. ['Smash Arena · Court A', 'Fri 18 Dec · 5:00 PM – 6:00 PM'].
    List<String> summary = const [],
    /// For a hall booking: the start of the first session, so the terms can name dates.
    DateTime? eventStart,
    ReviewPlace? place,
    DateTime? start,
    DateTime? end,
  }) async {
    try {
      // Offers and points change the quote: the review sheet asks again with the new choice.
      Future<Map<String, dynamic>> fetch(Map<String, dynamic> p) async =>
          Map<String, dynamic>.from((await Api().post('/payments/quote', data: {'type': type, 'payload': p})).data as Map);
      final first = await fetch(payload);
      if (!context.mounted) return PaymentResult(success: false, error: 'Checkout closed');
      final policy = first['snapshot']['policy'];
      final day = first['snapshot']['day'] is Map ? first['snapshot']['day'] as Map : null;
      final policyLines = (day != null || type == 'balance') && eventStart != null
          ? dayTermLines(policy, eventStart)
          : refundTermLines(policy, membership: type == 'subscription');
      String dueBy(Object? at) {
        final d = DateTime.tryParse('${at ?? ''}'.replaceFirst(' ', 'T'));
        return d == null ? '' : _t(', due by {0}', [friendlyDay(d)]);
      }
      final reviewed = await showModalBottomSheet<ReviewedQuote>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: AppColors.surfaceWhite,
        builder: (sheet) => _ReviewSheet(
          type: type,
          summary: summary,
          place: place,
          start: start ?? eventStart,
          end: end,
          quote: first,
          payload: payload,
          requote: fetch,
          policyLines: policyLines,
          dueBy: dueBy,
        ),
      );
      if (reviewed == null) return PaymentResult(success: false, error: 'Payment cancelled');
      final quote = reviewed.quote;
      // Something on screen at once: making the order and opening the payment page take a few seconds.
      final busy = context.mounted ? _Busy.show(context, _t('Opening secure payment…')) : null;
      try {
        final orderRes = await _createOrder({
          'amount': quote['amount'],
          'type': type,
          'payload': reviewed.payload,
          'quote_hash': quote['quote_hash'],
          'idempotency_key': newIdempotencyKey(),
        });
        return await _checkout(Map<String, dynamic>.from(orderRes.data as Map), busy: busy);
      } finally {
        busy?.hide();
      }
    } on DioException catch (e) {
      final msg = _extractDioError(e);
      return PaymentResult(success: false, error: msg);
    } catch (e) {
      debugPrint('PaymentService error: $e');
      return PaymentResult(success: false, error: e.toString());
    }
  }

  /// Pays a tournament or event entry that is waiting for payment (state "pending").
  static Future<PaymentResult> payEntry(int registrationId) async {
    try {
      final orderRes = await Api().post('/payments/create-order', data: {'type': 'tournament', 'registration_id': registrationId});
      return await _checkout(Map<String, dynamic>.from(orderRes.data as Map));
    } on DioException catch (e) {
      return PaymentResult(success: false, error: _extractDioError(e));
    } catch (e) {
      return PaymentResult(success: false, error: e.toString());
    }
  }

  /// Opens Cashfree for a created order (demo orders skip it), then verifies the payment.
  static Future<PaymentResult> _checkout(Map<String, dynamic> orderData, {_Busy? busy}) async {
    final orderId = orderData['order_id']?.toString() ?? '';
    final isDemo = orderData['demo'] == true;

    if (isDemo) {
      busy?.say(_t('Confirming your payment…'));
      return await _verifyPayment(orderId);
    }

    final sessionId = orderData['payment_session_id']?.toString() ?? '';
    final env = (orderData['env'] ?? 'sandbox').toString().toLowerCase();
    final cfEnv = env == 'production'
        ? CFEnvironment.PRODUCTION
        : CFEnvironment.SANDBOX;

    final cfSession = CFSessionBuilder()
        .setEnvironment(cfEnv)
        .setOrderId(orderId)
        .setPaymentSessionId(sessionId)
        .build();

    final cfPayment = CFWebCheckoutPaymentBuilder()
        .setSession(cfSession)
        .build();

    // Cashfree's page covers the screen from here; the note comes back while the payment is confirmed.
    busy?.hide();
    final gatewayResult = await _openCashfreeCheckout(cfPayment);

    if (!gatewayResult) {
      return PaymentResult(success: false, orderId: orderId, error: 'Payment cancelled or failed');
    }

    busy?.again(_t('Confirming your payment…'));
    return await _verifyPayment(orderId);
  }

  static Future<bool> _openCashfreeCheckout(CFWebCheckoutPayment payment) async {
    final completer = Completer<bool>();

    final gateway = CFPaymentGatewayService();
    gateway.setCallback(
      (String orderId) {
        if (!completer.isCompleted) completer.complete(true);
      },
      (CFErrorResponse error, String orderId) {
        debugPrint('Cashfree error: ${error.getMessage()}');
        if (!completer.isCompleted) completer.complete(false);
      },
    );
    gateway.doPayment(payment);

    return completer.future;
  }

  static Future<PaymentResult> _verifyPayment(String orderId) async {
    // Verify books the slots after asking Cashfree, so it can outlast the 15 s default.
    // The server answers a repeat verify with the first result, so retrying is safe.
    // The same order ID is sent every time; the server also confirms it on its own
    // if the app never gets an answer.
    for (var attempt = 1;; attempt++) {
      try {
        final res = await Api().dio.post('/payments/verify',
            data: {'order_id': orderId}, options: Options(receiveTimeout: const Duration(seconds: 45)));

        return PaymentResult(
          success: true,
          orderId: orderId,
          verifyData: Map<String, dynamic>.from(res.data),
        );
      } on DioException catch (e) {
        if (attempt < maxVerifyAttempts && shouldRetryVerify(e)) {
          await Future<void>.delayed(verifyRetryDelay(attempt));
          continue;
        }
        final msg = e.response == null || isTemporaryVerifyFailure(e)
            ? 'We could not confirm your payment. If you were charged, do not pay again: check My Bookings and Payments, or contact support with order $orderId.'
            : _extractDioError(e);
        return PaymentResult(success: false, orderId: orderId, error: msg);
      } catch (e) {
        return PaymentResult(success: false, orderId: orderId, error: e.toString());
      }
    }
  }

  /// Verify calls per payment, the first included.
  @visibleForTesting
  static const maxVerifyAttempts = 4;

  /// Wait a little longer before each retry: 2 s, 4 s, 6 s.
  @visibleForTesting
  static Duration verifyRetryDelay(int attempt) => Duration(seconds: 2 * attempt);

  /// The server or the payment gateway was briefly unavailable (502, 503, 504):
  /// the payment may be fine and the same order can be verified again.
  @visibleForTesting
  static bool isTemporaryVerifyFailure(DioException e) {
    final status = e.response?.statusCode;
    return status == 502 || status == 503 || status == 504;
  }

  /// No reply reached the app (timeout or dropped connection), or the server or
  /// gateway was briefly unavailable: the server may still have booked, or will.
  @visibleForTesting
  static bool shouldRetryVerify(DioException e) {
    if (e.response == null) {
      return e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.connectionError;
    }
    return isTemporaryVerifyFailure(e);
  }

  static String _extractDioError(DioException e) {
    if (e.response?.data is Map) {
      return (e.response!.data as Map)['message']?.toString() ?? 'Payment failed';
    }
    return e.message ?? 'Payment failed';
  }
}


/// The review before paying: the place, the booking, the price in full, the terms, one Pay button.
class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet({
    required this.type,
    required this.summary,
    required this.place,
    required this.start,
    required this.end,
    required this.quote,
    required this.payload,
    required this.requote,
    required this.policyLines,
    required this.dueBy,
  });

  final String type;
  final List<String> summary;
  final ReviewPlace? place;
  final DateTime? start;
  final DateTime? end;
  final Map<String, dynamic> quote;
  final Map<String, dynamic> payload;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) requote;
  final List<String> policyLines;
  final String Function(Object?) dueBy;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  late Map<String, dynamic> quote = widget.quote;
  late Map<String, dynamic> payload = Map<String, dynamic>.from(widget.payload);

  String get type => widget.type;
  List<String> get summary => widget.summary;
  ReviewPlace? get place => widget.place;
  DateTime? get start => widget.start;
  DateTime? get end => widget.end;
  List<String> get policyLines => widget.policyLines;
  /// What comes back if it is cancelled, as steps (a sports booking's quote).
  Map? get cancel => quote['cancel'] is Map && (quote['cancel'] as Map)['steps'] is List ? quote['cancel'] as Map : null;
  String Function(Object?) get dueBy => widget.dueBy;
  Map<String, dynamic> get snapshot => Map<String, dynamic>.from(quote['snapshot'] as Map);
  Map<String, dynamic> get price => Map<String, dynamic>.from(snapshot['price'] as Map);
  Map<String, dynamic>? get day => snapshot['day'] is Map ? Map<String, dynamic>.from(snapshot['day'] as Map) : null;
  int get addonsPaise => snapshot['addons'] is Map ? _paise(snapshot['addons']['paise']) : 0;
  int get total => _paise(price['total']);
  Map? get offer => snapshot['offer'] is Map ? snapshot['offer'] as Map : null;
  int get offerPaise => offer == null ? 0 : _paise(offer!['paise']);
  int get pointsPaise => snapshot['points'] is Map ? _paise(snapshot['points']['paise']) : 0;

  Future<void> _openOffers() async {
    final next = await showOfferSheet(context, quote: quote, payload: payload, requote: widget.requote, placeName: place?.name);
    if (next != null && mounted) setState(() { quote = next.quote; payload = next.payload; });
  }

  static String _t(String english, [List<Object?> values = const []]) => PaymentService._t(english, values);
  static int _paise(dynamic v) => (v is num ? v : num.tryParse('$v') ?? 0).round();
  static String _money(dynamic v) => rupees(_paise(v) / 100);

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const _days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

  static String _clock(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  Widget _card({required Widget child, EdgeInsets padding = const EdgeInsets.all(14)}) => Container(
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
        child: child,
      );

  Widget _row(String label, dynamic value, {bool bold = false, bool minus = false}) {
    if (!bold && _paise(value) == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: bold ? 15 : 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: bold ? AppColors.primary : AppColors.textSecondary)),
          ),
          Text(minus ? '−${_money(value)}' : _money(value),
              style: AppFonts.score(fontSize: bold ? 18 : 15, color: minus ? AppColors.secondary : AppColors.primary)),
        ],
      ),
    );
  }

  /// The green strip with the offer saved, or a row that opens the offers.
  Widget _offerStrip() {
    final o = quote['offers'] is Map ? quote['offers'] as Map : null;
    final pts = quote['points'] is Map ? quote['points'] as Map : null;
    final list = (o?['list'] as List?) ?? const [];
    final usable = _paise(pts?['usable']);
    if (list.isEmpty && usable == 0) return const SizedBox.shrink();
    final saved = offerPaise + pointsPaise;
    final others = list.where((x) => x is Map && x['eligible'] == true && x['applied'] != true).length;
    final sub = <String>[
      if (others > 0) others == 1 ? _t('1 more offer') : _t('{0} more offers', [others]),
      if (usable > 0 && pointsPaise == 0) _t('{0} points to use', [usable]),
    ].join(' · ');
    final title = saved == 0
        ? _t('Offers and points')
        : offer != null
            ? (pointsPaise > 0
                ? _t('{0} saved with {1} and points', [_money(saved), PaymentService.pick(offer!, 'title')])
                : _t('{0} saved with {1}', [_money(saved), PaymentService.pick(offer!, 'title')]))
            : _t('{0} saved with points', [_money(saved)]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: saved > 0 ? const Color(0xFFE7F4EE) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: saved > 0 ? AppColors.secondary : AppColors.playerBorder)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _openOffers,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: saved > 0 ? AppColors.secondary : AppColors.amber, borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.local_offer_outlined, size: 19, color: saved > 0 ? Colors.white : AppColors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: saved > 0 ? AppColors.secondary : AppColors.primary)),
                      if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                Text(saved > 0 ? _t('Change') : _t('See'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.primary)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// "You earn 33 points and stamp 5 of 5 here."
  Widget _earnLine() {
    final pts = quote['points'] is Map ? quote['points'] as Map : null;
    final earn = _paise(pts?['earn']);
    if (pts == null || earn <= 0) return const SizedBox.shrink();
    final list = ((quote['offers'] is Map ? quote['offers']['list'] : null) as List?) ?? const [];
    Map? card;
    for (final x in list) {
      if (x is Map && x['kind'] == 'nth_free' && x['stamps'] is Map) card = x;
    }
    final stamp = card == null || card['applied'] == true
        ? ''
        : ' ${_t('and stamp {0} of {1} here', [_paise(card['stamps']['have']) + 1, _paise(card['stamps']['need'])])}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.auto_awesome_rounded, size: 17, color: Color(0xFFE08A00)),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: _t('You earn {0} points', [earn]), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFB86E00))),
              TextSpan(text: stamp),
            ]), style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = place;
    final photo = (p?.photo ?? '').trim();
    // Lines under the place's name: the first summary line is the place itself when it is given.
    final lines = p != null && summary.isNotEmpty ? summary.sublist(1) : summary;
    final s = start;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_t('Review your booking'), textAlign: TextAlign.center, style: AppFonts.display(fontSize: 18, color: AppColors.primary)),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (p != null) ...[
                      _card(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: SizedBox(
                                width: 60,
                                height: 60,
                                child: photo.isEmpty
                                    ? const ColoredBox(color: AppColors.creamDeep, child: Icon(Icons.storefront_rounded, color: AppColors.primary))
                                    : Image.network(photo, fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.creamDeep)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if ((p.kind ?? '').isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(5)),
                                      child: Text(p.kind!.toUpperCase(),
                                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.primary)),
                                    ),
                                  const SizedBox(height: 3),
                                  Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.primary)),
                                  if ((p.area ?? '').isNotEmpty)
                                    Text(p.area!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (s != null || lines.isNotEmpty) ...[
                      _card(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_t('YOUR BOOKING'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.textSecondary)),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                if (s != null) ...[
                                  Container(
                                    width: 56,
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(12)),
                                    child: Column(
                                      children: [
                                        Text(_t(_months[s.month - 1]).toUpperCase(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.amber)),
                                        Text('${s.day}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white, height: 1.1)),
                                        Text(_t(_days[s.weekday - 1]), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xCCFFFFFF))),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                ],
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (s != null && day == null)
                                        Text(end == null ? _clock(s) : '${_clock(s)} – ${_clock(end!)}',
                                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.primary)),
                                      for (final (i, line) in lines.indexed)
                                        Text(line,
                                            style: TextStyle(
                                              fontSize: i == 0 && (s == null || day != null) ? 15 : 13,
                                              fontWeight: i == 0 && (s == null || day != null) ? FontWeight.w700 : FontWeight.w500,
                                              color: i == 0 && (s == null || day != null) ? AppColors.primary : AppColors.textSecondary,
                                            )),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    _offerStrip(),
                    _card(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (day != null) ...[
                            _row(_t('Booking price'), day!['full']['total']),
                            _row(_t('Advance now ({0}%)', [day!['advance_percent']]), day!['advance']),
                            _row('${_t('Balance')}${dueBy(day!['balance_due_at'])}', day!['balance']),
                            if (_paise(day!['balance']) > 0)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  day!['balance_online'] == true ? _t('Pay the balance in the app or at the place.') : _t('Pay the balance at the place.'),
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                              ),
                          ],
                          // A hall's advance is already listed above; only its tax and fee follow.
                          if (day == null)
                            _row(type == 'subscription' ? _t('Membership') : (type == 'balance' ? _t('Balance') : _t('Booking')), _paise(price['venue']['base']) + offerPaise),
                          if (addonsPaise > 0) _row('   ${_t('incl. kit rental')}', addonsPaise),
                          if (offer != null) _row(PaymentService.pick(offer!, 'title'), offerPaise, minus: true),
                          _row(_t('GST'), price['venue']['tax']),
                          // Points pay toward the fee and its GST together, so the fee shows as one line then.
                          if (pointsPaise > 0) ...[
                            _row(_t('Reservd fee with GST'), _paise(price['fee']['total']) + pointsPaise),
                            _row(_t('Reservd points'), pointsPaise, minus: true),
                          ] else ...[
                            _row(_t('Reservd fee'), price['fee']['base']),
                            _row(_t('GST on fee'), price['fee']['tax']),
                          ],
                          const Padding(padding: EdgeInsets.symmetric(vertical: 4), child: Divider(height: 1, color: AppColors.playerBorder)),
                          _row(day != null ? _t('Pay now') : _t('To pay'), total, bold: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _earnLine(),
                    if (cancel case final steps?) ...[
                      CancelSteps(cancel: steps),
                      const SizedBox(height: 12),
                    ],
                    for (final (i, line) in (cancel != null ? const <String>[] : policyLines).indexed)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(i == 0 ? Icons.verified_user_outlined : Icons.check_circle_outline_rounded, size: 17, color: AppColors.secondary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(line,
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 1.35,
                                    fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w400,
                                    color: i == 0 ? AppColors.secondary : AppColors.textSecondary,
                                  )),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(day != null ? _t('Pay now') : _t('To pay'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      Text(_money(total), style: AppFonts.score(fontSize: 22, color: AppColors.primary)),
                      if (freeTill(cancel) case final free?)
                        Text(free, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                    ],
                  ),
                ),
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, ReviewedQuote(quote, payload)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.amber,
                      foregroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(_t('Pay {0}', [_money(total)]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: Text(_t('Not now'))),
          ],
        ),
      ),
    );
  }
}


/// A note over the whole screen while the order is made and the payment page opens, so a tap
/// on Pay never looks like nothing happened. It also stops a second tap.
class _Busy {
  _Busy._(this._overlay, String text) : _text = ValueNotifier(text);

  final OverlayState _overlay;
  final ValueNotifier<String> _text;
  OverlayEntry? _entry;

  static _Busy? show(BuildContext context, String text) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return null;
    return _Busy._(overlay, text)..again(text);
  }

  void say(String text) => _text.value = text;

  void again(String text) {
    _text.value = text;
    if (_entry != null || !_overlay.mounted) return;
    _entry = OverlayEntry(
      builder: (_) => Material(
        color: Colors.black.withValues(alpha: 0.35),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 40),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.6)),
                const SizedBox(width: 14),
                Flexible(
                  child: ValueListenableBuilder<String>(
                    valueListenable: _text,
                    builder: (_, t, _) => Text(t,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    _overlay.insert(_entry!);
  }

  void hide() {
    _entry?.remove();
    _entry = null;
  }
}
