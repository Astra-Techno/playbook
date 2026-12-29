import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import '../../core/lang.dart';

int _n(dynamic v) => (v is num ? v : num.tryParse('$v') ?? 0).round();

/// True when an hour on [date] (yyyy-MM-dd) starting at [hour] is in the offer's days, hours and dates.
bool offerCovers(Map o, String date, int hour, {int minute = 0}) {
  if (date.compareTo('${o['starts_on']}') < 0) return false;
  final ends = o['ends_on'];
  if (ends != null && date.compareTo('$ends') > 0) return false;
  final day = DateTime.tryParse(date);
  if (day == null) return false;
  final days = '${o['days'] ?? '1111111'}';
  if (days.length != 7 || days[day.weekday - 1] != '1') return false;
  if (o['start_minute'] == null) return true;
  final m = hour * 60 + minute;
  return m >= _n(o['start_minute']) && m < _n(o['end_minute']);
}

/// The price the slot grid shows with the best offer anyone gets by itself (% or ₹ off for
/// everyone), or null when none covers the hour. The same rule as the server's Offers::slotPrice.
double? offerHourPrice(List<Map> offers, String date, int hour, double price) {
  double? best;
  for (final o in offers) {
    if (o['audience'] != 'everyone' || !(o['kind'] == 'percent' || o['kind'] == 'flat') || !offerCovers(o, date, hour)) continue;
    final value = _n(o['value']).toDouble();
    var off = o['kind'] == 'percent' ? price * value / 100 : value;
    if (o['kind'] == 'percent' && o['max_off'] != null && off > _n(o['max_off'])) off = _n(o['max_off']).toDouble();
    if (off > price) off = price;
    final p = ((price - off.floorToDouble()) * 100).roundToDouble() / 100;
    if (best == null || p < best) best = p;
  }
  return best != null && best < price ? best : null;
}

/// The label on the right of an offer here: applied by itself, a stamp card, or for new customers.
String offerTag(Map o) => switch ('${o['kind']}') {
      'nth_free' => tr('STAMP'),
      'first_visit' => tr('NEW'),
      _ => o['audience'] == 'new' ? tr('NEW') : tr('AUTO'),
    };

/// "Offers here" on a place page: each offer in one line, with the customer's stamps.
class OffersHere extends StatelessWidget {
  const OffersHere({super.key, required this.offers});
  final List<Map> offers;

  @override
  Widget build(BuildContext context) {
    if (offers.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.playerBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('Offers here'), style: AppFonts.display(fontSize: 16, color: AppColors.primary)),
          const SizedBox(height: 8),
          for (final o in offers)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(color: const Color(0xFFFFF4E0), borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Icon(o['kind'] == 'nth_free' ? Icons.check_rounded : Icons.local_offer_outlined, size: 17, color: const Color(0xFFB86E00)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_line(o), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.primary))),
                  const SizedBox(width: 6),
                  Text(offerTag(o), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.6, color: Color(0xFFB86E00))),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _line(Map o) {
    final title = PaymentService.pick(o, 'title');
    if (o['kind'] == 'nth_free' && o['stamps'] is Map) return '$title · ${trf('you have {0}', [_n(o['stamps']['have'])])}';
    final line = PaymentService.pick(o, 'line');
    return line.isEmpty ? title : '$title · $line';
  }
}
