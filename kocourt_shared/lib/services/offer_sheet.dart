import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../core/fonts.dart';
import '../core/format.dart';
import 'payment_service.dart';

/// The quote the customer agreed to and the payload that asked for it (with their offer and points).
class ReviewedQuote {
  const ReviewedQuote(this.quote, this.payload);
  final Map<String, dynamic> quote;
  final Map<String, dynamic> payload;
}

String _t(String english, [List<Object?> values = const []]) => PaymentService.t(english, values);
int _paise(dynamic v) => (v is num ? v : num.tryParse('$v') ?? 0).round();
String _money(int paise) => rupees(paise / 100);

/// "Offers for this booking": a code box, the place's offers and KoCourt points. Each choice asks
/// for a new quote; Done hands back the last one.
Future<ReviewedQuote?> showOfferSheet(
  BuildContext context, {
  required Map<String, dynamic> quote,
  required Map<String, dynamic> payload,
  required Future<Map<String, dynamic>> Function(Map<String, dynamic>) requote,
  String? placeName,
}) {
  return showModalBottomSheet<ReviewedQuote>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surfaceWhite,
    builder: (_) => OfferSheet(quote: quote, payload: payload, requote: requote, placeName: placeName),
  );
}

class OfferSheet extends StatefulWidget {
  const OfferSheet({super.key, required this.quote, required this.payload, required this.requote, this.placeName});
  final Map<String, dynamic> quote;
  final Map<String, dynamic> payload;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) requote;
  final String? placeName;

  @override
  State<OfferSheet> createState() => _OfferSheetState();
}

class _OfferSheetState extends State<OfferSheet> {
  late Map<String, dynamic> quote = widget.quote;
  late Map<String, dynamic> payload = Map<String, dynamic>.from(widget.payload);
  late final code = TextEditingController(text: '${widget.payload['offer_code'] ?? ''}');
  bool busy = false;
  String? error;

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Map get offers => quote['offers'] is Map ? quote['offers'] as Map : const {};
  Map get points => quote['points'] is Map ? quote['points'] as Map : const {};
  List<Map> get list => [for (final x in (offers['list'] as List?) ?? const []) if (x is Map) x];
  Map get snapshot => quote['snapshot'] as Map;
  int get total => _paise(snapshot['price']['total']);
  int get saved => _paise(snapshot['offer'] is Map ? snapshot['offer']['paise'] : 0) + _paise(snapshot['points'] is Map ? snapshot['points']['paise'] : 0);

  Future<void> _ask(Map<String, dynamic> change) async {
    final next = Map<String, dynamic>.from(payload)..addAll(change);
    setState(() { busy = true; error = null; });
    try {
      final q = await widget.requote(next);
      if (!mounted) return;
      setState(() {
        quote = q;
        payload = next;
        if (change.containsKey('offer_code') && q['offers'] is Map && q['offers']['code'] == 'not_found') error = _t('That code was not found here');
      });
    } on DioException catch (e) {
      if (!mounted) return;
      final data = e.response?.data;
      setState(() => error = data is Map && data['message'] != null ? '${data['message']}' : _t('Could not update the price. Try again.'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final place = list;
    final usable = _paise(points['usable']);
    final using = _paise(points['used']) > 0;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(_t('Offers for this booking'), style: AppFonts.display(fontSize: 18, color: AppColors.primary))),
                IconButton(onPressed: () => Navigator.pop(context, ReviewedQuote(quote, payload)), icon: const Icon(Icons.close_rounded), tooltip: _t('Done')),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: code,
                    textCapitalization: TextCapitalization.characters,
                    decoration: InputDecoration(
                      hintText: _t('ENTER CODE'),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.playerBorder)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.playerBorder)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: busy ? null : () => _ask({'offer_code': code.text.trim(), 'offer': 'auto'}),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.primary, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    child: Text(_t('Apply'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
            if (error != null)
              Padding(padding: const EdgeInsets.only(top: 6), child: Text(error!, style: const TextStyle(fontSize: 13, color: AppColors.error))),
            const SizedBox(height: 4),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (place.isNotEmpty) ...[
                      _kicker(widget.placeName == null ? _t('FROM THE PLACE') : _t('FROM {0}', [widget.placeName!.toUpperCase()])),
                      for (final o in place)
                        OfferCoupon(
                          badge: PaymentService.pick(o, 'badge'),
                          title: PaymentService.pick(o, 'title'),
                          line: o['eligible'] == true ? PaymentService.pick(o, 'line') : (PaymentService.pick(o, 'reason').isNotEmpty ? PaymentService.pick(o, 'reason') : PaymentService.pick(o, 'line')),
                          applied: o['applied'] == true,
                          enabled: o['eligible'] == true && !busy,
                          dim: o['eligible'] != true,
                          onTap: () => _ask({'offer': o['applied'] == true ? 'none' : _paise(o['id'])}),
                        ),
                    ],
                    if (usable > 0 || using) ...[
                      _kicker(_t('FROM KOCOURT')),
                      OfferCoupon(
                        badge: _t('POINTS'),
                        title: _t('Use {0} points', [using ? _paise(points['used']) : usable]),
                        line: _t('Pay {0} less with your KoCourt points. You have {1}.', [_money((using ? _paise(points['used']) : usable) * 10), _paise(points['balance'])]),
                        applied: using,
                        enabled: !busy,
                        onTap: () => _ask({'use_points': !using}),
                      ),
                    ],
                    if (place.isEmpty && usable == 0 && !using)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(_t('No offers for this booking yet.'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textSecondary)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (saved > 0) Text(_t('You save {0}', [_money(saved)]), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.secondary)),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(_money(total), style: AppFonts.score(fontSize: 22, color: AppColors.primary)),
                          if (saved > 0) ...[
                            const SizedBox(width: 6),
                            Text(_money(total + saved),
                                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, decoration: TextDecoration.lineThrough)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: busy ? null : () => Navigator.pop(context, ReviewedQuote(quote, payload)),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.amber, foregroundColor: AppColors.primary, shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 28)),
                    child: busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.primary))
                        : Text(_t('Done'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _kicker(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
        child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.9, color: AppColors.textSecondary)),
      );
}

/// A coupon: an amber strip with the badge on its side, the title and a line, and Apply or Applied.
class OfferCoupon extends StatelessWidget {
  const OfferCoupon({super.key, required this.badge, required this.title, required this.line, this.applied = false, this.enabled = true, this.dim = false, this.onTap, this.action});
  final String badge;
  final String title;
  final String line;
  final bool applied;
  final bool enabled;
  final bool dim;
  final VoidCallback? onTap;
  /// In place of Apply: e.g. "AUTO" on a place page.
  final String? action;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: dim ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: applied ? AppColors.secondary : AppColors.playerBorder, width: applied ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 40,
                color: dim ? const Color(0xFFFFE2B3) : AppColors.amber,
                alignment: Alignment.center,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Text(badge, maxLines: 1, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1, color: AppColors.primary)),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.primary)),
                      if (line.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(line, style: const TextStyle(fontSize: 12.5, height: 1.3, color: AppColors.textSecondary)),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Center(
                  child: action != null
                      ? Text(action!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 0.6, color: Color(0xFFB86E00)))
                      : applied
                          ? TextButton.icon(
                              onPressed: enabled ? onTap : null,
                              icon: const Icon(Icons.check_rounded, size: 16, color: AppColors.secondary),
                              label: Text(_t('Applied'), style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.secondary)),
                            )
                          : OutlinedButton(
                              onPressed: enabled ? onTap : null,
                              style: OutlinedButton.styleFrom(shape: const StadiumBorder(), side: const BorderSide(color: AppColors.primary), foregroundColor: AppColors.primary, visualDensity: VisualDensity.compact),
                              child: Text(_t('Apply'), style: const TextStyle(fontWeight: FontWeight.w800)),
                            ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
