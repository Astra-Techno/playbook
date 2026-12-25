import 'dart:async';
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
import '../core/player_copy.dart';
import '../core/refund_terms.dart';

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

  /// Refund policy as short lines, shown before cancelling. Checkout names clock times instead ([refundLines]).
  static List<String> refundTermLines(Map policy, {bool membership = false}) => [
        if (membership) tr('Membership cancellations are reviewed by support')
        else if (policy['cancellation.enabled'] == true) ...[
          tr('Full refund up to {0} h before play', [policy['cancellation.full_hours']]),
          tr('{0}% refund up to {1} h before', [policy['cancellation.partial_percent'], policy['cancellation.partial_hours']]),
          num.tryParse('${policy['cancellation.late_percent']}') == 0 ? tr('No refund after that') : tr('{0}% refund after that', [policy['cancellation.late_percent']]),
        ] else
          tr('This venue does not allow cancellations by players'),
        tr('If the venue cancels, you get the full amount back'),
        tr('Refunds reach your payment method in about {0} working days', [policy['refund.expected_days']]),
      ];

  /// Create order and process payment.
  static Future<PaymentResult> processPayment({
    required BuildContext context,
    required double amount,
    required String type,
    required Map<String, dynamic> payload,
    /// What is being paid for, e.g. ['Smash Arena · Court A', 'Fri 18 Dec · 5:00 PM – 6:00 PM'].
    List<String> summary = const [],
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
      final policyLines = refundLines(policy,
          membership: type == 'subscription', starts: gameStarts(payload), feePaise: paise(price['fee']['total']));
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
                  Text(tr('Review and pay'), style: AppFonts.display(fontSize: 20, color: brand.ink)),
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
                          row(tr(type == 'subscription' ? 'Membership' : 'Court booking'), price['venue']['base']),
                          if (quote['snapshot']['addons'] is Map) row('   ${tr('of this, kit rental')}', quote['snapshot']['addons']['paise']),
                          row(tr('GST'), price['venue']['tax']),
                          row(tr('KoCourt fee'), price['fee']['base']),
                          row(tr('GST on the fee'), price['fee']['tax']),
                          const Divider(height: 20),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(child: Text(tr('Total'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: brand.ink))),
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
                      child: Text(tr('Pay {0}', [money(total)]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                  TextButton(onPressed: () => Navigator.pop(sheet, false), child: Text(tr('Not now'))),
                ],
              ),
            ),
          );
        },
      );
      if (accepted != true) return PaymentResult(success: false, error: 'Payment cancelled');
      final orderRes = await Api().post('/payments/create-order', data: {
        'amount': quote['amount'],
        'type': type,
        'payload': payload,
        'quote_hash': quote['quote_hash'],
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
            ? tr('We could not confirm your payment. If you were charged, do not pay again: check My Bookings and Payments, or contact support with order {0}.', [orderId])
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
