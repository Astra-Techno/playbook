import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/core/ask_in_turn.dart';

void main() {
  test('a second ask waits until the first box has closed', () async {
    final order = <String>[];
    final first = Completer<bool>();
    final a = askInTurn(() {
      order.add('notifications asked');
      return first.future;
    });
    final b = askInTurn(() async {
      order.add('location asked');
      return true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(order, ['notifications asked'], reason: 'location must not be asked while the notifications box is open');
    first.complete(true);
    expect(await a, isTrue);
    expect(await b, isTrue);
    expect(order, ['notifications asked', 'location asked']);
  });

  test('an ask that fails does not stop the next one', () async {
    final failed = askInTurn<bool>(() async => throw StateError('refused'));
    final next = askInTurn(() async => 'asked');
    await expectLater(failed, throwsStateError);
    expect(await next, 'asked');
  });
}
