import 'package:flutter_test/flutter_test.dart';
import 'package:kocourt/screens/matches/match_roster.dart';

void main() {
  test('another player can join a match the host just created', () {
    expect(matchSpotsLeft(1, 1), 1);
    expect(matchIsFull(1, 1), isFalse);
    expect(matchIsFull(1, 2), isTrue);
    expect(matchSpotsLeft(2, 1), 2);
  });

  test('user ids from the api match the signed-in player', () {
    expect(sameUser('4', 4), isTrue);
    expect(sameUser('4', 9), isFalse);
    expect(sameUser(null, 4), isFalse);
  });

  test('a string match id can be joined', () {
    expect(matchId('12'), 12);
    expect(matchId(0), isNull);
  });

  test('a game whose start time has passed is expired and sorts after upcoming ones', () {
    final now = DateTime(2026, 12, 3, 10);
    final past = {'id': 1, 'date': '2026-12-01', 'start_time': '18:00:00'};
    final earlierToday = {'id': 2, 'date': '2026-12-03', 'start_time': '07:00:00'};
    final tonight = {'id': 3, 'date': '2026-12-03', 'start_time': '19:00:00'};
    final tomorrow = {'id': 4, 'date': '2026-12-04', 'start_time': '06:00:00'};
    expect(matchExpired(past, now), isTrue);
    expect(matchExpired(earlierToday, now), isTrue, reason: 'same day, but the time has gone');
    expect(matchExpired(tonight, now), isFalse);
    expect(matchExpired({'id': 5}, now), isFalse, reason: 'no date: leave it open');
    expect(sortMatches([past, tomorrow, earlierToday, tonight], now).map((m) => m['id']), [3, 4, 2, 1]);
  });
}
