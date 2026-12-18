import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  test('lists show the cheapest bookable space, not the base rate', () {
    expect(venueRateLabel({'hourly_rate': '100.00', 'from_rate': '300.00', 'rate_varies': false}), '₹300/hr');
  });

  test('"from" when the spaces cost different amounts', () {
    expect(venueRateLabel({'hourly_rate': '400.00', 'from_rate': '50.00', 'rate_varies': true}), 'from ₹50/hr');
  });

  test('older payloads fall back to the venue rate; no rate shows nothing', () {
    expect(venueRateLabel({'hourly_rate': '600.00'}), '₹600/hr');
    expect(venueRateLabel({}), '');
  });
}
