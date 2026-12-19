import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  DioException error(DioExceptionType type, {int? status}) => DioException(
        requestOptions: RequestOptions(path: '/payments/verify'),
        type: type,
        response: status == null ? null : Response(requestOptions: RequestOptions(path: '/payments/verify'), statusCode: status),
      );

  test('verify is retried when no reply reached the app', () {
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.receiveTimeout)), isTrue);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.connectionError)), isTrue);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.badResponse, status: 402)), isFalse);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.cancel)), isFalse);
  });

  test('verify is retried after a temporary gateway or server failure', () {
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.badResponse, status: 502)), isTrue);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.badResponse, status: 503)), isTrue);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.badResponse, status: 504)), isTrue);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.badResponse, status: 409)), isFalse);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.badResponse, status: 403)), isFalse);
  });

  test('verify retries are limited and spaced out', () {
    expect(PaymentService.maxVerifyAttempts, 4);
    expect(PaymentService.verifyRetryDelay(1), const Duration(seconds: 2));
    expect(PaymentService.verifyRetryDelay(3), const Duration(seconds: 6));
  });
}
