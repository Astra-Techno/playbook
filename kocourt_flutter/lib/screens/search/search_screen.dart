// One search for every section (design: the step 5 Search, Results and Filters boards).
// Empty: recent searches (kept on this phone), trending near you, browse by section.
// Typing: kinds and places as you type. Submitted: results with quick chips, a sort and a filters sheet.
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/lang.dart';
import '../home/for_you.dart';
import '../home/home_sections.dart';
import '../home/widgets/ghost_card.dart' show GhostRow;
import '../home/section_art.dart';
import '../home/sections_logic.dart';
import 'search_logic.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.sections = const [], this.initialQuery, this.initialSection, this.asTab = false});
  /// Opened as the Search tab of the bottom bar: no back button, and the keyboard
  /// waits for a tap so recent and popular searches show first.
  final bool asTab;
  /// The sections near the customer, from Home; fetched here when Home had none.
  final List<Map<String, dynamic>> sections;
  final String? initialQuery, initialSection;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _typing;

  List<String> _recent = [];
  List<Map<String, dynamic>> _trending = [];
  late List<Map<String, dynamic>> _sections = widget.sections;

  // As the customer types.
  String _suggestFor = '';
  List<Map<String, dynamic>> _kinds = [], _places = [];

  // Once they search.
  String? _query;
  String? _section;
  SearchFilters _filters = const SearchFilters();
  List<Map<String, dynamic>>? _results;
  int _total = 0;
  // Places on Google Maps that match but are not on Reservd yet, shown below the results.
  List<Map<String, dynamic>> _google = const [];
  bool _failed = false;
  int _asked = 0;

  double? get _lat => context.read<VenueProvider>().userLat;
  double? get _lng => context.read<VenueProvider>().userLng;
  Map<String, dynamic> get _where => {if (_lat != null && _lng != null) ...{'lat': _lat, 'lng': _lng}};

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
    _loadStart();
    final q = widget.initialQuery?.trim() ?? '';
    if (q.isNotEmpty || _section != null) {
      _text.text = q;
      _search(q, remember: false);
    } else if (!widget.asTab) {
      _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadStart() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _recent = prefs.getStringList(recentSearchesKey) ?? []);
    final where = _where;
    try {
      final res = await Api().get('/search/trending', params: where, quiet: true);
      final rows = res.data is Map ? res.data['trending'] : null;
      if (mounted && rows is List) setState(() => _trending = [for (final r in rows) if (r is Map) Map<String, dynamic>.from(r)]);
    } catch (_) {
      // Trending is a nicety: the screen works without it.
    }
    if (_sections.isEmpty) {
      try {
        final res = await Api().get('/explore/sections', params: where, quiet: true);
        if (mounted) setState(() => _sections = sectionRows(res.data));
      } catch (_) {
        if (mounted) setState(() => _sections = fallbackSections);
      }
    }
  }

  Future<void> _remember(String q) async {
    final next = addRecentSearch(_recent, q);
    setState(() => _recent = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(recentSearchesKey, next);
  }

  Future<void> _forgetRecent() async {
    setState(() => _recent = []);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(recentSearchesKey);
  }

  void _typed(String v) {
    // Typing again goes back to suggestions; the results stay until a new search.
    setState(() => _query = null);
    _typing?.cancel();
    final q = v.trim();
    if (q.length < 2) {
      setState(() {
        _suggestFor = '';
        _kinds = [];
        _places = [];
      });
      return;
    }
    _typing = Timer(const Duration(milliseconds: 250), () => _suggest(q));
  }

  Future<void> _suggest(String q) async {
    try {
      final res = await Api().get('/search/suggest', params: {'q': q, ..._where}, quiet: true);
      if (!mounted || _text.text.trim() != q) return;
      List<Map<String, dynamic>> rows(Object? v) => v is List ? [for (final r in v) if (r is Map) Map<String, dynamic>.from(r)] : [];
      final data = res.data is Map ? res.data as Map : const {};
      setState(() {
        _suggestFor = q;
        _kinds = rows(data['kinds']);
        _places = rows(data['places']);
      });
    } catch (_) {
      // No suggestions: the customer can still press search.
    }
  }

  /// Shows the results for [q] (and the section a kind belongs to).
  Future<void> _search(String q, {String? section, bool remember = true}) async {
    _typing?.cancel();
    _focus.unfocus();
    final text = q.trim();
    if (text.isEmpty && (section ?? _section) == null) return;
    if (remember && text.isNotEmpty) _remember(text);
    _text.text = text;
    setState(() {
      _query = text;
      if (section != null) _section = section;
      _results = null;
      _failed = false;
    });
    await _load();
  }

  Future<void> _load() async {
    final ask = ++_asked;
    setState(() {
      _results = null;
      _failed = false;
    });
    try {
      final res = await Api().get('/search', params: {
        if ((_query ?? '').isNotEmpty) 'q': _query,
        'section': ?_section,
        ..._filters.params(),
        ..._where,
      });
      if (!mounted || ask != _asked) return;
      final data = res.data is Map ? res.data as Map : const {};
      final rows = data['results'];
      setState(() {
        _results = rows is List ? [for (final r in rows) if (r is Map) Map<String, dynamic>.from(r)] : [];
        final google = data['google'];
        _google = google is List ? [for (final r in google) if (r is Map) Map<String, dynamic>.from(r)] : const [];
        _total = data['total'] is num ? (data['total'] as num).toInt() : _results!.length;
      });
    } catch (_) {
      if (mounted && ask == _asked) setState(() => _failed = true);
    }
  }

  void _setFilters(SearchFilters f) {
    if (f == _filters) return;
    setState(() => _filters = f);
    _load();
  }

  void _open(Map item) {
    final id = item['id'];
    if (item['page'] == 'court') {
      final hour = resultHour(item);
      context.push(hour == null ? '/courts/$id' : '/courts/$id?hour=$hour');
    } else {
      context.push('/places/$id');
    }
  }

  void _clear() {
    _text.clear();
    setState(() {
      _query = null;
      _section = null;
      _results = null;
      _suggestFor = '';
      _kinds = [];
      _places = [];
      _filters = const SearchFilters();
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final typed = _text.text.trim();
    final Widget body;
    if (_query != null) {
      body = _resultsView();
    } else if (typed.length >= 2) {
      body = _suggestionsView(typed);
    } else {
      body = _startView();
    }
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.asTab)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
                child: Text(tr('Search'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
              ),
            _searchBar(),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.asTab ? 20 : 8, 8, widget.asTab ? 20 : 12, 8),
      child: Row(
        children: [
          if (!widget.asTab) IconButton(
            tooltip: tr('Back'),
            icon: const Icon(Icons.arrow_back_rounded),
            color: AppColors.primary,
            onPressed: () => context.pop(),
          ),
          Expanded(
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.primary, width: 1.5),
              ),
              child: Row(
                children: [
                  const Icon(AppIcons.search, size: 20, color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('search_text'),
                      controller: _text,
                      focusNode: _focus,
                      textInputAction: TextInputAction.search,
                      onChanged: _typed,
                      onSubmitted: (v) => _search(v),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        hintText: tr('Badminton, salon, wedding hall…'),
                        hintStyle: const TextStyle(fontSize: 15, color: AppColors.textMuted, fontWeight: FontWeight.w400),
                      ),
                    ),
                  ),
                  if (_text.text.isNotEmpty || _section != null)
                    IconButton(
                      tooltip: tr('Clear'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 20),
                      color: AppColors.textSecondary,
                      onPressed: _clear,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Before typing ──

  Widget _startView() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (_recent.isNotEmpty) ...[
          Row(
            children: [
              Expanded(child: _heading(tr('Recent'))),
              TextButton(onPressed: _forgetRecent, child: Text(tr('Clear'))),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in _recent)
                _Pill(
                  label: r,
                  icon: Icons.history_rounded,
                  onTap: () => _search(r),
                ),
            ],
          ),
          const SizedBox(height: 24),
        ],
        if (_trending.isNotEmpty) ...[
          _heading(tr('Trending near you')),
          const SizedBox(height: 8),
          _card([
            for (var i = 0; i < _trending.length; i++)
              _Row(
                leading: SizedBox(
                  width: 28,
                  child: Text('${i + 1}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.primary)),
                ),
                title: trLabel(_trending[i]),
                // "Sports" under "Sports" says nothing twice.
                subtitle: sectionTab('${_trending[i]['section']}') == trLabel(_trending[i]) ? null : sectionTab('${_trending[i]['section']}'),
                trailing: const Icon(Icons.trending_up_rounded, size: 18, color: AppColors.secondary),
                onTap: () => _search(trLabel(_trending[i]), section: '${_trending[i]['section']}'),
              ),
          ]),
          const SizedBox(height: 24),
        ],
        _heading(tr('Popular searches')),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, box) {
          final w = (box.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final q in popularSearches)
                SizedBox(
                  width: w,
                  child: _PickCard(label: q.label, section: q.section, onTap: () => _search(q.label, section: q.section)),
                ),
            ],
          );
        }),
        const SizedBox(height: 24),
        _heading(tr('All sections')),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 8,
          childAspectRatio: inTamil ? 0.68 : 0.74,
          children: [
            for (final s in _sections)
              Semantics(
                button: true,
                label: sectionTab('${s['key']}'),
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _search('', section: '${s['key']}', remember: false),
                  child: Column(
                    children: [
                      AspectRatio(aspectRatio: 1, child: _SectionArtTile(section: '${s['key']}', padding: 10)),
                      const SizedBox(height: 6),
                      Text(sectionTab('${s['key']}'),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: inTamil ? 10.5 : 12, height: 1.2, fontWeight: FontWeight.w600, color: AppColors.primary)),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (widget.asTab) const SizedBox(height: 100),
      ],
    );
  }

  // ── While typing ──

  Widget _suggestionsView(String typed) {
    final fresh = _suggestFor == typed;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        _card([
          _Row(
            leading: const Icon(AppIcons.search, size: 20, color: AppColors.primary),
            title: trf('Search for “{0}”', [typed]),
            onTap: () => _search(typed),
          ),
          for (final k in _kinds)
            _Row(
              leading: Icon(sectionIcon('${k['section']}'), size: 20, color: sectionTint('${k['section']}').fg),
              titleParts: matchParts(trLabel(k), typed),
              subtitle: [
                sectionTab('${k['section']}'),
                if (k['count'] is num) trf('{0} near you', [k['count']]),
              ].join(' · '),
              onTap: () => _search(trLabel(k), section: '${k['section']}'),
            ),
          for (final p in _places)
            _Row(
              leading: const Icon(Icons.place_outlined, size: 20, color: AppColors.textSecondary),
              titleParts: matchParts('${p['name'] ?? ''}', typed),
              subtitle: [
                if ('${p['location'] ?? ''}'.isNotEmpty) '${p['location']}',
                if (p['distance_km'] != null) '${p['distance_km']} km',
                if (trLabel(p, 'kind').isNotEmpty) trLabel(p, 'kind'),
              ].join(' · '),
              onTap: () {
                _remember('${p['name']}');
                _open(p);
              },
            ),
        ]),
        if (fresh && _kinds.isEmpty && _places.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(tr('No match yet. Press search to look everywhere.'),
                style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
          ),
      ],
    );
  }

  // ── Results ──

  Widget _resultsView() {
    final results = _results;
    final head = [
      if (_query!.isNotEmpty) _query!,
      if (_section != null) sectionTab(_section!),
    ].join(' · ');
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            children: [
              _Chip(
                key: const ValueKey('search_filters'),
                label: _filters.count == 0 ? tr('Filters') : trf('Filters · {0}', [_filters.count]),
                icon: Icons.tune_rounded,
                on: _filters.count > 0,
                onTap: _openFilters,
              ),
              for (final c in const ['open', 'offers', 'under', 'rating']) ...[
                const SizedBox(width: 8),
                _Chip(label: quickLabel(c), on: quickOn(_filters, c), onTap: () => _setFilters(quickToggle(_filters, c))),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 8, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  results == null
                      ? head
                      : _total == 1
                          ? tr('1 place')
                          : trf('{0} places', [_total]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: tr('Sort'),
                initialValue: _filters.sort,
                onSelected: (s) => _setFilters(_filters.copyWith(sort: s)),
                itemBuilder: (_) => [for (final s in SearchFilters.sorts) PopupMenuItem(value: s, child: Text(sortLabel(s)))],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(sortLabel(_filters.sort),
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.primary)),
                      const Icon(Icons.expand_more_rounded, size: 18, color: AppColors.primary),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _failed
              ? _Message(
                  text: tr("Couldn't load. Check your connection."),
                  action: tr('Try again'),
                  onAction: _load,
                )
              : results == null
                  ? const Center(child: CircularProgressIndicator())
                  : results.isEmpty && _google.isEmpty
                      ? _Message(
                          text: _filters.count > 0 ? tr('Nothing matches these filters.') : tr('Nothing found near you. Try another word.'),
                          action: _filters.count > 0 ? tr('Clear filters') : null,
                          onAction: () => _setFilters(SearchFilters(sort: _filters.sort)),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(
                            padding: EdgeInsets.fromLTRB(20, 4, 20, widget.asTab ? 110 : 32),
                            children: [
                              for (final r in results) ...[SearchResultCard(item: r, onTap: () => _open(r)), const SizedBox(height: 10)],
                              if (_total > results.length)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: Text(trf('Showing {0} of {1}. Add a filter to see fewer.', [results.length, _total]),
                                      textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                                ),
                              // Not bookable here yet: call them, get directions, or ask them to join.
                              if (_google.isNotEmpty && _filters.count == 0) ...[
                                Padding(
                                  padding: EdgeInsets.only(top: results.isEmpty ? 4 : 14, bottom: 2),
                                  child: Text(tr('On Google Maps'), style: AppFonts.display(fontSize: 18)),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(tr('Not on Reservd yet. Call them, or ask them to join so you can book here.'),
                                      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                                ),
                                for (final p in _google) ...[GhostRow(place: p), const SizedBox(height: 10)],
                              ],
                            ],
                          ),
                        ),
        ),
      ],
    );
  }

  Future<void> _openFilters() async {
    final picked = await showModalBottomSheet<SearchFilters>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SearchFiltersSheet(
        initial: _filters,
        sports: _section == null || _section == 'sports',
        count: (f) async {
          final res = await Api().get('/search', params: {
            if ((_query ?? '').isNotEmpty) 'q': _query,
            'section': ?_section,
            ...f.params(),
            ..._where,
          }, quiet: true);
          return res.data is Map && res.data['total'] is num ? (res.data['total'] as num).toInt() : null;
        },
      ),
    );
    if (picked != null) _setFilters(picked);
  }

  Widget _heading(String text) => Text(text.toUpperCase(),
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.textMuted));

  Widget _card(List<Widget> rows) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.playerBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppColors.playerBorder),
              rows[i],
            ],
          ],
        ),
      );
}

/// One place in the results: photo, name, distance and rating, price, when it is free, and its offer.
class SearchResultCard extends StatelessWidget {
  const SearchResultCard({super.key, required this.item, required this.onTap});
  final Map<String, dynamic> item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final offer = item['offer'] is Map ? trLabel(item['offer'] as Map, 'badge') : '';
    final free = freeWhenLine(item);
    final price = resultPrice(item);
    final kind = nearKind(item);
    final line = resultLine(item);
    return Semantics(
      button: true,
      label: [item['name'], kind, line, price, free.isEmpty ? tr('Full today') : free, offer].where((s) => '$s'.isNotEmpty).join(', '),
      excludeSemantics: true,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(width: 84, height: 84, child: _ResultPhoto(item: item)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (kind.isNotEmpty)
                        Text(kind.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: AppColors.textMuted)),
                      Text('${item['name'] ?? ''}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15.5, height: 1.25, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      if (line.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, fontFeatures: [FontFeature.tabularFigures()])),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (price.isNotEmpty)
                            Text(price, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                          _Tag(
                            text: free.isEmpty ? tr('Full today') : free,
                            fg: free.isEmpty ? AppColors.textSecondary : const Color(0xFF15803D),
                            bg: free.isEmpty ? AppColors.surfaceDim : const Color(0xFFE7F8F0),
                          ),
                          if (offer.isNotEmpty) _Tag(text: offer, fg: AppColors.primary, bg: AppColors.amber),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ResultPhoto extends StatelessWidget {
  const _ResultPhoto({required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final url = item['page'] == 'court' ? getVenueImage(item) : photoLink(item['image_url']);
    final key = '${item['section'] ?? 'sports'}';
    final fallback = Container(
      color: sectionTileColor,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(10),
      child: sectionArtKeys.contains(key) ? SvgPicture.asset('assets/sections/$key.svg', fit: BoxFit.contain) : null,
    );
    if (url.isEmpty) return fallback;
    return CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, placeholder: (_, _) => fallback, errorWidget: (_, _, _) => fallback);
  }
}

/// The filters sheet: how far, price, extras and sort, with "Show 18 places" counting as you pick.
class SearchFiltersSheet extends StatefulWidget {
  const SearchFiltersSheet({super.key, required this.initial, required this.sports, required this.count});
  final SearchFilters initial;
  /// Sports places have extras (indoor, parking…); other sections don't.
  final bool sports;
  final Future<int?> Function(SearchFilters) count;

  @override
  State<SearchFiltersSheet> createState() => _SearchFiltersSheetState();
}

class _SearchFiltersSheetState extends State<SearchFiltersSheet> {
  late SearchFilters _f = widget.initial;
  int? _count;
  int _asked = 0;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _recount();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _set(SearchFilters f) {
    setState(() => _f = f);
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 300), _recount);
  }

  Future<void> _recount() async {
    final ask = ++_asked;
    try {
      final n = await widget.count(_f);
      if (mounted && ask == _asked) setState(() => _count = n);
    } catch (_) {
      if (mounted && ask == _asked) setState(() => _count = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = _f;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(tr('Filters'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  ),
                  TextButton(
                    onPressed: f.count == 0 && f.sort == 'near' ? null : () => _set(const SearchFilters()),
                    child: Text(tr('Clear all')),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                children: [
                  _group(tr('When'), [
                    _Chip(label: tr('Open now'), on: f.openNow, onTap: () => _set(f.copyWith(openNow: !f.openNow))),
                  ]),
                  _group(tr('How far'), [
                    for (final km in SearchFilters.distances)
                      _Chip(label: '$km km', on: f.km == km, onTap: () => _set(f.copyWith(km: () => f.km == km ? null : km))),
                    _Chip(label: tr('Any'), on: f.km == null, onTap: () => _set(f.copyWith(km: () => null))),
                  ]),
                  _group(tr('Price'), [
                    for (final band in SearchFilters.prices)
                      _Chip(
                        label: priceBandLabel(band),
                        on: f.price == band,
                        onTap: () => _set(f.copyWith(price: f.price == band ? (null, null) : band)),
                      ),
                  ]),
                  _group(tr('More'), [
                    _Chip(label: tr('Has offers'), on: f.offers, onTap: () => _set(f.copyWith(offers: !f.offers))),
                    _Chip(label: tr('4+ ★'), on: f.minRating == 4, onTap: () => _set(f.copyWith(minRating: () => f.minRating == 4 ? null : 4))),
                    if (widget.sports)
                      for (final x in SearchFilters.sportFeatures)
                        _Chip(
                          label: featureLabel(x),
                          on: f.features.contains(x),
                          onTap: () => _set(f.copyWith(features: f.features.contains(x) ? ({...f.features}..remove(x)) : {...f.features, x})),
                        ),
                  ]),
                  _group(tr('Sort'), [
                    for (final s in SearchFilters.sorts) _Chip(label: sortLabel(s), on: f.sort == s, onTap: () => _set(f.copyWith(sort: s))),
                  ]),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  key: const ValueKey('search_filters_show'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.amber,
                    foregroundColor: AppColors.primary,
                    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () => Navigator.pop(context, f),
                  child: Text(_count == null
                      ? tr('Show places')
                      : _count == 1
                          ? tr('Show 1 place')
                          : trf('Show {0} places', [_count])),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _group(String title, List<Widget> chips) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title.toUpperCase(),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1, color: AppColors.textMuted)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: chips),
          ],
        ),
      );
}

/// A filter chip: navy when on, white with a line when off.
class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.label, required this.on, required this.onTap, this.icon});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = on ? Colors.white : AppColors.textPrimary;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? AppColors.primary : Colors.white,
        shape: StadiumBorder(side: BorderSide(color: on ? AppColors.primary : AppColors.playerBorder)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)],
                  Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A recent search or a section to browse.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: const StadiumBorder(side: BorderSide(color: AppColors.playerBorder)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 6),
                Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
              ],
            ),
          ),
        ),
      );
}

/// A row in a white card: a suggestion or a trending kind.
class _Row extends StatelessWidget {
  const _Row({required this.leading, this.title, this.titleParts, this.subtitle, this.trailing, required this.onTap});
  final Widget leading;
  final String? title;
  final List<(String, bool)>? titleParts;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 15, color: AppColors.textPrimary, fontWeight: FontWeight.w500);
    final parts = titleParts ?? [(title ?? '', true)];
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text.rich(
                      TextSpan(children: [
                        for (final (text, bold) in parts)
                          TextSpan(text: text, style: bold ? style.copyWith(fontWeight: FontWeight.w800) : style),
                      ]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if ((subtitle ?? '').isNotEmpty)
                      Text(subtitle!,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.fg, required this.bg});
  final String text;
  final Color fg, bg;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: fg)),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, required this.onAction});
  final String text;
  final String? action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: AppColors.textSecondary)),
              if (action != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(onPressed: onAction, child: Text(action!)),
              ],
            ],
          ),
        ),
      );
}

/// What people search for most, and the section each belongs to.
List<({String label, String section})> get popularSearches => [
  (label: tr('Haircut'), section: 'beauty'),
  (label: tr('AC service'), section: 'home'),
  (label: tr('Wedding hall'), section: 'venues'),
  (label: tr('Badminton'), section: 'sports'),
  (label: tr('Bike service'), section: 'vehicles'),
  (label: tr('Caterer'), section: 'events'),
];

/// A section's drawing on its own soft tint.
class _SectionArtTile extends StatelessWidget {
  const _SectionArtTile({required this.section, this.padding = 8});
  final String section;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final t = sectionTint(section);
    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(18)),
      child: sectionArtKeys.contains(section)
          ? SvgPicture.asset('assets/sections/$section.svg', fit: BoxFit.contain)
          : Icon(sectionIcon(section), size: 24, color: t.fg),
    );
  }
}

/// A popular search: the section's drawing and the words.
class _PickCard extends StatelessWidget {
  const _PickCard({required this.label, required this.section, required this.onTap});
  final String label, section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.playerBorder)),
          child: Row(
            children: [
              SizedBox(width: 40, height: 40, child: _SectionArtTile(section: section, padding: 6)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.primary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
