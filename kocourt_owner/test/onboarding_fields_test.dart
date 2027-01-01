import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt_owner/screens/onboarding/onboarding_fields.dart';
import 'package:kocourt_owner/screens/owner/member_fields.dart';

void main() {
  test('a case reads from the server shape', () {
    final c = SetupCase.fromJson({
      'id': 7,
      'revision': 4,
      'stage': 'draft',
      'source': 'assisted',
      'owner_phone': '******3210',
      'your_role': 'owner',
      'accepted': false,
      'cancelled': false,
      'draft': {
        'venue': {'name': 'Shuttle Club'},
        'schedule': {'courts': 3},
        'plans': [
          {'client_id': 'm', 'name': 'Morning', 'duration_days': 30, 'price': 1200},
        ],
      },
      'summary': {'can_confirm': false, 'missing': ['SCHEDULE']},
    });
    expect(c.id, 7);
    expect(c.venueName, 'Shuttle Club');
    expect(c.plans, hasLength(1));
    expect(c.canEdit, isFalse, reason: 'the owner of an assisted setup only checks the summary');
    expect(c.missing, ['SCHEDULE']);
    expect(missingLines(c.missing).single, contains('six questions'));
  });

  test('the six answers check before saving', () {
    final a = SixAnswers(sport: 'badminton', courts: '3', open: '05:00', close: '22:00', priceNormal: '500', pricePeak: '');
    expect(a.problems(), isEmpty);
    expect(a.toStep(), {'sport': 'badminton', 'courts': 3, 'open': '05:00', 'close': '22:00', 'price_normal': 500.0, 'collection': 'desk'});
    expect(SixAnswers(sport: '', courts: '0', open: '22:00', close: '06:00', priceNormal: '').problems(), hasLength(4));
    expect(SixAnswers(sport: 'turf', courts: '1', open: '06:00', close: '24:00', priceNormal: '800', pricePeak: '₹1,000').toStep()['price_peak'], 1000.0);
  });

  test('clock and rupee labels read naturally', () {
    expect(clockLabel('05:00'), '5 AM');
    expect(clockLabel('17:00'), '5 PM');
    expect(clockLabel('24:00'), 'Midnight');
    expect(clockLabel('12:00'), 'Noon');
    expect(inr(123456), '₹1,23,456');
    expect(inr(500), '₹500');
    expect(inr(499.5), '₹499.50');
    expect(setupHours(closing: true).last, '24:00');
  });

  test('blank plan rows are dropped and ids stay unique', () {
    final plans = [PlanDraft(clientId: 'plan-1', name: 'Morning', days: '30', price: '1200'), PlanDraft(clientId: 'plan-2')];
    expect(plansStep(plans), [
      {'client_id': 'plan-1', 'name': 'Morning', 'duration_days': 30, 'price': 1200.0},
    ]);
    expect(nextPlanId(plans), 'plan-3');
  });

  test('the summary card lists courts, prices, plans, members and defaults', () {
    final lines = summaryLines({
      'courts': ['Court 1', 'Court 2', 'Court 3'],
      'sport': 'badminton',
      'hours': {'open': '05:00', 'close': '22:00'},
      'prices': {'normal': 500, 'evening_weekend': 600, 'evening_start': '17:00', 'evening_end': '21:00'},
      'plans': [
        {'name': 'Morning', 'duration_days': 30, 'price': 1200},
      ],
      'members': {'ready': 33, 'owing': 4, 'total_owed': 2300},
      'defaults': {'payment': 'Cash or UPI at the desk', 'visibility': 'Private'},
    });
    final byLabel = {for (final (k, v) in lines) k: v};
    expect(byLabel['Courts'], '3 · Badminton');
    expect(byLabel['Hours'], '5 AM to 10 PM');
    expect(byLabel['Normal price'], '₹500 an hour');
    expect(byLabel['Evening and weekend'], contains('₹600 an hour'));
    expect(byLabel['Members'], '33 · 4 owe ₹2,300 in total');
    expect(byLabel['Players'], 'Private');
  });

  test('ledger rows and the review counts', () {
    final rows = [LedgerRow(name: 'Ravi K', plan: 'Morning', paidOn: '01-01-2027'), LedgerRow()];
    expect(ledgerRowsBody(rows), hasLength(1));
    final checked = CheckedRow.fromJson({
      'row_no': 2,
      'data': {'name': 'Ravi K'},
      'result': 'needs_fix',
      'reasons': [
        {'code': 'DUPLICATE_NAME', 'en': 'Ravi K appears twice, keep both?', 'ta': 'இரண்டு முறை'},
      ],
    });
    expect(checked.duplicateName, isTrue);
    expect(checked.reason('ta'), 'இரண்டு முறை');
    expect(checked.reason('en'), contains('keep both?'));
    final counts = {'total': 35, 'ready': 32, 'needs_fix': 3, 'set_aside': 0, 'ending_this_week': 6, 'owing': 4, 'total_owed': 2300};
    expect(importHeadline(counts), '35 members, 32 ready, 3 need a fix');
    expect(importSubline(counts), '6 end this week · 4 owe ₹2,300 in total');
  });

  test('plan words map once per spelling group', () {
    final w = PlanWord.fromJson({'key': 'mrng', 'words': ['Morning', 'mrng'], 'members': 19, 'plan_client_id': 'm'});
    expect(w.label, 'Morning / mrng (19 members)');
    expect(planMapBody([w]), {
      'map': {'Morning': 'm'},
    });
  });

  test('the go-live card picks its words from the state', () {
    final draft = GoLiveStatus.fromJson({'state': 'draft', 'checks': [{'ok': false, 'message': 'Players can find the venue on the map.'}]});
    expect(draft.headline, startsWith('Private'));
    expect(draft.missing, ['Players can find the venue on the map.']);
    final approved = GoLiveStatus.fromJson({'state': 'approved', 'can_publish': true});
    expect(approved.canPublish, isTrue);
    expect(GoLiveStatus.fromJson({'state': 'live', 'bookable': false}).headline, 'Not taking new bookings');
    expect(GoLiveStatus.fromJson({'state': 'live', 'suspended': true}).headline, 'Suspended by KoCourt');
  });

  test('members brought over from the ledger show their dues and missing phone', () {
    expect(memberOwes({'owes': 500}), 500);
    expect(memberOwes({}), 0);
    expect(memberNoPhone({'no_phone': true}), isTrue);
    expect(memberNoPhone({'no_phone': false}), isFalse);
    expect(collectDueBody('₹1,200', 'external_upi'), {'amount': 1200.0, 'method': 'external_upi'});
    expect(collectDueBody('500', 'anything'), {'amount': 500.0, 'method': 'cash'});
    expect(rupeeInput(499.5), '499.50');
    expect(spokenPhone('9876543210'), '98765 43210');
    expect(spokenPhone('******3210'), '******3210');
  });
}
