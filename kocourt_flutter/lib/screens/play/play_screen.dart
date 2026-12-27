import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../events/events_screen.dart';
import '../matches/matches_screen.dart';
import 'classes_screen.dart';
import '../../core/lang.dart';

/// One tab for playing with others: open games (Matches), events (runs, camps, trials, tournaments) and coaching classes.
class PlayScreen extends StatelessWidget {
  const PlayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: AppColors.playerSurface,
        appBar: AppBar(
          title: Text(tr('Play')),
          centerTitle: false,
          bottom: TabBar(
            labelColor: AppColors.playerPrimary,
            indicatorColor: AppColors.playerPrimary,
            tabs: [Tab(text: tr('Games')), Tab(text: tr('Events')), Tab(text: tr('Classes'))],
          ),
        ),
        body: const TabBarView(
          children: [MatchesScreen(embedded: true), EventsScreen(embedded: true), ClassesScreen()],
        ),
      ),
    );
  }
}
