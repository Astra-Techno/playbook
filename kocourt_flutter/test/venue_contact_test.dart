import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/court_details/venue_contact.dart';

void main() {
  test('call and WhatsApp need a 10-digit phone', () {
    expect(venueCallUri('98765 43210').toString(), 'tel:+919876543210');
    expect(venueCallUri(null), isNull);
    expect(venueCallUri('12345'), isNull);
    expect(venueWhatsAppUri('9876543210', 'Kick Arena').toString(), startsWith('https://wa.me/919876543210?text='));
    expect(venueWhatsAppUri('', 'Kick Arena'), isNull);
  });

  test('directions use the pin, else the address', () {
    expect(venueDirectionsUri('9.45', '77.80', 'Main Rd').toString(), 'https://www.google.com/maps/dir/?api=1&destination=9.45,77.8');
    expect(venueDirectionsUri(null, null, 'Main Rd, Sivakasi').toString(), contains('query=Main%20Rd%2C%20Sivakasi'));
    expect(venueDirectionsUri('0', '0', ''), isNull);
  });
}
