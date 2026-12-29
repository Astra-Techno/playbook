import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/core/lang.dart';
import 'package:kocourt/core/tamil.dart';
import 'package:kocourt/screens/saved/saved_logic.dart';

void main() {
  setUp(() => playerLanguage.value = 'en');

  test('Saved chips: All, then each section with how many', () {
    final places = [
      {'id': 1, 'section': 'sports'},
      {'id': 2, 'section': 'beauty'},
      {'id': 3, 'section': 'sports'},
    ];
    expect(savedChips(places).map((c) => (c.$1, c.$3)), [('all', 3), ('sports', 2), ('beauty', 1)]);
    expect(savedIn(places, 'sports').map((p) => p['id']), [1, 3]);
    expect(savedIn(places, 'all').length, 3);
  });

  test('a watch says when and which court', () {
    final now = DateTime(2027, 1, 1, 10);
    expect(watchLine({'day': '2027-01-02', 'start_hour': 18, 'end_hour': 20}, now: now), 'Tomorrow · 6–8 PM · any court');
    expect(watchLine({'day': '2027-01-09', 'start_hour': 7, 'end_hour': 8, 'sub_court': 'Court A'}, now: now), 'Sat 9 Jan · 7–8 AM · Court A');
    expect(watchTold({'state': 'told'}), isTrue);
  });

  test('Book again: title, line, button and link', () {
    final a = {
      'court_id': 5, 'venue': 'Smash Arena', 'date': '2027-01-05', 'start': '2027-01-05 18:00:00', 'hours': 2,
      'sub_court_id': 9, 'sub_court': 'Court A', 'weeks': 3, 'price': 800, 'offer_price': 640,
    };
    expect(againTitle(a), 'Tuesday 6 PM at Smash Arena?');
    expect(againLine(a), 'You played there 3 times in the last 5 weeks. Court A is free.');
    expect(againButton(a), 'Book ₹640');
    expect(againButton({...a, 'offer_price': null}), 'Book ₹800');
    expect(againLink(a), '/courts/5?date=2027-01-05&hour=18&hours=2&space=9');
    expect(againLink({...a, 'hours': 1, 'sub_court_id': null}), '/courts/5?date=2027-01-05&hour=18');
    expect(againKey(a), '5:2027-01-05:2027-01-05 18:00:00');
  });

  test('reminder times read as words', () {
    expect(reminderLeads.map(leadLabel), ['Off', '1 hour before', '2 hours before', '4 hours before', '1 day before']);
  });

  test('every new line has Tamil', () {
    final lines = [
      'Any court', 'any court', '{0} {1} at {2}?', 'You played there {0} times in the last 5 weeks.', 'A court is free.',
      '{0} is free.', 'Off', '1 hour before', '1 day before', '{0} hours before', 'Removed from Saved', 'Saved',
      'Tap the heart on any place to keep it here.', 'Nothing saved yet.', 'Find places', 'Remove from Saved',
      'Tell me when it frees up', 'If someone cancels, we send you a message straight away. The first to book gets it.',
      'It freed up: book now', 'Watching', 'Stop watching', 'Reminders', 'Before a booking',
      'A message with your ticket before you play', "Slots I'm watching", 'When a full hour frees up', 'Offers at saved places',
      'When a place you saved starts an offer', 'Reminders come on your phone and in Notifications. They are for sports bookings for now.',
      "We'll tell you", '{0} is full', 'Want a message if it frees up? The first to book gets it.', 'Only {0}', 'Tell me',
      'Pick {0} instead', 'No later hour is free today. Try another date.', 'Saved. Tap to remove.', 'Changes saved',
      'Book again', 'Not now', 'Book {0}', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
    ];
    expect(lines.where((l) => !playerTamil.containsKey(l)), isEmpty);
  });
}
