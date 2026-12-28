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

class PaymentResult {
  final bool success;
  final String? orderId;
  final String? error;
  final Map<String, dynamic>? verifyData;

  PaymentResult({required this.success, this.orderId, this.error, this.verifyData});
}

class PaymentService {
  static bool? _isDemo;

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
  }) async {
    if (_busy) return PaymentResult(success: false, error: 'A payment is already in progress');
    _busy = true;
    try {
      return await _processPayment(context: context, amount: amount, type: type, payload: payload, summary: summary, eventStart: eventStart);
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
  }) async {
    try {
      final quote = (await Api().post('/payments/quote', data: {
        'type': type, 'payload': payload,
      })).data;
      if (!context.mounted) return PaymentResult(success: false, error: 'Checkout closed');
      final price = quote['snapshot']['price'];
      final policy = quote['snapshot']['policy'];
      int paise(dynamic v) => (v is num ? v : num.tryParse('$v') ?? 0).round();
      String money(dynamic v) => rupees(paise(v) / 100);
      final total = paise(price['total']);
      final day = quote['snapshot']['day'] is Map ? quote['snapshot']['day'] as Map : null;
      final policyLines = (day != null || type == 'balance') && eventStart != null
          ? dayTermLines(policy, eventStart)
          : refundTermLines(policy, membership: type == 'subscription');
      String dueBy(Object? at) {
        final d = DateTime.tryParse('${at ?? ''}'.replaceFirst(' ', 'T'));
        return d == null ? '' : ', due by ${friendlyDay(d)}';
      }
      final accepted = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (sheet) {
          final brand = sheet.brand;
          Widget row(String label, dynamic value) {
            if (paise(value) == 0) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(child: Text(label, style: const TextStyle(color: AppColors.textSecondary, fontSize: 14))),
                  Text(money(value), style: AppFonts.score(fontSize: 16, color: brand.ink)),
                ],
              ),
            );
          }

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Review and pay', style: AppFonts.display(fontSize: 20, color: brand.ink)),
                  const SizedBox(height: 8),
                  for (final (i, line) in summary.indexed)
                    Text(line,
                        style: TextStyle(
                          fontSize: i == 0 ? 15 : 14,
                          fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                          color: i == 0 ? brand.ink : AppColors.textSecondary,
                        )),
                  const SizedBox(height: 16),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (day != null) ...[
                            row('Booking price', day['full']['total']),
                            row('Advance now (${day['advance_percent']}%)', day['advance']),
                            row('Balance${dueBy(day['balance_due_at'])}', day['balance']),
                            if (paise(day['balance']) > 0)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  day['balance_online'] == true ? 'Pay the balance in the app or at the place.' : 'Pay the balance at the place.',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                              ),
                            const Divider(height: 20),
                          ],
                          // A hall's advance is already listed above; only its tax and fee follow.
                          if (day == null)
                            row(type == 'subscription' ? 'Membership' : (type == 'balance' ? 'Balance' : 'Court booking'), price['venue']['base']),
                          if (quote['snapshot']['addons'] is Map) row('   incl. kit rental', quote['snapshot']['addons']['paise']),
                          row('GST', price['venue']['tax']),
                          row('KoCourt fee', price['fee']['base']),
                          row('GST on fee', price['fee']['tax']),
                          const Divider(height: 20),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(child: Text(day != null ? 'Pay now' : 'Total', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: brand.ink))),
                              Text(money(total), style: AppFonts.score(fontSize: 30, color: brand.ink)),
                            ],
                          ),
                          const SizedBox(height: 16),
                          for (final line in policyLines)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.check_circle_outline_rounded, size: 16, color: brand.primary),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(line, style: const TextStyle(fontSize: 13, height: 1.35, color: AppColors.textSecondary))),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheet, true),
                      style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      child: Text('Pay ${money(total)}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  TextButton(onPressed: () => Navigator.pop(sheet, false), child: const Text('Not now')),
                ],
              ),
            ),
          );
        },
      );
      if (accepted != true) return PaymentResult(success: false, error: 'Payment cancelled');
      final orderRes = await _createOrder({
        'amount': quote['amount'],
        'type': type,
        'payload': payload,
        'quote_hash': quote['quote_hash'],
        'idempotency_key': newIdempotencyKey(),
      });

      return await _checkout(Map<String, dynamic>.from(orderRes.data as Map));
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
  static Future<PaymentResult> _checkout(Map<String, dynamic> orderData) async {
    final orderId = orderData['order_id']?.toString() ?? '';
    final isDemo = orderData['demo'] == true;

    if (isDemo) {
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

    final gatewayResult = await _openCashfreeCheckout(cfPayment);

    if (!gatewayResult) {
      return PaymentResult(success: false, orderId: orderId, error: 'Payment cancelled or failed');
    }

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
