import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers every request like the old live server does for an address it lacks.
class _OldServer implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString(jsonEncode({'error': 'Place not found'}), 404, headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      });

  @override
  void close({bool force = false}) {}
}

void main() {
  test('an optional part that fails shows no pop-up; an ordinary request still does', () async {
    SharedPreferences.setMockInitialValues({});
    await Api().init();
    Api().dio.httpClientAdapter = _OldServer();
    final said = <String>[];
    final sub = ApiErrorBus.messages.listen(said.add);

    await expectLater(Api().get('/places/1/offers', quiet: true), throwsA(isA<DioException>()));
    await Future<void>.delayed(Duration.zero);
    expect(said, isEmpty, reason: 'the place page just leaves "Offers here" out');

    await expectLater(Api().get('/places/1/enquiries'), throwsA(isA<DioException>()));
    await Future<void>.delayed(Duration.zero);
    expect(said, ['Place not found']);
    await sub.cancel();
  });
}
