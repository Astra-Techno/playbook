import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../events/events_screen.dart';
import '../matches/matches_screen.dart';

/// One tab for playing with others: open games (Matches) and events (runs, camps, trials, tournaments).
class PlayScreen extends StatelessWidget {
  const PlayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          title: const Text('Play'),
          centerTitle: false,
          bottom: const TabBar(
            labelColor: AppColors.primary,
            indicatorColor: AppColors.primary,
            tabs: [Tab(text: 'Games'), Tab(text: 'Events')],
          ),
        ),
        body: const TabBarView(
          children: [MatchesScreen(embedded: true), EventsScreen(embedded: true)],
        ),
      ),
    );
  }
}
