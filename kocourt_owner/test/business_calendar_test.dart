import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/business_calendar.dart';

void main() {
  test('Add booking and the calendar follow the kind of business: only sports books court hours', () {
    expect(bookingStyleFor('caterer'), 'service');
    expect(bookingStyleFor('photographer'), 'service');
    expect(bookingStyleFor('hall'), 'session');
    expect(bookingStyleFor('salon'), 'appointment');
    expect(bookingStyleFor('plumber'), 'visit');
    expect(bookingStyleFor('tuition'), 'classes');
    expect(bookingStyleFor('badminton'), 'hourly');
    expect(bookingStyleFor(null), 'hourly');
  });
}
