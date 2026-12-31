import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../owner/owner_copy.dart';
import 'help_content.dart';

/// Help: a list of topics, each a short step-by-step page in English or Tamil.
class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key});

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  @override
  void initState() {
    super.initState();
    ownerLanguage.addListener(_refresh);
  }

  @override
  void dispose() {
    ownerLanguage.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lang = ownerLanguage.value;
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(title: Text(ot('Help'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final t in helpTopics)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md), side: BorderSide(color: AppColors.border)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  title: Text(t.title.text(lang), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  subtitle: Text(t.summary.text(lang), style: const TextStyle(fontSize: 14, height: 1.35)),
                  trailing: Icon(AppIcons.chevronRight, size: 18, color: AppColors.textDisabled),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HelpTopicScreen(topicId: t.id))),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One help topic, laid out as steps with large text.
class HelpTopicScreen extends StatelessWidget {
  final String topicId;
  const HelpTopicScreen({super.key, required this.topicId});

  @override
  Widget build(BuildContext context) {
    final topic = helpTopic(topicId);
    final lang = ownerLanguage.value;
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(title: Text(topic?.title.text(lang) ?? ot('Help'), style: const TextStyle(fontWeight: FontWeight.w800))),
      body: topic == null
          ? Center(child: Text(ot('Help')))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
              children: [
                Text(topic.summary.text(lang), style: TextStyle(fontSize: 15, color: AppColors.textSecondary, height: 1.4)),
                for (final section in topic.sections) ...[
                  const SizedBox(height: 20),
                  Text(section.title.text(lang), style: AppFonts.display(fontSize: 18, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 8),
                  for (final line in section.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(padding: EdgeInsets.only(top: 2, right: 8), child: Text('•', style: TextStyle(fontSize: 16))),
                          Expanded(child: Text(line.text(lang), style: const TextStyle(fontSize: 16, height: 1.45))),
                        ],
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}
