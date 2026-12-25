import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

// ── Pure helpers (tested in test/slot_timeline_test.dart) ───────────────────

/// Hour cells come from CourtDetailsScreen._applyBoard: start, key, booked (every court is
/// taken), blocked (kept for members), past, price (the lowest free one), band (the lowest
/// of the hour, free or not), varies (courts cost different amounts) and note ("3 free").
bool slotFree(Map<String, dynamic> slot) =>
    slot['booked'] != true && slot['blocked'] != true && slot['past'] != true;

int slotHour(Map<String, dynamic> slot) => int.tryParse('${slot['start']}'.split(':').first) ?? 0;

double slotPrice(Map<String, dynamic> slot, [String key = 'price']) => double.tryParse('${slot[key] ?? ''}') ?? 0;

/// Consecutive hours that share one price, for the price band above the timeline.
class PriceBand {
  const PriceBand(this.price, this.hours, {required this.peak});
  final double price;
  final int hours;
  final bool peak;
}

List<PriceBand> priceBands(List<Map<String, dynamic>> slots) {
  if (slots.isEmpty) return const [];
  final each = [for (final s in slots) slotPrice(s, 'band')];
  final lowest = each.reduce((a, b) => a < b ? a : b);
  final bands = <PriceBand>[];
  var run = 1;
  for (var i = 1; i <= each.length; i++) {
    if (i < each.length && each[i] == each[i - 1]) {
      run++;
      continue;
    }
    bands.add(PriceBand(each[i - 1], run, peak: each[i - 1] > lowest));
    run = 1;
  }
  return bands;
}

/// Free slots from [from] toward [to], stopping at the first slot that is not free.
Set<String> dragRange(List<Map<String, dynamic>> slots, int from, int to) {
  final keys = <String>{};
  final step = to >= from ? 1 : -1;
  for (var i = from; i != to + step; i += step) {
    if (i < 0 || i >= slots.length || !slotFree(slots[i])) break;
    keys.add('${slots[i]['key']}');
  }
  return keys;
}

/// [hours] consecutive free slots starting at [start], or null when one is taken.
Set<String>? extendFrom(List<Map<String, dynamic>> slots, int start, int hours) {
  if (start < 0 || start + hours > slots.length) return null;
  final keys = <String>{};
  for (var i = start; i < start + hours; i++) {
    if (!slotFree(slots[i])) return null;
    keys.add('${slots[i]['key']}');
  }
  return keys;
}

String _clock(int hour) {
  final h = hour % 24;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12 ${h < 12 ? 'AM' : 'PM'}';
}

String _hrs(int n) => n == 1 ? tr('1 hr') : tr('{0} hrs', [n]);

/// "6 – 8 PM · 2 hrs" for one run, otherwise "3 hrs".
String selectionLabel(List<Map<String, dynamic>> slots, Set<String> selected) {
  final hours = [for (final s in slots) if (selected.contains(s['key'])) slotHour(s)];
  if (hours.isEmpty) return '';
  final count = _hrs(hours.length);
  final contiguous = hours.last - hours.first + 1 == hours.length;
  if (!contiguous) return count;
  final start = _clock(hours.first);
  final end = _clock(hours.last + 1);
  final sameHalf = start.substring(start.length - 2) == end.substring(end.length - 2);
  return '${sameHalf ? start.substring(0, start.length - 3) : start} – $end · $count';
}

/// The ticket after paying, carrying the split the player chose ("4 ways")
/// so its squad card shows the same share the booking screen did.
String confirmationPath(Object id, int split) =>
    '/booking-confirmation/$id${split > 1 ? '?split=$split' : ''}';

/// The line on the sign-in screen when a guest taps Continue to pay:
/// "Sign in to book HAP Sports Trust, today 10–11 AM."
String bookSignInReason(String venue, DateTime day, String selection, DateTime now) {
  final name = venue.trim().isEmpty ? tr('this court') : venue.trim();
  final today = DateTime(now.year, now.month, now.day);
  final diff = DateTime(day.year, day.month, day.day).difference(today).inDays;
  final dayWord = diff == 0
      ? tr('today')
      : diff == 1
          ? tr('tomorrow')
          : trDay(day, now: now);
  final time = selection.split(' · ').first.replaceAll(' – ', '–');
  final when = selection.contains(' – ') ? '$dayWord $time' : dayWord;
  return tr('Sign in to book {0}, {1}.', [name, when]);
}

// ── Widget ──────────────────────────────────────────────────────────────────

/// Turf-striped day timeline: tap hours or press-and-drag to pick a run.
/// Price band above shows off-peak and peak prices; taken hours are hatched.
class SlotTimeline extends StatefulWidget {
  const SlotTimeline({
    super.key,
    required this.slots,
    required this.selected,
    required this.onChanged,
    required this.onTakenTap,
    this.focusHour,
  });

  final List<Map<String, dynamic>> slots;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final ValueChanged<int> onTakenTap;

  /// Brought into view: a full hour the player asked for.
  final int? focusHour;

  @override
  State<SlotTimeline> createState() => _SlotTimelineState();
}

class _SlotTimelineState extends State<SlotTimeline> {
  static const _cell = 58.0;
  final _scroll = ScrollController();
  int? _dragFrom;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(_startIndex));
  }

  @override
  void didUpdateWidget(SlotTimeline old) {
    super.didUpdateWidget(old);
    final newDay = !identical(old.slots, widget.slots);
    // Picked from outside ("Take 8 PM instead"): show it when it is off to the side.
    final picked = !setEquals(old.selected, widget.selected) || old.focusHour != widget.focusHour;
    if (newDay || picked) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(_startIndex, onlyIfHidden: !newDay));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The chosen hour, else the hour asked for, else the first free one.
  int get _startIndex {
    final chosen = _firstSelectedIndex;
    if (chosen != null) return chosen;
    final asked = widget.slots.indexWhere((s) => slotHour(s) == widget.focusHour);
    return asked >= 0 ? asked : widget.slots.indexWhere(slotFree);
  }

  void _scrollTo(int i, {bool onlyIfHidden = false}) {
    if (!mounted || !_scroll.hasClients || i < 0) return;
    final left = i * _cell + 12 - _scroll.offset;
    if (onlyIfHidden && left >= 0 && left + _cell <= _scroll.position.viewportDimension) return;
    _scroll.animateTo(
      (i * _cell - _cell).clamp(0.0, _scroll.position.maxScrollExtent),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    );
  }

  int _indexAt(double dx) => (dx / _cell).floor().clamp(0, widget.slots.length - 1);

  void _tap(int i) {
    final slot = widget.slots[i];
    if (!slotFree(slot)) {
      if (slot['past'] != true) widget.onTakenTap(i);
      return;
    }
    HapticFeedback.selectionClick();
    final next = {...widget.selected};
    final key = '${slot['key']}';
    next.contains(key) ? next.remove(key) : next.add(key);
    widget.onChanged(next);
  }

  void _drag(int to) {
    final from = _dragFrom;
    if (from == null) return;
    final range = dragRange(widget.slots, from, to);
    if (range.isEmpty || setEquals(range, widget.selected)) return;
    HapticFeedback.selectionClick();
    widget.onChanged(range);
  }

  /// "₹400/hr", or "from ₹400/hr" when the courts cost different amounts.
  String _bandPrice(double price) {
    final label = tr('{0}/hr', [rupees(price)]);
    return widget.slots.any((s) => s['varies'] == true) ? tr('from {0}', [label]) : label;
  }

  int? get _firstSelectedIndex {
    final i = widget.slots.indexWhere((s) => widget.selected.contains(s['key']));
    return i < 0 ? null : i;
  }

  @override
  Widget build(BuildContext context) {
    final brand = context.brand.primary;
    final slots = widget.slots;
    // A long run at one price is drawn in chunks of up to 4 hours, each labelled,
    // so the price stays readable wherever the timeline is scrolled.
    final bands = [
      for (final band in priceBands(slots))
        for (var left = band.hours; left > 0; left -= 4)
          PriceBand(band.price, left > 4 ? 4 : left, peak: band.peak),
    ];
    final first = _firstSelectedIndex;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(tr('Pick a time'), style: AppFonts.display(fontSize: 16))),
            if (widget.selected.isNotEmpty)
              Text(
                selectionLabel(slots, widget.selected),
                style: AppFonts.score(fontSize: 14, fontWeight: FontWeight.w900, color: brand),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          tr('Tap more than one hour to play longer.'),
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Price band
                Row(
                  children: [
                    for (final band in bands)
                      Container(
                        width: band.hours * _cell - 2,
                        height: 22,
                        margin: const EdgeInsets.only(right: 2),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: band.peak ? AppColors.warningLight : AppColors.surfaceDim,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (band.peak) const Icon(Icons.bolt_rounded, size: 13, color: Color(0xFFB45309)),
                            Text(
                              band.hours > 1
                                  ? '${band.peak ? '${tr('Peak')} · ' : ''}${_bandPrice(band.price)}'
                                  : rupees(band.price),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: band.peak ? const Color(0xFFB45309) : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                // Pitch cells
                GestureDetector(
                  onTapUp: (d) => _tap(_indexAt(d.localPosition.dx)),
                  onLongPressStart: (d) {
                    final i = _indexAt(d.localPosition.dx);
                    if (!slotFree(slots[i])) return;
                    _dragFrom = i;
                    _drag(i);
                  },
                  onLongPressMoveUpdate: (d) => _drag(_indexAt(d.localPosition.dx)),
                  onLongPressEnd: (_) => _dragFrom = null,
                  child: Row(
                    children: [
                      for (var i = 0; i < slots.length; i++) _cellFor(i, brand),
                    ],
                  ),
                ),
                // Stopwatch ticks every 15 minutes
                SizedBox(
                  width: slots.length * _cell,
                  height: 8,
                  child: const CustomPaint(painter: _TickPainter(_cell)),
                ),
                Row(
                  children: [
                    for (final s in slots)
                      SizedBox(
                        width: _cell,
                        child: Text(
                          _clock(slotHour(s)),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Quick lengths from the first picked hour
        Wrap(
          spacing: 8,
          children: [
            for (final hours in const [1, 2, 3])
              ChoiceChip(
                  label: Text(_hrs(hours)),
                  selected: widget.selected.length == hours && first != null && extendFrom(slots, first, hours) != null,
                  onSelected: first == null || extendFrom(slots, first, hours) == null
                      ? null
                      : (_) {
                          HapticFeedback.selectionClick();
                          widget.onChanged(extendFrom(slots, first, hours)!);
                        },
              ),
          ],
        ),
      ],
    );
  }

  Widget _cellFor(int i, Color brand) {
    final slot = widget.slots[i];
    final key = '${slot['key']}';
    final free = slotFree(slot);
    final picked = widget.selected.contains(key);
    final prevPicked = i > 0 && widget.selected.contains(widget.slots[i - 1]['key']);
    final nextPicked = i < widget.slots.length - 1 && widget.selected.contains(widget.slots[i + 1]['key']);
    final turf = slotHour(slot).isEven ? const Color(0xFFE7F8F0) : const Color(0xFFD6F2E4);
    final label = slot['past'] == true ? tr('Past') : slot['booked'] == true ? tr('Full') : tr('Members');
    final note = '${slot['note'] ?? ''}';

    return Semantics(
      button: free,
      selected: picked,
      onTap: slot['past'] == true ? null : () => _tap(i),
      label: '${_clock(slotHour(slot))}, ${free ? (picked ? tr('selected') : note.isEmpty ? tr('Free') : note) : label}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: _cell,
        height: 76,
        margin: EdgeInsets.symmetric(vertical: picked ? 0 : 4),
        decoration: BoxDecoration(
          color: picked ? brand : (free ? turf : null),
          borderRadius: BorderRadius.horizontal(
            left: Radius.circular(picked && !prevPicked ? 12 : (picked ? 0 : 4)),
            right: Radius.circular(picked && !nextPicked ? 12 : (picked ? 0 : 4)),
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Under the word, so "Full" stays readable.
            if (!free) const Positioned.fill(child: DecoratedBox(decoration: _HatchDecoration())),
            // Handles mark the ends of a run of two or more hours. A single
            // hour shows only the tick: with both handles it read as a pause sign.
            if (picked && !prevPicked && nextPicked) const Positioned(left: 4, child: _Handle()),
            if (picked && !nextPicked && prevPicked) const Positioned(right: 4, child: _Handle()),
            if (!free)
              _fit(label, const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary))
            else if (picked)
              const Icon(Icons.check_rounded, size: 20, color: Colors.white)
            else
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _fit(rupees(slotPrice(slot)), const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF065F46))),
                  if (note.isNotEmpty) _fit(note, const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF065F46))),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// One line inside a narrow cell: longer (Tamil) words shrink instead of wrapping.
Widget _fit(String text, TextStyle style) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1, style: style)),
    );

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 5,
      height: 26,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(3)),
    );
  }
}

/// Grey diagonal hatching over taken or closed hours.
class _HatchDecoration extends Decoration {
  const _HatchDecoration();

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _HatchPainter();
}

class _HatchPainter extends BoxPainter {
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size ?? Size.zero;
    final rect = offset & size;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(4)));
    canvas.drawRect(rect, Paint()..color = const Color(0xFFF1F2F6));
    final line = Paint()
      ..color = const Color(0xFFE0E3EA)
      ..strokeWidth = 4;
    for (double x = -size.height; x < size.width; x += 12) {
      canvas.drawLine(rect.topLeft + Offset(x, size.height), rect.topLeft + Offset(x + size.height, 0), line);
    }
    canvas.restore();
  }
}

class _TickPainter extends CustomPainter {
  const _TickPainter(this.cell);
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFAEB4C2)
      ..strokeWidth = 1;
    for (double x = 0, i = 0; x <= size.width; x += cell / 4, i++) {
      canvas.drawLine(Offset(x, 0), Offset(x, i % 4 == 0 ? size.height : size.height / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_TickPainter oldDelegate) => oldDelegate.cell != cell;
}

/// "You pay ₹300 now; split 4 ways, that's ₹75 each." Says plainly who pays what.
String splitLine(double total, int players) =>
    tr("You pay {0} now. Split {1} ways, that's {2} each.", [rupees(total), players, rupees((total / players).ceilToDouble())]);

/// Booking touch: what each player's share would be. The booker still pays the full amount.
class SquadSplit extends StatelessWidget {
  const SquadSplit({super.key, required this.total, required this.players, required this.onPlayers});

  final double total;
  final int players;
  final ValueChanged<int> onPlayers;

  @override
  Widget build(BuildContext context) {
    final brand = context.brand.primary;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: brand.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.groups_rounded, color: brand),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Sharing the cost?'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                Text(splitLine(total, players), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Fewer players'),
            onPressed: players > 2 ? () => onPlayers(players - 1) : null,
            icon: const Icon(Icons.remove_circle_outline_rounded),
          ),
          Text(
            '$players',
            style: AppFonts.score(fontSize: 15, fontWeight: FontWeight.w900, color: brand),
          ),
          IconButton(
            tooltip: tr('More players'),
            onPressed: players < 22 ? () => onPlayers(players + 1) : null,
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
      ),
    );
  }
}
