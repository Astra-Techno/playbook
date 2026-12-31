import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'owner_copy.dart';
import 'place_fields.dart';
import 'appointment_fields.dart';
import 'visit_fields.dart';
import 'class_fields.dart';
import 'calendar_screen.dart';
import 'place_month_screen.dart';
import 'service_month_screen.dart';
import 'appointment_screens.dart';
import 'visit_screens.dart';
import 'class_screens.dart';
import 'walk_in_fields.dart';
import '../../widgets/sheets/walkin_sheet.dart';

/// How a business takes bookings, from its kind: decides which calendar and which
/// "Add booking" it gets. Only sports venues book by the hour on a court.
String bookingStyleFor(Object? category) {
  if (isServiceBusiness(category)) return 'service'; // caterers, decorators: jobs per day
  if (isSessionPlace(category)) return 'session'; // halls, farm houses: morning / evening / full day
  if (isAppointmentBusiness(category)) return 'appointment'; // salons, garages: by time from a menu
  if (isVisitBusiness(category)) return 'visit'; // home services: an arrival window
  if (isClassBusiness(category)) return 'classes'; // tuition, driving: batches
  return 'hourly';
}

/// That business's own calendar, where its bookings are seen and added.
Widget businessCalendar(int courtId, Object? category, {bool canAdd = true}) => switch (bookingStyleFor(category)) {
      'service' => ServiceMonthScreen(courtId: courtId, canBlock: canAdd),
      'session' => PlaceMonthScreen(courtId: courtId, canAdd: canAdd),
      'appointment' => AppointmentDayScreen(courtId: courtId, canAdd: canAdd, kind: '$category'),
      'visit' => VisitDayScreen(courtId: courtId, canAdd: canAdd),
      'classes' => ClassBatchesScreen(courtId: courtId, canEdit: canAdd),
      _ => CalendarScreen(courtId: courtId, canAdd: canAdd),
    };

/// "Add booking" for one business: the hour sheet for a sports venue; for every other kind,
/// its own calendar, where a booking taken by phone is added on the right date.
/// Returns true when something may have changed.
Future<bool> openAddBooking(BuildContext context, Map<String, dynamic> court) async {
  final courtId = int.tryParse('${court['id']}') ?? 0;
  if (courtId <= 0) return false;
  var category = court['category'];
  if (category == null) {
    try {
      final res = await Api().get('/courts/$courtId');
      final raw = res.data['court'] ?? res.data;
      if (raw is Map) category = raw['category'];
    } catch (_) {/* unknown: the calendar screen loads it itself */}
    if (!context.mounted) return false;
  }
  if (bookingStyleFor(category) == 'hourly') {
    return WalkInSheet.open(context, courtId: courtId, date: bookingDay(DateTime.now()));
  }
  await Navigator.push(context, MaterialPageRoute(builder: (_) => businessCalendar(courtId, category)));
  return true;
}

/// The calendar a notice opens (/venues/:id/calendar): it looks up the business first, so a
/// caterer's or a hall's booking opens their month and a salon's its day, not court hours.
class BusinessCalendarScreen extends StatefulWidget {
  const BusinessCalendarScreen({super.key, required this.courtId});
  final int courtId;

  @override
  State<BusinessCalendarScreen> createState() => _BusinessCalendarScreenState();
}

class _BusinessCalendarScreenState extends State<BusinessCalendarScreen> {
  Object? _category;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/courts/${widget.courtId}');
      final raw = res.data['court'] ?? res.data;
      if (raw is Map) _category = raw['category'];
    } catch (_) {/* show the day calendar, which reports its own errors */}
    if (mounted) setState(() => _loaded = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return Scaffold(appBar: AppBar(title: Text(ot('Calendar'))), body: const Center(child: CircularProgressIndicator()));
    }
    return businessCalendar(widget.courtId, _category);
  }
}
