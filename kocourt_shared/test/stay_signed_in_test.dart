import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers each address with the status and body given for it.
class _Server implements HttpClientAdapter {
  _Server(this.answers);
  final Map<String, (int, Map<String, dynamic>)> answers;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final (status, body) = answers[options.path]!;
    return ResponseBody.fromString(jsonEncode(body), status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('only a refusal of the key the app holds signs the customer out', () async {
    SharedPreferences.setMockInitialValues({});
    await Api().init();
    Api().setToken('new-key');
    var signedOut = 0;
    Api().onUnauthorized = () async => signedOut++;
    Api().dio.httpClientAdapter = _Server({
      '/explore/home': (404, {'message': 'Not found'}), // an older live server
      '/places/1/offers': (404, {'error': 'Place not found'}),
      '/bookings': (401, {'message': 'Unauthenticated'}),
    });

    await expectLater(Api().get('/explore/home'), throwsA(isA<DioException>()));
    await expectLater(Api().get('/places/1/offers', quiet: true), throwsA(isA<DioException>()));
    expect(signedOut, 0, reason: 'a missing address or a quiet part is not a sign-in problem');

    await expectLater(Api().get('/bookings'), throwsA(isA<DioException>()));
    expect(signedOut, 1, reason: 'the server refused the key the app holds');

    Api().onUnauthorized = null;
    Api().setToken(null);
  });

  test('a refusal of a request sent with another key or none is ignored', () {
    expect(Api.sentWithKey({'X-Auth-Token': 'new-key'}, 'new-key'), isTrue);
    expect(Api.sentWithKey({'X-Auth-Token': 'old-key'}, 'new-key'), isFalse);
    expect(Api.sentWithKey({}, 'new-key'), isFalse);
  });
}
