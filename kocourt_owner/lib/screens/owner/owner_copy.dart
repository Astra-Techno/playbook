import 'package:flutter/foundation.dart';
import 'package:kocourt_shared/kocourt_shared.dart' show StatusTag;
import 'package:shared_preferences/shared_preferences.dart';

import 'owner_tamil.dart';

/// English and Tamil labels for the owner shell. Any other code stays English.
const ownerLanguageKey = 'owner_language';

final ownerLanguage = ValueNotifier<String>('en');

String ownerLanguageCode(String? raw) => raw == 'ta' ? 'ta' : 'en';

String ownerPhrase(String? language, String key) {
  final code = ownerLanguageCode(language);
  return _phrases[code]?[key] ?? _phrases['en']?[key] ?? key;
}

/// Spoken name for a shell tab. The visible word stays short. The selected tab adds a state.
String ownerTabLabel(String? language, String key, {required bool selected}) {
  final name = ownerPhrase(language, key);
  if (!selected) return name;
  return '$name, ${ownerPhrase(language, 'selected')}';
}

/// Spoken name for one notification. An unread row says so.
String ownerNoticeLabel(String? language, String title, String body, {required bool unread}) {
  final line = '$title. $body';
  if (!unread) return line;
  return '$line, ${ownerPhrase(language, 'unread')}';
}

/// [english] in the owner's chosen language. Text with no translation stays English.
/// [variant] picks another Tamil line for the same English, e.g. a shorter one for a small tile.
String ot(String english, {String? variant}) {
  if (ownerLanguage.value != 'ta') return english;
  return (variant == null ? null : ownerTamil['$variant:$english']) ?? ownerTamil[english] ?? english;
}

/// A line with values in it: otf('{0} collected', ['₹500']).
String otf(String template, List<Object> values) {
  var text = ot(template);
  for (var i = 0; i < values.length; i++) {
    text = text.replaceAll('{$i}', '${values[i]}');
  }
  return text;
}

Future<void> loadOwnerLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  ownerLanguage.value = ownerLanguageCode(prefs.getString(ownerLanguageKey));
}

Future<void> chooseOwnerLanguage(String language) async {
  final code = ownerLanguageCode(language);
  ownerLanguage.value = code;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(ownerLanguageKey, code);
}

const _phrases = {
  'en': {
    'venues': 'Venues',
    'bookings': 'Bookings',
    'earnings': 'Earnings',
    'chat': 'Chat',
    'profile': 'Profile',
    'notifications': 'Notifications',
    'no_notifications': 'No notifications',
    'caught_up': 'You\'re all caught up',
    'language': 'Language',
    'english': 'English',
    'tamil': 'Tamil',
    'selected': 'selected',
    'unread': 'unread',
  },
  'ta': {
    'venues': 'அரங்கங்கள்',
    'bookings': 'முன்பதிவுகள்',
    'earnings': 'வருமானம்',
    'chat': 'அரட்டை',
    'profile': 'சுயவிவரம்',
    'notifications': 'அறிவிப்புகள்',
    'no_notifications': 'அறிவிப்புகள் இல்லை',
    'caught_up': 'எல்லாம் பார்த்துவிட்டீர்கள்',
    'language': 'மொழி',
    'english': 'English',
    'tamil': 'தமிழ்',
    'selected': 'தேர்ந்தெடுக்கப்பட்டது',
    'unread': 'படிக்கவில்லை',
  },
};

const _tamilDays = ['திங்கள்', 'செவ்வாய்', 'புதன்', 'வியாழன்', 'வெள்ளி', 'சனி', 'ஞாயிறு'];
const _tamilMonths = ['ஜன.', 'பிப்.', 'மார்.', 'ஏப்.', 'மே', 'ஜூன்', 'ஜூலை', 'ஆக.', 'செப்.', 'அக்.', 'நவ.', 'டிச.'];
const _englishDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _englishMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const _tamilMonthsLong = ['ஜனவரி', 'பிப்ரவரி', 'மார்ச்', 'ஏப்ரல்', 'மே', 'ஜூன்', 'ஜூலை', 'ஆகஸ்ட்', 'செப்டம்பர்', 'அக்டோபர்', 'நவம்பர்', 'டிசம்பர்'];
const _englishMonthsLong = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// Weekday letters for a calendar grid, Sunday first.
List<String> otWeekdayLetters() =>
    ownerLanguage.value == 'ta' ? const ['ஞா', 'தி', 'செ', 'பு', 'வி', 'வெ', 'ச'] : const ['S', 'M', 'T', 'W', 'T', 'F', 'S'];

/// "December 2026" / "டிசம்பர் 2026".
String otMonthYear(DateTime d) => '${(ownerLanguage.value == 'ta' ? _tamilMonthsLong : _englishMonthsLong)[d.month - 1]} ${d.year}';

/// "18 Dec" / "18 டிச.".
String otShortDate(DateTime d) => '${d.day} ${(ownerLanguage.value == 'ta' ? _tamilMonths : _englishMonths)[d.month - 1]}';

/// A booking or payment status tag in the owner's language; the colour still follows [status].
StatusTag otStatusTag(String status) => StatusTag.forBooking(status, label: ot(StatusTag.bookingStatusText(status)));

/// A day in the owner's language: "Today", "Tomorrow", "Yesterday" or "Wed 26 Nov"
/// (with the year when it differs). With [relative] false it is always the date.
String otDay(DateTime day, {DateTime? now, bool relative = true}) {
  final n = now ?? DateTime.now();
  if (relative) {
    final diff = DateTime(day.year, day.month, day.day).difference(DateTime(n.year, n.month, n.day)).inDays;
    if (diff == 0) return ot('Today');
    if (diff == 1) return ot('Tomorrow');
    if (diff == -1) return ot('Yesterday');
  }
  final tamil = ownerLanguage.value == 'ta';
  final weekday = (tamil ? _tamilDays : _englishDays)[day.weekday - 1];
  final month = (tamil ? _tamilMonths : _englishMonths)[day.month - 1];
  final base = '$weekday ${day.day} $month';
  return day.year == n.year ? base : '$base ${day.year}';
}
