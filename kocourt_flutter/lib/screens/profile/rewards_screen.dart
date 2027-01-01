import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/lang.dart';

int _n(dynamic v) => (v is num ? v : num.tryParse('$v') ?? 0).round();

/// 1240 → "1,240".
String formatCount(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// "1 more game, then one free" or "Your next game is free".
String stampLine(int have, int need) {
  final left = need - have;
  if (left <= 0) return tr('Your next game is free');
  return left == 1 ? tr('1 more game, then one free') : trf('{0} more games, then one free', [left]);
}

/// The navy card's line under the progress bar.
String tierLine(Map tier) {
  final next = tier['next'];
  if (next is! Map) return trf('You are {0}: thank you for playing with us', [PaymentService.pick(tier, 'name')]);
  final more = _n(next['more']);
  return more == 1 ? trf('1 more booking to {0}', [PaymentService.pick(next, 'name')]) : trf('{0} more bookings to {1}', [more, PaymentService.pick(next, 'name')]);
}

/// Rewards: Reservd points and level, stamp cards from places, and invite a friend (GET /rewards).
class RewardsScreen extends StatefulWidget {
  const RewardsScreen({super.key});

  @override
  State<RewardsScreen> createState() => _RewardsScreenState();
}

class _RewardsScreenState extends State<RewardsScreen> {
  Map<String, dynamic>? data;
  String? error;
  final code = TextEditingController();
  bool sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/rewards', quiet: true);
      if (!mounted) return;
      setState(() { data = Map<String, dynamic>.from(res.data as Map); error = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = Api.failureMessage(e, fallback: tr('Rewards could not be loaded.')));
    }
  }

  Future<void> _enterCode() async {
    final text = code.text.trim();
    if (text.isEmpty) return;
    setState(() => sending = true);
    try {
      await Api().post('/rewards/invite', data: {'code': text});
      if (!mounted) return;
      context.toastSuccess(tr('Done. You both get the points when your first booking is paid.'));
      code.clear();
      await _load();
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: tr('That code could not be used.')));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceWhite,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        title: Text(tr('Rewards'), style: AppFonts.display(fontSize: 18, color: AppColors.primary)),
      ),
      body: d == null
          ? Center(
              child: error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(onPressed: _load, child: Text(tr('Try again'))),
                      ]),
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                children: [
                  PointsCard(data: d),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(tr("Points pay toward Reservd's fee when you book. Places' offers are separate and come off the price."),
                        style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.textSecondary)),
                  ),
                  if ((d['stamps'] as List?)?.isNotEmpty == true) ...[
                    _kicker(tr('STAMP CARDS')),
                    for (final c in d['stamps'] as List) if (c is Map) StampCard(card: c),
                  ],
                  _kicker(tr('INVITE')),
                  _invite(Map<String, dynamic>.from(d['invite'] as Map)),
                  if ((d['history'] as List?)?.isNotEmpty == true) ...[
                    _kicker(tr('POINTS HISTORY')),
                    Container(
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.playerBorder)),
                      child: Column(
                        children: [
                          for (final h in d['history'] as List)
                            if (h is Map)
                              ListTile(
                                dense: true,
                                title: Text(PaymentService.pick(h, 'what'), style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
                                subtitle: Text(friendlyDay(DateTime.tryParse('${h['at']}'.replaceFirst(' ', 'T')) ?? DateTime.now())),
                                trailing: Text('${_n(h['points']) > 0 ? '+' : ''}${_n(h['points'])}',
                                    style: AppFonts.score(fontSize: 15, color: _n(h['points']) > 0 ? AppColors.secondary : AppColors.textSecondary)),
                              ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _kicker(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: AppColors.textSecondary)),
      );

  Widget _invite(Map<String, dynamic> invite) {
    final rupees = _n(invite['reward_rupees']);
    final myCode = '${invite['code']}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFF4F5F7), borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.card_giftcard_rounded, color: AppColors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trf('Invite a friend, both get ₹{0}', [rupees]), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.primary)),
                    Text(tr('When they make their first booking'), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    if (_n(invite['friends']) > 0)
                      Text(trf('{0} friends joined so far', [_n(invite['friends'])]), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.primary, width: 1.2)),
                child: SelectableText(myCode, style: AppFonts.score(fontSize: 18, color: AppColors.primary).copyWith(letterSpacing: 3)),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 50,
              child: FilledButton.icon(
                onPressed: () => SharePlus.instance.share(ShareParams(
                  text: trf('Book sports courts, halls and services on Reservd. Use my code {0} and we both get ₹{1} when you make your first booking: https://www.kocourt.com', [myCode, rupees]),
                )),
                style: FilledButton.styleFrom(backgroundColor: AppColors.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                icon: const Icon(Icons.ios_share_rounded, size: 18),
                label: Text(tr('Share'), style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
        if (invite['can_enter'] == true) ...[
          const SizedBox(height: 14),
          Text(tr("Have a friend's code?"), style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    hintText: tr('ENTER CODE'),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.playerBorder)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.playerBorder)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 50,
                child: OutlinedButton(
                  onPressed: sending ? null : _enterCode,
                  style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  child: Text(tr('Apply'), style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ] else if (invite['entered'] == true && invite['rewarded'] != true)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(tr("Your friend's code is saved. The points come with your first paid booking."),
                style: const TextStyle(fontSize: 12.5, color: AppColors.secondary, fontWeight: FontWeight.w700)),
          ),
      ],
    );
  }
}

/// The navy card: level, points and what they are worth, and the way to the next level.
class PointsCard extends StatelessWidget {
  const PointsCard({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final tier = Map<String, dynamic>.from((data['tier'] as Map?) ?? const {});
    final next = tier['next'] is Map ? tier['next'] as Map : null;
    final from = _n(tier['from']);
    final have = _n(tier['bookings']);
    final progress = next == null ? 1.0 : ((have - from) / (_n(next['at']) - from).clamp(1, 1000)).clamp(0.0, 1.0);
    final rate = data['rate'] is Map ? data['rate'] as Map : const {};
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            right: -60,
            top: -60,
            child: Container(width: 150, height: 150, decoration: const BoxDecoration(color: Color(0xFF233B66), shape: BoxShape.circle)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trf('{0} MEMBER', [PaymentService.pick(tier, 'name').toUpperCase()]),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: AppColors.amber)),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(formatCount(_n(data['points'])), style: AppFonts.score(fontSize: 36, color: Colors.white)),
                  const SizedBox(width: 8),
                  Text(tr('points'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                ],
              ),
              Text(trf('Worth {0} on your next booking', [rupees((data['worth'] as num?)?.toDouble() ?? 0)]),
                  style: const TextStyle(fontSize: 13.5, color: Color(0xDDFFFFFF))),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: progress, minHeight: 7, backgroundColor: const Color(0xFF34507F), color: AppColors.amber),
              ),
              const SizedBox(height: 8),
              Text('${tierLine(tier)} · ${trf('{0} points for every ₹10', [_n(rate['earn_per_10'])])}',
                  style: const TextStyle(fontSize: 12.5, color: Color(0xDDFFFFFF))),
            ],
          ),
        ],
      ),
    );
  }
}

/// One place's stamp card: its photo and name, the stamps and the free one.
class StampCard extends StatelessWidget {
  const StampCard({super.key, required this.card});
  final Map card;

  @override
  Widget build(BuildContext context) {
    final have = _n(card['have']);
    final need = _n(card['need']);
    final photo = photoLink(card['photo']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.playerBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: photo.isEmpty
                      ? const ColoredBox(color: AppColors.creamDeep, child: Icon(Icons.storefront_rounded, size: 20, color: AppColors.primary))
                      : CachedNetworkImage(imageUrl: photo, fit: BoxFit.cover, errorWidget: (_, _, _) => const ColoredBox(color: AppColors.creamDeep)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${card['place']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.primary)),
                    Text('${PaymentService.pick(card, 'title')} · ${stampLine(have, need)}', style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          StampDots(have: have, need: need),
        ],
      ),
    );
  }
}

/// Filled circles for the stamps, empty ones for the rest, and FREE at the end.
class StampDots extends StatelessWidget {
  const StampDots({super.key, required this.have, required this.need});
  final int have;
  final int need;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < need; i++)
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: i < have ? AppColors.primary : Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: i < have ? AppColors.primary : AppColors.textDisabled, width: 1.4),
            ),
            child: i < have ? const Icon(Icons.check_rounded, size: 15, color: AppColors.amber) : null,
          ),
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: AppColors.amber, shape: BoxShape.circle),
          child: Text(tr('FREE'), style: const TextStyle(fontSize: 7.5, fontWeight: FontWeight.w900, color: AppColors.primary)),
        ),
      ],
    );
  }
}
