import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../../matches/matches_screen.dart';
import '../home_logic.dart';


/// Matchday card: open games that still need players; hidden when there are none.
class PlayersWantedTile extends StatefulWidget {
  const PlayersWantedTile({super.key});

  @override
  State<PlayersWantedTile> createState() => _PlayersWantedTileState();
}

class _PlayersWantedTileState extends State<PlayersWantedTile> {
  int? _count;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/match-requests');
      final rows = List<Map<String, dynamic>>.from(
        (res.data['requests'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
      if (mounted) setState(() => _count = gamesNeedingPlayers(rows, DateTime.now()));
    } catch (_) {
      // Shows a dash when matches cannot be loaded.
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _count;
    if (count == null || count == 0) return const SizedBox.shrink();
    void open() => Navigator.push(context, MaterialPageRoute(builder: (_) => const MatchesScreen()));
    return KoCard(
      kicker: 'Players wanted',
      title: count == 1 ? '1 open game needs players' : '$count open games need players',
      meta: 'Join a game near you',
      badge: '$count',
      actionLabel: 'See open games',
      secondaryAction: true,
      onAction: open,
      onTap: open,
    );
  }
}
