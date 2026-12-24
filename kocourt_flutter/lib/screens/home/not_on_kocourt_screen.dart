import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:provider/provider.dart';

import 'ghost_places.dart';
import 'widgets/ghost_card.dart';

/// Every nearby place that isn't on KoCourt yet, most asked-for first.
class NotOnKoCourtScreen extends StatelessWidget {
  const NotOnKoCourtScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final venues = context.watch<VenueProvider>();
    final places = placesToShow(venues.ghostPlaces, venues.userLat, venues.userLng);
    return Scaffold(
      backgroundColor: AppColors.surfaceDim,
      appBar: AppBar(title: const Text('Not on KoCourt yet')),
      body: places.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No other places nearby.',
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
                  ? const Padding(
                      padding: EdgeInsets.fromLTRB(4, 0, 4, 4),
                      child: Text(
                        "You can't book these on KoCourt yet. When enough players ask, we bring the venue on board.",
                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                    )
                  : GhostRow(place: places[i - 1]),
            ),
    );
  }
}
