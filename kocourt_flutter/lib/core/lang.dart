import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kocourt_shared/core/format.dart';

import 'tamil.dart';

/// The customer's language: 'en' or 'ta'. Screens read it through [tr] when they build.
const playerLanguageKey = 'player_language';

final playerLanguage = ValueNotifier<String>('en');

String playerLanguageCode(String? raw) => raw == 'ta' ? 'ta' : 'en';

bool get inTamil => playerLanguage.value == 'ta';

/// [english] in the chosen language. Text with no Tamil yet stays English.
String tr(String english) => inTamil ? (playerTamil[english] ?? english) : english;

/// A line with values in it: trf('{0} spots left', [3]).
String trf(String template, List<Object?> values) {
  var text = tr(template);
  for (var i = 0; i < values.length; i++) {
    text = text.replaceAll('{$i}', '${values[i] ?? ''}');
  }
  return text;
}

/// A server label in the chosen language: label_ta when Tamil is picked and the server has one.
String trLabel(Map? item, [String field = 'label']) {
  final english = '${item?[field] ?? ''}';
  if (!inTamil) return english;
  final tamil = '${item?['${field}_ta'] ?? ''}'.trim();
  return tamil.isNotEmpty ? tamil : tr(english);
}

Future<void> loadPlayerLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  playerLanguage.value = playerLanguageCode(prefs.getString(playerLanguageKey));
}

Future<void> choosePlayerLanguage(String language) async {
  final code = playerLanguageCode(language);
  playerLanguage.value = code;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(playerLanguageKey, code);
}

const _tamilDays = ['திங்கள்', 'செவ்வாய்', 'புதன்', 'வியாழன்', 'வெள்ளி', 'சனி', 'ஞாயிறு'];
const _tamilMonths = ['ஜன.', 'பிப்.', 'மார்.', 'ஏப்.', 'மே', 'ஜூன்', 'ஜூலை', 'ஆக.', 'செப்.', 'அக்.', 'நவ.', 'டிச.'];

/// [friendlyDay] in the chosen language: "Today", "Wed 26 Nov", or "இன்று", "புதன் 26 நவ.".
String trDay(DateTime day, {DateTime? now}) {
  if (!inTamil) return friendlyDay(day, now: now);
  final n = now ?? DateTime.now();
  final diff = DateTime(day.year, day.month, day.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  if (diff == 0) return 'இன்று';
  if (diff == 1) return 'நாளை';
  if (diff == -1) return 'நேற்று';
  final base = '${_tamilDays[day.weekday - 1]} ${day.day} ${_tamilMonths[day.month - 1]}';
  return day.year == n.year ? base : '$base ${day.year}';
}

/// A short weekday or month name ("Mon", "Dec") in the chosen language.
String trWeekday(DateTime day) => inTamil ? _tamilDays[day.weekday - 1] : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][day.weekday - 1];
String trMonth(DateTime day) => inTamil ? _tamilMonths[day.month - 1] : const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][day.month - 1];
