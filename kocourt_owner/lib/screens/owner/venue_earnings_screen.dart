import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:intl/intl.dart';
import 'booking_price_export.dart';
import 'owner_copy.dart';

class VenueEarningsScreen extends StatefulWidget {
  final int courtId;
  const VenueEarningsScreen({super.key, required this.courtId});

  @override
  State<VenueEarningsScreen> createState() => _VenueEarningsScreenState();
}

class _VenueEarningsScreenState extends State<VenueEarningsScreen> {
  Map<String, dynamic>? _summary;
  List<Map<String, dynamic>> _transactions = [];
  bool _loading = true;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    Map<String, dynamic>? summary;
    List<Map<String, dynamic>>? transactions;
    try {
      final res = await Api().get('/earnings/venue', params: {'court_id': widget.courtId});
      final data = Map<String, dynamic>.from(res.data as Map);
      final raw = data['summary'];
      if (raw is! Map || !raw.containsKey('total')) {
        throw FormatException(ot('Venue booking prices were incomplete.'));
      }
      summary = Map<String, dynamic>.from(raw);
      transactions = List<Map<String, dynamic>>.from(
        (data['transactions'] ?? []).map((e) => Map<String, dynamic>.from(e)),
      );
    } catch (caught) {
      error = caught is FormatException
          ? caught.message
          : Api.failureMessage(caught, fallback: ot('Could not load booking prices.'));
    }
    if (!mounted) return;
    setState(() {
      if (summary != null) {
        _summary = summary;
        _transactions = transactions ?? [];
      }
      _error = error;
      _loading = false;
    });
  }

  Future<void> _export() async {
    final spec = bookingPriceExport(courtId: widget.courtId);
    if (spec == null || _exporting) return;
    setState(() => _exporting = true);
    String message;
    try {
      final res = await Api().dio.get(
        '/earnings/export',
        queryParameters: spec.query,
        options: Options(headers: {'Accept': 'text/csv'}),
      );
      final body = res.data is String ? res.data as String : '';
      if (!bookingPriceCsv(body)) {
        throw FormatException(ot('The export was not a booking-price file.'));
      }
      await Clipboard.setData(ClipboardData(text: body));
      message = ot('Booking prices copied. Paste them into a spreadsheet.');
    } catch (caught) {
      message = caught is FormatException
          ? caught.message
          : Api.failureMessage(caught, fallback: ot('Could not export booking prices.'));
    }
    if (!mounted) return;
    setState(() => _exporting = false);
    context.toastInfo(message);
  }

  String _formatCurrency(dynamic val) {
    final num = double.tryParse('${val ?? 0}') ?? 0;
    return NumberFormat.currency(locale: 'en_IN', symbol: '\u20B9', decimalDigits: 0).format(num);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      appBar: AppBar(
        // Shrinks rather than cuts when the actions take the room (Tamil).
        title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(ot('Venue earnings'))),
        actions: [
          if (_summary != null)
            TextButton(
              onPressed: _exporting ? null : _export,
              child: Text(_exporting ? ot('Exporting') : ot('Export CSV')),
            ),
        ],
      ),
      body: _loading
          ? const AppLoader()
          : _summary == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error ?? ot('No booking prices yet'), textAlign: TextAlign.center),
                        TextButton(onPressed: _load, child: Text(ot('Try again'))),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  color: AppColors.primary,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_error != null) ...[
                          Text(_error!, style: const TextStyle(color: AppColors.error)),
                          const SizedBox(height: 12),
                        ],
                        Text(
                          ot('These are confirmed booking prices, including walk-ins. They are not payments collected and not payouts.'),
                          style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textMuted),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: _statCard(ot('Booking prices'), _formatCurrency(_summary!['total']), AppColors.primary, Icons.receipt_long)),
                            const SizedBox(width: 12),
                            Expanded(child: _statCard(ot('Today'), _formatCurrency(_summary!['today']), AppColors.secondary, Icons.calendar_today_outlined)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(child: _statCard(ot('This week'), _formatCurrency(_summary!['this_week']), AppColors.info, Icons.trending_up)),
                            const SizedBox(width: 12),
                            Expanded(child: _statCard(ot('This month'), _formatCurrency(_summary!['this_month']), AppColors.primary, Icons.calendar_month_outlined)),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Text(ot('Bookings'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 12),
                        if (_transactions.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              children: [
                                Icon(Icons.receipt_long, size: 40, color: AppColors.textDisabled),
                                const SizedBox(height: 8),
                                Text(ot('No transactions yet'), style: TextStyle(color: AppColors.textMuted)),
                              ],
                            ),
                          )
                        else
                          ..._transactions.map((t) => _transactionTile(t)),
                      ],
                    ),
                  ),
                ),
    );
  }

  Widget _statCard(String label, String value, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28, height: 28,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 14, color: color),
              ),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 12),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textMuted)),
        ],
      ),
    );
  }

  Widget _transactionTile(Map<String, dynamic> t) {
    final type = t['type']?.toString() ?? 'booking';
    final isSubscription = type == 'subscription';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: (isSubscription ? AppColors.primary : AppColors.secondary).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isSubscription ? AppIcons.award : Icons.receipt_long,
              size: 18,
              color: isSubscription ? AppColors.primary : AppColors.secondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t['guest_name'] ?? t['user_name'] ?? ot('Booking'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  venueEarningLine(t),
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Text(
            _formatCurrency(t['total_price']),
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.secondary),
          ),
        ],
      ),
    );
  }
}

/// "Court 2 · Today · 6–7 PM": the space (or whole venue) and when, never a raw timestamp.
String venueEarningLine(Map<String, dynamic> t, {DateTime? now}) {
  final space = '${t['space_name'] ?? ''}'.trim();
  final start = DateTime.tryParse('${t['start_time'] ?? ''}'.replaceFirst(' ', 'T'));
  return [
    space.isEmpty ? ot('Whole venue') : space,
    if (start != null) otDay(start, now: now),
    if (start != null) clockRange(t['start_time'], t['end_time']),
  ].join(' · ');
}
