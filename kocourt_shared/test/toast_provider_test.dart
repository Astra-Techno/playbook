import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/providers/toast_provider.dart';

void main() {
  test('a toast can carry a button and stays longer', () {
    fakeAsync((clock) {
      final toasts = ToastProvider();
      var tapped = false;
      toasts.show('Next free slot is 7 PM', actionLabel: 'Select', onAction: () => tapped = true);
      expect(toasts.toasts.single.actionLabel, 'Select');
      toasts.toasts.single.onAction!();
      expect(tapped, isTrue);
      clock.elapse(const Duration(seconds: 4));
      expect(toasts.toasts, hasLength(1), reason: 'still there after a plain toast would have gone');
      clock.elapse(const Duration(seconds: 3));
      expect(toasts.toasts, isEmpty);
    });
  });

  test('a plain toast still goes after 3.5 seconds', () {
    fakeAsync((clock) {
      final toasts = ToastProvider();
      toasts.info('Saved');
      clock.elapse(const Duration(milliseconds: 3600));
      expect(toasts.toasts, isEmpty);
    });
  });
}
