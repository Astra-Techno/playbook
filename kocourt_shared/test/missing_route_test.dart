import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/core/api.dart';

void main() {
  test('only a GET the server has no address for stays quiet', () {
    expect(Api.isMissingRoute('GET', 404, {'message': 'Not found'}), isTrue, reason: 'an app newer than the live server');
    expect(Api.isMissingRoute('POST', 404, {'message': 'Not found'}), isFalse, reason: 'a failed action is always said');
    expect(Api.isMissingRoute('GET', 404, {'message': 'Booking not found'}), isFalse, reason: 'a real answer from a known address');
    expect(Api.isMissingRoute('GET', 404, {'message': 'Not found', 'new_user': true}), isFalse);
    expect(Api.isMissingRoute('GET', 500, {'message': 'Not found'}), isFalse);
  });
}
