import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../court_details/court_details_screen.dart';
import 'court_list_params.dart';
import '../home/home_logic.dart' show hourLabel, isOpenNow;

/// Look around one spot for venues free at one hour (a full hour on a venue page).
class FreeAt {
  const FreeAt({required this.date, required this.hour, required this.lat, required this.lng, this.exceptId});
  final String date;
  final int hour;
  final double lat;
  final double lng;

  /// The venue the player came from, which is full then.
  final int? exceptId;
}

class FindCourtsScreen extends StatefulWidget {
  const FindCourtsScreen({super.key, this.freeAt});

  /// Null lists every venue.
  final FreeAt? freeAt;

  @override
  State<FindCourtsScreen> createState() => _FindCourtsScreenState();
}

class _FindCourtsScreenState extends State<FindCourtsScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = true;
  bool _searched = false;
  String? _error;
  String _selectedType = 'All';

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (mounted && !_loading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      _error = null;
    }
    try {
      final at = widget.freeAt;
      final res = at == null
          ? await Api().get('/courts', params: courtListParams(query: _searchCtrl.text, type: _selectedType))
          : await Api().get('/courts/available-at', params: freeAtParams(at.date, at.hour, at.lat, at.lng));
      _results = List<Map<String, dynamic>>.from(
        (res.data['records'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      if (at != null) {
        _results.removeWhere((v) => '${v['id']}' == '${at.exceptId}' || (_selectedType != 'All' && v['type'] != _selectedType));
      }
    } catch (caught) {
      _results = [];
      _error = Api.failureMessage(caught, fallback: tr('The venues could not be loaded.'));
    }
    if (mounted) {
      setState(() {
        _loading = false;
        _searched = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final freeAt = widget.freeAt;
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: Text(freeAt == null ? tr('All venues') : '${tr('Free at {0}', [hourLabel(freeAt.hour)])} · ${trDay(DateTime.parse(freeAt.date))}')),
      body: Column(
        children: [
          // Search bar
          if (freeAt != null) const SizedBox(height: 12) else Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchCtrl,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: tr('Search venues or areas'),
                prefixIcon: const Icon(AppIcons.search, size: 18),
                suffixIcon: IconButton(tooltip: tr('Search'), onPressed: _search, icon: const Icon(Icons.arrow_forward_rounded, size: 18)),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              ),
            ),
          ),
          // Type chips
          SizedBox(
            height: 40,
            child: EdgeFade(
              child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 32, 0),
              children: sportCategories.map((c) {
                final sel = _selectedType == c.id;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _selectedType = c.id);
                      _search();
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
                      decoration: BoxDecoration(
                        color: sel ? (c.id == 'All' ? AppColors.primary : sportTint(c.id).fg) : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: sel ? Colors.transparent : AppColors.border),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        SportIcon(c.id, size: 18, tone: sel ? Colors.white : null, tint: sel ? sportTint(c.id).fg : null, fallback: c.icon),
                        const SizedBox(width: 6),
                        Text(tr(c.label), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: sel ? Colors.white : AppColors.textPrimary)),
                      ]),
                    ),
                  ),
                );
              }).toList(),
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Results
          Expanded(
            child: _loading
                ? const AppLoader()
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, textAlign: TextAlign.center),
                              TextButton(onPressed: _search, child: Text(tr('Try again'))),
                            ],
                          ),
                        ),
                      )
                    : _results.isEmpty
                    ? Center(child: Text(_searched ? tr(freeAt == null ? 'No venues found' : 'No free venue nearby at this time') : tr('Loading venues'), style: const TextStyle(color: AppColors.textMuted)))
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _results.length,
                        itemBuilder: (_, i) {
                          final c = _results[i];
                          final tint = sportTint(c['type']);
                          final open = isOpenNow(c, DateTime.now());
                          final rating = num.tryParse('${c['avg_rating'] ?? ''}');
                          final place = [
                            if ('${c['location'] ?? ''}'.isNotEmpty) '${c['location']}',
                            if (c['distance_km'] != null) '${c['distance_km']} km',
                          ].join(' · ');
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CourtDetailsScreen(courtId: courtIdFrom(c['id']), initialDate: freeAt?.date, initialHour: freeAt?.hour))),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(14),
                                        child: SizedBox.square(dimension: 88, child: VenuePhoto(url: c['image_url'], type: c['type'], iconSize: 36)),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(children: [
                                              SportIcon(c['type'], size: 15, tint: Colors.white),
                                              const SizedBox(width: 5),
                                              Flexible(child: Text(sportLabel(c['type']).toUpperCase(), style: AppFonts.score(fontSize: 12, letterSpacing: 1, color: tint.fg))),
                                            ]),
                                            const SizedBox(height: 3),
                                            Text('${c['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppFonts.display(fontSize: 16)),
                                            if (place.isNotEmpty)
                                              Text(place, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                                            const SizedBox(height: 6),
                                            Row(children: [
                                              if (venueListRate(c) != null) ...[
                                                Text(venueRateLabel(c), style: AppFonts.score(fontSize: 14, color: AppColors.textPrimary)),
                                                const SizedBox(width: 10),
                                              ],
                                              if (rating != null && rating > 0) ...[
                                                const Icon(Icons.star_rounded, size: 15, color: Color(0xFFF59E0B)),
                                                Text(rating.toStringAsFixed(1), style: AppFonts.score(fontSize: 14, color: AppColors.textPrimary)),
                                                const SizedBox(width: 10),
                                              ],
                                              Flexible(
                                                child: Text(
                                                    freeAt != null ? tr('Free {0}', [hourLabel(freeAt.hour)]) : (open ? tr('Open now') : tr('Closed')),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: open || freeAt != null ? AppColors.secondary : AppColors.textMuted)),
                                              ),
                                            ]),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
