import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';
import '../../core/lang.dart';

import 'ghost_places.dart';
import 'home_sections.dart' show fetchSectionPlaces;
import 'widgets/ghost_card.dart';

/// Every nearby place that isn't on Reservd yet, most asked-for first. [section]: one section
/// of Home ('events', 'vehicles'…); without it, sports venues.
class NotOnKoCourtScreen extends StatefulWidget {
  const NotOnKoCourtScreen({super.key, this.section});
  final String? section;

  @override
  State<NotOnKoCourtScreen> createState() => _NotOnKoCourtScreenState();
}

class _NotOnKoCourtScreenState extends State<NotOnKoCourtScreen> {
  List<Map<String, dynamic>>? _found;

  bool get _sports => widget.section == null || widget.section == 'sports';

  @override
  void initState() {
    super.initState();
    if (!_sports) _load();
  }

  Future<void> _load() async {
    List<Map<String, dynamic>> found = const [];
    try {
      found = await fetchSectionPlaces(context, widget.section!);
    } catch (_) {
      // Shown as "No other places nearby."
    }
    if (mounted) setState(() => _found = found);
  }

  @override
  Widget build(BuildContext context) {
    final venues = context.watch<VenueProvider>();
    if (!_sports && _found == null) {
      return Scaffold(appBar: AppBar(title: Text(tr('Not on Reservd yet'))), body: const Center(child: CircularProgressIndicator()));
    }
    final places = placesToShow(_sports ? venues.ghostPlaces : _found!, venues.userLat, venues.userLng);
    return Scaffold(
      backgroundColor: AppColors.surfaceDim,
      appBar: AppBar(title: Text(tr('Not on Reservd yet'))),
      body: places.isEmpty
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  tr('No other places nearby.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              itemCount: places.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) => i == 0
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                      child: Text(
                        _sports
                            ? "You can't book these on Reservd yet. When enough players ask, we bring the venue on board."
                            : "You can't book these on Reservd yet. When enough people ask, we bring the business on board.",
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                    )
                  : GhostRow(place: places[i - 1]),
            ),
    );
  }
}
