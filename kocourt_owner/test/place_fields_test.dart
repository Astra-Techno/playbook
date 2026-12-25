import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/owner/owner_tamil.dart';
import 'package:kocourt_owner/screens/owner/place_fields.dart';

void main() {
  final setup = {
    'category': 'sports',
    'categories': [
      {'key': 'sports', 'model': 'slot', 'details': []},
      {
        'key': 'hall',
        'model': 'session',
        'label': 'Marriage & party hall',
        'details': [
          {'key': 'ac', 'type': 'enum', 'options': ['none', 'full']},
          {'key': 'rooms', 'type': 'number'},
          {'key': 'veg_only', 'type': 'bool'},
        ],
      },
      {'key': 'farmhouse', 'model': 'session', 'details': []},
    ],
    'ready': ['kind', 'profile', 'sessions'],
  };

  test('only kinds booked by the session are offered', () {
    expect(sessionCategories(setup).map((c) => c['key']), ['hall', 'farmhouse']);
    expect(isSessionPlace('hall'), isTrue);
    expect(isSessionPlace('sports'), isFalse);
    expect(isSessionPlace(null), isFalse);
    expect(detailFields(categoryOf(setup, 'hall')).map((f) => f['key']), ['ac', 'rooms', 'veg_only']);
    expect(categoryOf(setup, 'sports'), isNull);
  });

  test('what is missing reads as steps', () {
    expect(missingSteps(setup), hasLength(3));
    expect(missingSteps({'ready': []}), isEmpty);
  });

  test('the setup body keeps only filled-in details of this kind, as the right types', () {
    final body = setupBody(
      category: 'hall',
      capacity: ' 500 ',
      details: {'ac': 'full', 'rooms': '4', 'veg_only': true, 'pool': true, 'empty': ''},
      fields: detailFields(categoryOf(setup, 'hall')),
      advancePercent: '25',
      balanceDueDays: '7',
      balanceOnline: false,
      instantBooking: false,
      gstRegistered: true,
      gstin: ' 33aaaaa0000a1z5 ',
    );
    expect(body['capacity'], 500);
    expect(body['details'], {'ac': 'full', 'rooms': 4, 'veg_only': true});
    expect(body['advance_percent'], 25);
    expect(body['gstin'], '33AAAAA0000A1Z5');
    expect(body['instant_booking'], isFalse);
  });

  test('times typed loosely become HH:MM, and overnight sessions are spotted', () {
    expect(cleanClock('6'), '06:00');
    expect(cleanClock('16:30'), '16:30');
    expect(cleanClock(' 06:05 '), '06:05');
    expect(cleanClock('24:00'), isNull);
    expect(cleanClock('6 PM'), isNull);
    expect(endsNextDay('16:00', '01:00'), isTrue);
    expect(endsNextDay('12:00', '12:00'), isTrue);
    expect(endsNextDay('06:00', '15:00'), isFalse);
    expect(sessionHours({'start_time': '16:00', 'end_time': '01:00', 'ends_next_day': true}), '4 PM – 1 AM (next day)');
    expect(sessionHours({'start_time': '06:30', 'end_time': '15:00', 'ends_next_day': false}), '6:30 AM – 3 PM');
  });

  test('rupees use Indian grouping', () {
    expect(inr(500), '₹500');
    expect(inr(45000), '₹45,000');
    expect(inr(125000), '₹1,25,000');
    expect(inr(10000000), '₹1,00,00,000');
    expect(inr('40000.00'), '₹40,000');
  });

  test('rates in words', () {
    expect(rateWords({'price': 60000}), '₹60,000');
    expect(rateWords({'percent': -20}), '20% off');
    expect(rateWords({'percent': 12.5}), '12.5% more');
    expect(rateTemplate({'percent': -20}).$1, '{0}% off');
    expect(rateTemplate({'percent': -20}).$2, ['20']);
  });

  test('the month grid starts on Monday and pads both ends', () {
    final weeks = monthWeeks('2027-02'); // 1 Feb 2027 is a Monday
    expect(weeks.first.first, '2027-02-01');
    expect(weeks, hasLength(4));
    final march = monthWeeks('2027-03'); // 1 Mar 2027 is a Monday too; 31 days
    expect(march.last.where((d) => d != null), ['2027-03-29', '2027-03-30', '2027-03-31']);
    final may = monthWeeks('2027-05'); // starts on a Saturday
    expect(may.first.take(5).every((d) => d == null), isTrue);
    expect(may.first[5], '2027-05-01');
    expect(shiftMonth('2027-12', 1), '2028-01');
    expect(shiftMonth('2027-01', -1), '2026-12');
    expect(mondayFirst(['S', 'M', 'T', 'W', 'T', 'F', 'S']), ['M', 'T', 'W', 'T', 'F', 'S', 'S']);
  });

  test('a day reads as free, partly taken, full or past', () {
    Map<String, dynamic> day(List<String> s) => {'sessions': [for (final x in s) {'status': x}]};
    expect(dayState(day(['free', 'free'])), 'free');
    expect(dayState(day(['booked', 'free'])), 'some');
    expect(dayState(day(['booked', 'held'])), 'full');
    expect(dayState(day(['past', 'past'])), 'past');
    expect(dayState(null), 'none');
    expect(daysByDate({'days': [{'date': '2027-02-14', 'sessions': []}]}).keys, ['2027-02-14']);
  });

  test('a diary entry is checked before it is sent', () {
    ({Map<String, dynamic>? body, String? error}) entry({List<int> ids = const [3], String total = '85000', String advance = '', String? method}) => diaryBody(
          date: '2027-02-14',
          sessionIds: ids,
          spaceId: null,
          name: 'Lakshmi',
          phone: '98765 43210',
          event: 'Wedding',
          guests: '500',
          total: total,
          advance: advance,
          method: method,
          notes: '',
        );
    expect(entry(ids: []).error, 'Choose the sessions booked');
    expect(entry(total: '').error, isNotNull);
    expect(entry(advance: '90000').error, 'The advance cannot be more than the total');
    expect(entry(advance: '20000').error, 'Say how the advance was paid: cash or UPI');
    final ok = entry(advance: '20000', method: 'cash');
    expect(ok.error, isNull);
    expect(ok.body!['customer_phone'], '9876543210');
    expect(ok.body!['guests'], 500);
    expect(ok.body!['method'], 'cash');
    expect(ok.body!.containsKey('sub_court_id'), isFalse);
    expect(entry().body!.containsKey('method'), isFalse);
  });

  test('going back to hourly bookings sends only the sports kind', () {
    expect(hourlyAgainBody, {'category': 'sports'});
    expect(isSessionPlace(hourlyAgainBody['category']), isFalse);
  });

  test('every line on the hall, farm house and studio screens has Tamil', () {
    final keys = <String>{};
    for (final f in [
      'lib/screens/owner/place_setup_screen.dart',
      'lib/screens/owner/place_month_screen.dart',
      'lib/screens/owner/place_enquiries_screen.dart',
      'lib/screens/owner/place_balances_screen.dart',
    ]) {
      final src = File(f).readAsStringSync();
      for (final m in RegExp(r"\bot[f]?\(\s*'((?:[^'\\]|\\.)*)'").allMatches(src)) {
        if (!m.group(1)!.contains(r'$')) keys.add(m.group(1)!);
      }
    }
    for (final s in ['free', 'booked', 'held', 'blocked', 'past']) {
      keys.add(statusWord(s));
    }
    for (final s in ['free', 'some', 'full', 'past']) {
      keys.add(dayWord(s));
    }
    for (final o in ['none', 'partial', 'full', 'optional', 'mandatory', 'allowed', 'in_house', 'not_allowed']) {
      keys.add(optionWord(o));
    }
    keys.addAll(missingSteps({'ready': ['kind', 'profile', 'sessions']}));
    for (final s in ['new', 'quoted', 'booked', 'declined', 'expired', 'withdrawn']) {
      keys.add(enquiryStatusWord(s));
    }
    final now = DateTime(2027, 2, 10);
    for (final d in [null, '2027-02-10', '2027-02-11', '2027-02-09', '2027-02-05', '2027-02-20']) {
      keys.add(dueTemplate(d, now).$1);
    }
    for (final (price, note, hours) in [('', '', 48), ('5', 'x' * 301, 48), ('5', '', 12)]) {
      keys.add(quoteBody(price: price, note: note, hours: hours).error!);
    }
    keys.addAll(['Cash', 'UPI', 'the app']);
    final missing = [for (final k in keys) if (!ownerTamil.containsKey(k)) k];
    expect(missing, isEmpty);
  });

  test('enquiries: dates grouped, open states, quote body', () {
    final e = {
      'status': 'quoted',
      'sessions': [
        {'date': '2027-02-14', 'name': 'Morning'},
        {'date': '2027-02-14', 'name': 'Evening'},
        {'date': '2027-02-15', 'name': 'Morning'},
      ],
    };
    expect([for (final (d, n) in enquiryDates(e)) '$d ${n.join('+')}'], ['2027-02-14 Morning+Evening', '2027-02-15 Morning']);
    expect(enquiryOpen(e), isTrue);
    expect(enquiryOpen({'status': 'booked'}), isFalse);
    expect(enquiryRows({'enquiries': [e, 'x']}).length, 1);
    expect(enquiryRows(null), isEmpty);
    expect(quoteBody(price: '70,000', note: ' Food extra ', hours: 72).body, {'price': 70000, 'note': 'Food extra', 'valid_hours': 72});
    expect(quoteBody(price: '0', note: '', hours: 48).error, isNotNull);
    expect(enquiryStatusWord('quoted'), 'Quote sent');
  });

  test('balances: due lines by calendar day', () {
    final now = DateTime(2027, 2, 10, 23, 30);
    String due(String d) {
      final (t, v) = dueTemplate(d, now);
      return '$t $v';
    }

    expect(due('2027-02-10 06:00:00'), 'Due today []');
    expect(due('2027-02-11 00:00:00'), 'Due tomorrow []');
    expect(due('2027-02-13 00:00:00'), 'Due in {0} days [3]');
    expect(due('2027-02-09 00:00:00'), '1 day late []');
    expect(due('2027-02-06 00:00:00'), '{0} days late [4]');
    expect(dueTemplate(null, now).$1, 'No due date');
    expect(balanceRows({'balances': [{'amount': 5}]}).single['amount'], 5);
  });
}
