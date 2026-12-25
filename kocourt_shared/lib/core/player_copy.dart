import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';

/// English and Tamil for the player side. The Tamil lines live in one file shared
/// with the website (assets/i18n/player_ta.json), keyed by the English text; a line
/// without a translation stays English. Only the player app loads it, so shared
/// widgets keep their English in the owner app, which has its own Tamil.
const _prefsKey = 'player_language';
const _asset = 'packages/kocourt_shared/assets/i18n/player_ta.json';

Map<String, String> _lines = const {};
Map<String, String> _weekdays = const {};
Map<String, String> _shortWeekdays = const {};
Map<String, String> _months = const {};

/// 'en' or 'ta'.
final playerLanguage = ValueNotifier<String>('en');

bool get _tamil => playerLanguage.value == 'ta';

/// Reads the language the player chose; call once before the app starts.
Future<void> loadPlayerLanguage() async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getString(_prefsKey) == 'ta') await _use('ta');
}

/// Changes the language and remembers it on this phone.
Future<void> choosePlayerLanguage(String code) async {
  await _use(code == 'ta' ? 'ta' : 'en');
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_prefsKey, playerLanguage.value);
}

Future<void> _use(String code) async {
  if (code == 'ta' && _lines.isEmpty) usePlayerTamil(await rootBundle.loadString(_asset));
  playerLanguage.value = code;
}

/// Takes the Tamil lines from the file's text (tests pass it in directly).
@visibleForTesting
void usePlayerTamil(String json) {
  final data = jsonDecode(json) as Map<String, dynamic>;
  Map<String, String> strings(Object? map) => {for (final e in (map as Map).entries) '${e.key}': '${e.value}'};
  _lines = {for (final section in (data['lines'] as Map).values) ...strings(section)};
  _weekdays = strings(data['days']);
  _shortWeekdays = strings(data['days_short']);
  _months = strings(data['months']);
}

/// `tr('{0} courts free', [3])`: the line in the chosen language with its values filled in.
String tr(String text, [List<Object?> values = const []]) {
  final line = _tamil ? _lines[text] ?? text : text;
  if (values.isEmpty) return line;
  return line.replaceAllMapped(RegExp(r'\{(\d)\}'), (m) {
    final i = int.parse(m[1]!);
    return i < values.length ? '${values[i] ?? ''}' : '';
  });
}

/// "Today", "Tomorrow" or "Wed 26 Nov", in the chosen language.
String trDay(DateTime day, {DateTime? now}) => trDayText(friendlyDay(day, now: now));

/// A day already written out, like "Mon 18 Jan 2027", in the chosen language.
String trDayText(String text) {
  if (!_tamil) return text;
  if (_lines.containsKey(text)) return _lines[text]!;
  final parts = text.split(' ');
  return [_weekdays[parts[0]] ?? parts[0], parts[1], _months[parts[2]] ?? parts[2], ...parts.skip(3)].join(' ');
}

/// "6 AM today", "6 AM on Wed 26 Nov"; Tamil puts the day first.
String trMoment(DateTime at, {DateTime? now}) {
  if (_tamil) return '${trDay(at, now: now)} ${clock(at)}';
  final day = friendlyDay(at, now: now);
  return day.contains(' ') ? '${clock(at)} on $day' : '${clock(at)} ${day.toLowerCase()}';
}

/// "Mon" for a day chip, and "Nov" for the line under it.
String trWeekday(String english) => _tamil ? _shortWeekdays[english] ?? english : english;
String trMonth(String english) => _tamil ? _months[english] ?? english : english;

/// Rebuilds the whole app when the language changes, pages kept alive included.
class PlayerLanguageScope extends StatefulWidget {
  const PlayerLanguageScope({super.key, required this.child});
  final Widget child;

  @override
  State<PlayerLanguageScope> createState() => _PlayerLanguageScopeState();
}

class _PlayerLanguageScopeState extends State<PlayerLanguageScope> {
  @override
  void initState() {
    super.initState();
    playerLanguage.addListener(_rebuildAll);
  }

  @override
  void dispose() {
    playerLanguage.removeListener(_rebuildAll);
    super.dispose();
  }

  void _rebuildAll() {
    void visit(Element element) {
      element.markNeedsBuild();
      element.visitChildren(visit);
    }

    if (mounted) (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
