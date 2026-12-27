import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

import 'chat_list_screen.dart';
import 'chat_threads_screen.dart';

/// One inbox: chats with people (groups and friends) and chats with venues
/// about a booking, as two tabs.
class MessagesScreen extends StatelessWidget {
  const MessagesScreen({super.key, this.initialTab = 0});

  /// 0 = People, 1 = Venues.
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab.clamp(0, 1),
      child: Scaffold(
        backgroundColor: AppColors.playerSurface,
        appBar: AppBar(
          title: Text(tr('Messages')),
          centerTitle: false,
          bottom: TabBar(
            labelStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            indicatorColor: context.brand.primary,
            labelColor: context.brand.primary,
            unselectedLabelColor: AppColors.textSecondary,
            tabs: [
              Tab(text: tr('People')),
              Tab(text: tr('Venues')),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            ChatListScreen(embedded: true),
            ChatThreadsScreen(embedded: true),
          ],
        ),
      ),
    );
  }
}
