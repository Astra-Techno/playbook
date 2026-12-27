import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../widgets/tab_status.dart';
import 'event_fields.dart';
import 'owner_copy.dart';

class EventDetailScreen extends StatefulWidget {
  final int tournamentId;

  const EventDetailScreen({super.key, required this.tournamentId});

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _event;
  List<Map<String, dynamic>> _categories = const [];
  List<Map<String, dynamic>> _announcements = const [];
  bool _acting = false;

  final _name = TextEditingController();
  final _fee = TextEditingController();
  final _capacity = TextEditingController();
  final _door = TextEditingController();
  final _announceTitle = TextEditingController();
  final _announceBody = TextEditingController();
  String _format = 'singles';
  bool _waitlist = false;
  bool _approval = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _fee.dispose();
    _capacity.dispose();
    _door.dispose();
    _announceTitle.dispose();
    _announceBody.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    String? error;
    Map<String, dynamic>? event = _event;
    var categories = _categories;
    var announcements = _announcements;
    try {
      final list = await Api().get('/tournaments');
      event = null;
      for (final row in eventRows(list.data)) {
        if (int.tryParse('${row['id']}') == widget.tournamentId) {
          event = row;
          break;
        }
      }
      if (event == null) {
        error = 'Event not found';
      } else {
        final cats = await Api().get('/tournaments/${widget.tournamentId}/categories');
        categories = categoryRows(cats.data);
        for (final category in categories) {
          final categoryId = int.tryParse('${category['id']}') ?? 0;
          if (categoryId <= 0) {
            category['entries'] = <Map<String, dynamic>>[];
            continue;
          }
          final entries = await Api().get('/tournaments/${widget.tournamentId}/categories/$categoryId/registrations');
          category['entries'] = registrationRows(entries.data);
          final matches = await Api().get('/tournaments/${widget.tournamentId}/categories/$categoryId/matches');
          category['matches'] = matchRows(matches.data);
          category['champion_registration_id'] = bracketChampion(matches.data);
        }
        final notes = await Api().get('/tournaments/${widget.tournamentId}/announcements');
        announcements = announcementRows(notes.data);
      }
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: 'Could not load this event.');
    }
    if (!mounted) return;
    setState(() {
      _error = error;
      if (error == null) {
        _event = event;
        _categories = categories;
        _announcements = announcements;
      }
      _loading = false;
    });
  }

  /// "Sun 27 Dec · 6:00 AM – 9:00 AM", or both days when it runs overnight.
  String? _eventWhen(Map<String, dynamic> event) {
    final start = DateTime.tryParse('${event['start_time'] ?? ''}'.replaceFirst(' ', 'T'));
    final end = DateTime.tryParse('${event['end_time'] ?? ''}'.replaceFirst(' ', 'T'));
    if (start == null) return null;
    if (end == null) return '${friendlyDay(start)} · ${clock(start)}';
    final sameDay = start.year == end.year && start.month == end.month && start.day == end.day;
    return sameDay
        ? '${friendlyDay(start)} · ${clockRange(start, end)}'
        : '${friendlyDay(start)}, ${clock(start)} – ${friendlyDay(end)}, ${clock(end)}';
  }

  /// Title, details, prize, sponsor and visibility any time; the time only while it is a draft.
  Future<void> _edit(Map<String, dynamic> event) async {
    final title = TextEditingController(text: '${event['title'] ?? ''}');
    final description = TextEditingController(text: '${event['description'] ?? ''}');
    final prize = TextEditingController(text: '${event['prize'] ?? ''}');
    final sponsor = TextEditingController(text: '${event['sponsor_name'] ?? ''}');
    var public = '${event['visibility']}' == 'public';
    final draft = '${event['status']}' == 'draft';
    var start = DateTime.tryParse('${event['start_time'] ?? ''}'.replaceFirst(' ', 'T'));
    var end = DateTime.tryParse('${event['end_time'] ?? ''}'.replaceFirst(' ', 'T'));
    String sql(DateTime d) => DateFormat('yyyy-MM-dd HH:mm:00').format(d);

    Future<DateTime?> pick(BuildContext ctx, DateTime? current) async {
      final now = DateTime.now();
      final seed = current ?? now;
      final date = await showDatePicker(
        context: ctx,
        firstDate: now,
        lastDate: now.add(const Duration(days: 365)),
        initialDate: seed.isBefore(now) ? now : seed,
      );
      if (date == null || !ctx.mounted) return null;
      final time = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(seed));
      if (time == null) return null;
      return DateTime(date.year, date.month, date.day, time.hour, time.minute);
    }

    final body = await showAppSheet<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FormSheet(
          title: ot('Edit event'),
          submitLabel: 'Save',
          onSubmit: () {
            if (title.text.trim().isEmpty) {
              ctx.toastError(ot('Give the event a title.'));
              return;
            }
            Navigator.pop(ctx, {
              'title': title.text.trim(),
              'description': description.text.trim(),
              'prize': prize.text.trim(),
              'sponsor_name': sponsor.text.trim(),
              'visibility': public ? 'public' : 'private',
              if (draft && start != null) 'start_time': sql(start!),
              if (draft && end != null) 'end_time': sql(end!),
            });
          },
          children: [
            AppTextField(controller: title, label: ot('Title')),
            AppTextField(controller: description, label: ot('Details'), maxLines: 3),
            AppTextField(controller: prize, label: ot('Prize (optional)')),
            AppTextField(controller: sponsor, label: ot('Sponsor (optional)')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(ot('Show to players')),
              subtitle: Text(ot('Listed in Events in the player app')),
              value: public,
              onChanged: (value) => setSheet(() => public = value),
            ),
            if (draft) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(ot('Starts')),
                subtitle: Text(start == null ? 'Pick a time' : '${friendlyDay(start!)} · ${clock(start!)}'),
                onTap: () async {
                  final picked = await pick(ctx, start);
                  if (picked != null) setSheet(() => start = picked);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(ot('Ends')),
                subtitle: Text(end == null ? 'Pick a time' : '${friendlyDay(end!)} · ${clock(end!)}'),
                onTap: () async {
                  final picked = await pick(ctx, end ?? start);
                  if (picked != null) setSheet(() => end = picked);
                },
              ),
            ] else
              Text(ot('To change the time, unpublish the event first.'),
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
    for (final c in [title, description, prize, sponsor]) {
      c.dispose();
    }
    if (body == null || !mounted) return;
    setState(() => _acting = true);
    try {
      await Api().put('/tournaments/${widget.tournamentId}', data: body);
      if (mounted) context.toastSuccess(ot('Event saved'));
      await _load();
    } catch (caught) {
      if (mounted) context.toastError(Api.failureMessage(caught, fallback: 'Could not save the event.'));
    }
    if (mounted) setState(() => _acting = false);
  }

  Future<void> _export() async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final res = await Api().get('/tournaments/${widget.tournamentId}/export');
      final body = res.data is String ? res.data as String : '';
      if (!participantCsv(body)) {
        throw const FormatException('The export was not a participant file.');
      }
      await Clipboard.setData(ClipboardData(text: body));
      if (!mounted) return;
      context.toastSuccess(ot('Participants copied.'));
    } catch (caught) {
      if (!mounted) return;
      final message = caught is FormatException
          ? caught.message
          : Api.failureMessage(caught, fallback: 'Could not export participants.');
      context.toastInfo(message);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _checkInCode() async {
    final body = checkInCodeBody(_door.text);
    if (body == null) {
      // Codes skip 0, 1, I and O, so an 8-character code with them can't be a real one.
      final typed = _door.text.replaceAll(RegExp(r'[\s-]'), '');
      if (typed.length == 8) {
        context.toastError(ot('That is not a valid entry code. Codes never use 0, 1, I or O; check it with the player.'));
      } else {
        context.toastInfo('Enter the 8-character entry code.');
      }
      return;
    }
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final res = await Api().post('/tournaments/${widget.tournamentId}/check-in', data: body);
      if (!mounted) return;
      final message = res.data is Map ? (res.data['message'] ?? 'Checked in.').toString() : 'Checked in.';
      _door.clear();
      context.toastInfo(message);
      await _load();
    } catch (caught) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(caught, fallback: 'This entry could not be checked in.'));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _review(int categoryId, int registrationId, String action) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final res = await Api().post('/tournaments/${widget.tournamentId}/categories/$categoryId/registrations/$registrationId/$action');
      if (!mounted) return;
      final message = res.data is Map ? (res.data['message'] ?? 'Saved.').toString() : 'Saved.';
      context.toastInfo(message);
      await _load();
    } catch (caught) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(caught, fallback: 'This entry could not be reviewed.'));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _checkIn(int categoryId, int registrationId) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final res = await Api().post('/tournaments/${widget.tournamentId}/categories/$categoryId/registrations/$registrationId/check-in');
      if (!mounted) return;
      final message = res.data is Map ? (res.data['message'] ?? 'Checked in.').toString() : 'Checked in.';
      context.toastInfo(message);
      await _load();
    } catch (caught) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(caught, fallback: 'This entry could not be checked in.'));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _status() async {
    final action = eventAction(_event?['status']);
    if (action == null || _acting) return;
    setState(() => _acting = true);
    try {
      final res = await Api().post('/tournaments/${widget.tournamentId}/$action');
      if (!mounted) return;
      final message = res.data is Map ? (res.data['message'] ?? 'Saved.').toString() : 'Saved.';
      context.toastInfo(message);
      await _load();
    } catch (caught) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(caught, fallback: 'The event could not be updated.'));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _announce() async {
    final body = announcementBody(title: _announceTitle.text, body: _announceBody.text);
    if (body == null) {
      context.toastInfo('Add a title and a message. Keep the message within 500 characters.');
      return;
    }
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final res = await Api().post('/tournaments/${widget.tournamentId}/announcements', data: body);
      if (!mounted) return;
      final message = res.data is Map ? (res.data['message'] ?? 'Announcement sent.').toString() : 'Announcement sent.';
      _announceTitle.clear();
      _announceBody.clear();
      context.toastInfo(message);
      await _load();
    } catch (caught) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(caught, fallback: 'The announcement could not be sent.'));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _addMatch(Map<String, dynamic> category) async {
    final confirmed = [
      for (final entry in (category['entries'] as List? ?? const []))
        if (entry is Map && entry['state'] == 'confirmed') Map<String, dynamic>.from(entry),
    ];
    if (confirmed.length < 2) {
      context.toastInfo('A match needs two confirmed entries');
      return;
    }
    var home = int.tryParse('${confirmed.first['id']}') ?? 0;
    var away = int.tryParse('${confirmed[1]['id']}') ?? 0;
    final picked = await showAppSheet<Map<String, int>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => FormSheet(
          title: ot('Add match'),
          submitLabel: 'Add',
          onSubmit: () => Navigator.pop(ctx, {'home': home, 'away': away}),
          children: [
              DropdownButtonFormField<int>(
                borderRadius: BorderRadius.circular(AppRadius.md),
                initialValue: home,
                items: [
                  for (final entry in confirmed)
                    DropdownMenuItem(value: int.tryParse('${entry['id']}') ?? 0, child: Text(registrationLine(entry))),
                ],
                onChanged: (value) => setDialog(() => home = value ?? home),
              ),
              DropdownButtonFormField<int>(
                borderRadius: BorderRadius.circular(AppRadius.md),
                initialValue: away,
                items: [
                  for (final entry in confirmed)
                    DropdownMenuItem(value: int.tryParse('${entry['id']}') ?? 0, child: Text(registrationLine(entry))),
                ],
                onChanged: (value) => setDialog(() => away = value ?? away),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final body = matchBody(homeId: picked['home'] ?? 0, awayId: picked['away'] ?? 0);
    if (body == null) {
      context.toastInfo('A match needs two different entries');
      return;
    }
    final categoryId = int.tryParse('${category['id']}') ?? 0;
    setState(() => _acting = true);
    try {
      await Api().post('/tournaments/${widget.tournamentId}/categories/$categoryId/matches', data: body);
      await _load();
    } catch (caught) {
      if (mounted) {
        context.toastError(Api.failureMessage(caught, fallback: 'The match could not be added.'));
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _buildBracket(Map<String, dynamic> category) async {
    final categoryId = int.tryParse('${category['id']}') ?? 0;
    setState(() => _acting = true);
    try {
      await Api().post('/tournaments/${widget.tournamentId}/categories/$categoryId/bracket');
      await _load();
    } catch (caught) {
      if (mounted) {
        context.toastError(Api.failureMessage(caught, fallback: 'The bracket could not be saved.'));
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _recordResult(Map<String, dynamic> category, Map<String, dynamic> match) async {
    final homeScore = TextEditingController();
    final awayScore = TextEditingController();
    final picked = await showAppSheet<Map<String, String>>(
      context: context,
      builder: (ctx) => FormSheet(
          title: ot('Score'),
          submitLabel: 'Save',
          onSubmit: () => Navigator.pop(ctx, {'home': homeScore.text, 'away': awayScore.text}),
          children: [
            TextField(controller: homeScore, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ot('Home score'))),
            TextField(controller: awayScore, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ot('Away score'))),
          ],
        ),
    );
    if (picked == null || !mounted) return;
    final body = resultBody(
      homeId: int.tryParse('${match['home_registration_id']}') ?? 0,
      awayId: int.tryParse('${match['away_registration_id']}') ?? 0,
      homeScore: picked['home'] ?? '',
      awayScore: picked['away'] ?? '',
    );
    if (body == null) {
      context.toastInfo('A winner needs a higher score');
      return;
    }
    final categoryId = int.tryParse('${category['id']}') ?? 0;
    final matchId = int.tryParse('${match['id']}') ?? 0;
    setState(() => _acting = true);
    try {
      await Api().post('/tournaments/${widget.tournamentId}/categories/$categoryId/matches/$matchId/result', data: body);
      await _load();
    } catch (caught) {
      if (mounted) {
        context.toastError(Api.failureMessage(caught, fallback: 'The score could not be saved.'));
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _addCategory() async {
    final body = categoryBody(
      name: _name.text,
      format: _format,
      fee: _fee.text,
      capacity: _capacity.text,
      waitlist: _waitlist,
      approval: _approval,
    );
    if (body == null) {
      context.toastInfo('Add a category name. Fee and capacity must be zero or more.');
      return;
    }
    setState(() => _acting = true);
    try {
      await Api().post('/tournaments/${widget.tournamentId}/categories', data: body);
      _name.clear();
      _fee.clear();
      _capacity.clear();
      await _load();
    } catch (caught) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(caught, fallback: 'The category could not be saved.'));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Widget _entryRow(Map<String, dynamic> category, Map<String, dynamic> entry) {
    final categoryId = int.tryParse('${category['id']}') ?? 0;
    final entryId = int.tryParse('${entry['id']}') ?? 0;
    return Row(
      children: [
        Expanded(child: Text(registrationLine(entry))),
        if (registrationCanCheckIn(entry) && categoryId > 0 && entryId > 0)
          TextButton(
            onPressed: _acting ? null : () => _checkIn(categoryId, entryId),
            child: Text(ot('Check in')),
          ),
        if (entry['state']?.toString() == 'pending_approval' && categoryId > 0 && entryId > 0) ...[
          TextButton(
            onPressed: _acting ? null : () => _review(categoryId, entryId, 'approve'),
            child: Text(ot('Approve')),
          ),
          TextButton(
            onPressed: _acting ? null : () => _review(categoryId, entryId, 'reject'),
            child: Text(ot('Reject')),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = _event;
    final action = eventAction(event?['status']);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text((event?['title'] ?? 'Event').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (event != null)
            IconButton(onPressed: _acting ? null : () => _edit(event), tooltip: ot('Edit event'), icon: const Icon(Icons.edit_outlined)),
        ],
      ),
      body: _loading
          ? const AppLoader()
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (_error != null) TabErrorBanner(message: _error!, onRetry: _load),
                if (event != null) ...[
                  Text('${eventKindLabel(event['kind'])} · ${eventStatusLabel(event['status'])}', style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
                  if (eventApprovalLabel(event) != null)
                    Text(eventApprovalLabel(event)!, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.warningDark)),
                  const SizedBox(height: 8),
                  Text(sportLabel(event['sport']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (_eventWhen(event) != null) Text(_eventWhen(event)!),
                  if ('${event['court_name'] ?? ''}'.isNotEmpty) Text('${event['court_name']}'),
                  if ('${event['place'] ?? ''}'.isNotEmpty) Text('${event['place']}'),
                  if ('${event['prize'] ?? ''}'.isNotEmpty) Text('Prize: ${event['prize']}'),
                  if ('${event['sponsor_name'] ?? ''}'.isNotEmpty) Text('Sponsored by ${event['sponsor_name']}'),
                  if ('${event['description'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('${event['description']}', style: TextStyle(color: AppColors.textSecondary, height: 1.4)),
                  ],
                  const SizedBox(height: 16),
                  OutlinedButton(onPressed: _acting ? null : _export, child: Text(ot('Copy participants'))),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _door,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(labelText: ot('Entry code')),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: _acting ? null : _checkInCode, child: Text(ot('Check in code'))),
                  ),
                  if (action == 'publish')
                    FilledButton(
                      onPressed: _acting ? null : _status,
                      style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                      child: Text(ot('Publish')),
                    ),
                  if (action == 'unpublish')
                    OutlinedButton(onPressed: _acting ? null : _status, child: Text(ot('Unpublish'))),
                  const SizedBox(height: 24),
                  Text(ot('Categories'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  if (_categories.isEmpty)
                    Text(ot('No categories yet'), style: TextStyle(color: AppColors.textSecondary))
                  else
                    for (final category in _categories)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text((category['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text('${category['format'] ?? 'singles'} · fee ${category['fee'] ?? 0} · seats ${category['capacity'] ?? 0}'),
                            const SizedBox(height: 4),
                            if (category['entries'] is! List || (category['entries'] as List).isEmpty)
                              Text(ot('No entries yet'), style: TextStyle(color: AppColors.textSecondary))
                            else
                              for (final entry in category['entries'] as List)
                                if (entry is Map) _entryRow(category, Map<String, dynamic>.from(entry)),
                            const SizedBox(height: 4),
                            if (bracketChampion({'champion_registration_id': category['champion_registration_id']}) != null)
                              Text(championLine(bracketChampion({'champion_registration_id': category['champion_registration_id']})!)),
                            if (category['matches'] is List && (category['matches'] as List).isNotEmpty)
                              for (final match in category['matches'] as List)
                                if (match is Map)
                                  Padding(
                                    padding: EdgeInsets.only(bottom: 4),
                                    child: Row(
                                      children: [
                                        Expanded(child: Text(matchLine(Map<String, dynamic>.from(match)))),
                                        if (match['status'] == 'scheduled')
                                          TextButton(
                                            onPressed: _acting ? null : () => _recordResult(category, Map<String, dynamic>.from(match)),
                                            child: Text(ot('Score')),
                                          ),
                                      ],
                                    ),
                                  ),
                            if (category['matches'] is! List || (category['matches'] as List).isEmpty)
                              TextButton(
                                onPressed: _acting ? null : () => _buildBracket(category),
                                child: Text(ot('Build bracket')),
                              ),
                            TextButton(
                              onPressed: _acting ? null : () => _addMatch(category),
                              child: Text(ot('Add match')),
                            ),
                          ],
                        ),
                      ),
                  if (event['status'] == 'draft') ...[
                    SizedBox(height: 12),
                    FormGap(
                      children: [
                        TextField(controller: _name, decoration: InputDecoration(labelText: ot('Category name'))),
                        DropdownButtonFormField<String>(
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          initialValue: _format,
                          decoration: InputDecoration(labelText: ot('Format')),
                          items: [
                            DropdownMenuItem(value: 'singles', child: Text(ot('Singles'))),
                            DropdownMenuItem(value: 'doubles', child: Text(ot('Doubles'))),
                            DropdownMenuItem(value: 'team', child: Text(ot('Team'))),
                          ],
                          onChanged: (value) => setState(() => _format = value ?? 'singles'),
                        ),
                        TextField(controller: _fee, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ot('Fee, optional'))),
                        TextField(controller: _capacity, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ot('Capacity, optional'))),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(ot('Waitlist when full')),
                          value: _waitlist,
                          activeThumbColor: AppColors.primary,
                          onChanged: (value) => setState(() => _waitlist = value),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(ot('Organizer approves entries')),
                          value: _approval,
                          activeThumbColor: AppColors.primary,
                          onChanged: (value) => setState(() => _approval = value),
                        ),
                        FilledButton(
                          onPressed: _acting ? null : _addCategory,
                          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                          child: Text(ot('Add category')),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(ot('Announcements'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  if (_announcements.isEmpty)
                    Text(ot('No announcements yet'), style: TextStyle(color: AppColors.textSecondary))
                  else
                    for (final note in _announcements)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text((note['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text((note['body'] ?? '').toString()),
                          ],
                        ),
                      ),
                  FormGap(
                    children: [
                      TextField(controller: _announceTitle, decoration: InputDecoration(labelText: ot('Announcement title'))),
                      TextField(
                        controller: _announceBody,
                        minLines: 2,
                        maxLines: 4,
                        decoration: InputDecoration(labelText: ot('Message')),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(onPressed: _acting ? null : _announce, child: Text(ot('Send announcement'))),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}
