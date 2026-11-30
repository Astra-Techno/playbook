import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

void main() {
  test('kind labels', () {
    expect(eventKindLabel('run'), 'Run');
    expect(eventKindLabel('trial'), 'Selection trial');
    expect(eventKindLabel(null), 'Tournament');
  });

  test('entry messages', () {
    expect(eventEntryMessage('confirmed'), "You're in.");
    expect(eventEntryMessage('pending_approval', fee: '200.00', payAtEvent: true), contains('Pay ₹200 at the event'));
    expect(eventEntryMessage('pending_approval'), 'Waiting for the organiser to confirm you.');
    expect(eventEntryMessage('waitlisted'), contains('waitlist'));
    expect(eventEntryMessage('cancelled'), '');
  });

  test('spots and fee labels', () {
    expect(eventSpotsLeft(300, 142), '158 left');
    expect(eventSpotsLeft(10, 10), 'Full');
    expect(eventSpotsLeft(0, 5), isNull);
    expect(eventFeeLabel('0.00'), 'Free');
    expect(eventFeeLabel(null), 'Free');
    expect(eventFeeLabel('1500'), '₹1,500');
  });

  test('partner names and entry checks', () {
    expect(entryPartners(' Ravi \nPriya\n\nravi, Sam '), ['Ravi', 'Priya', 'Sam']);
    expect(entryProblem('doubles', ['Ravi']), isNull);
    expect(entryProblem('doubles', []), isNotNull);
    expect(entryProblem('team', ['A', 'B']), isNull);
    expect(entryProblem('team', List.generate(13, (i) => 'P$i')), isNotNull);
    expect(entryProblem('singles', []), isNull);
  });
}
