import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  DioException error(DioExceptionType type, {int? status}) => DioException(
        requestOptions: RequestOptions(path: '/payments/verify'),
        type: type,
        response: status == null ? null : Response(requestOptions: RequestOptions(path: '/payments/verify'), statusCode: status),
      );

  test('verify is retried only when no reply reached the app', () {
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.receiveTimeout)), isTrue);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.connectionError)), isTrue);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.badResponse, status: 402)), isFalse);
    expect(PaymentService.shouldRetryVerify(error(DioExceptionType.cancel)), isFalse);
  });
}
