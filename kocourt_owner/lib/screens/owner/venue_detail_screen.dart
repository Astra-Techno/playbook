import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'owner_copy.dart';
import 'edit_venue_screen.dart';
import 'venue_access.dart';
import 'spaces_screen.dart';
import 'staff_screen.dart';
import 'venue_earnings_screen.dart';
import 'venue_report_screen.dart';
import 'venue_coaching_screen.dart';
import 'venue_equipment_screen.dart';
import 'release_flags.dart';
import 'venue_listing.dart';
import 'calendar_screen.dart';
import 'court_register_screen.dart';
import '../../widgets/sheets/walkin_sheet.dart';
import 'walk_in_fields.dart';
import 'venue_members_screen.dart';
import 'venue_customers_screen.dart';
import 'block_slots_screen.dart';
import 'pricing_screen.dart';
import 'manage_plans_screen.dart';
import 'cancellation_terms_screen.dart';
import 'daily_ledger_screen.dart';
import 'place_fields.dart';
import 'place_balances_screen.dart';
import 'place_enquiries_screen.dart';
import 'customer_help_screen.dart';
import 'place_month_screen.dart';
import 'place_setup_screen.dart';
import 'service_month_screen.dart';
import 'appointment_fields.dart';
import 'appointment_screens.dart';
import 'visit_fields.dart';
import 'visit_screens.dart';
import 'class_fields.dart';
import 'class_screens.dart';
import '../onboarding/venue_go_live_card.dart';
import 'offers_screen.dart';

class VenueDetailScreen extends StatefulWidget {
  final int courtId;
  final bool openedAsOwner;

  /// 'manager' or 'viewer' when opened from a staff assignment.
  final String? staffRole;
  const VenueDetailScreen({super.key, required this.courtId, this.openedAsOwner = false, this.staffRole});

  @override
  State<VenueDetailScreen> createState() => _VenueDetailScreenState();
}

class _VenueDetailScreenState extends State<VenueDetailScreen> {
  Map<String, dynamic>? _court;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    String? error;
    Map<String, dynamic>? court;
    try {
      final res = await Api().get('/courts/${widget.courtId}');
      final raw = res.data['court'] ?? res.data;
      if (raw is Map) court = Map<String, dynamic>.from(raw);
      if (court == null) error = ot('Venue not found.');
    } catch (caught) {
      error = Api.failureMessage(caught, fallback: ot('Could not load this venue.'));
    }
    if (!mounted) return;
    setState(() {
      _court = court;
      _error = error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: AppLoader.page());
    }
    if (_court == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error ?? ot('Venue not found.'), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () {
                    setState(() => _loading = true);
                    _load();
                  },
                  child: Text(ot('Try again')),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final ownPhoto = photoLink(_court!['image_url']);
    final can = VenueAbilities(owner: widget.openedAsOwner || venueOwnedBy(_court!, context.watch<AuthProvider>().userId), staffRole: widget.staffRole);
    final canManage = can.settings;
    // Halls, farm houses and studios are rented by the session, and wedding services are
    // priced per job: both take enquiries and quotes, with their own calendar and setup.
    final byTheSession = isEnquiryBusiness(_court!['category']);
    // Salons, garages and the like: booked by time from a menu, paid at the shop.
    final appointments = isAppointmentBusiness(_court!['category']);
    // Home services (AC, plumbing, cleaning): booked by arrival window at the customer's address.
    final visits = isVisitBusiness(_court!['category']);
    final byTime = appointments || visits;
    // Tuition, music, dance: batches with seats and a monthly fee.
    final classes = isClassBusiness(_court!['category']);
    final sports = !byTheSession && !byTime && !classes;
    final service = isServiceBusiness(_court!['category']);
    Widget month({bool canAdd = true}) =>
        service ? ServiceMonthScreen(courtId: widget.courtId, canBlock: canAdd) : PlaceMonthScreen(courtId: widget.courtId, canAdd: canAdd);
    final verified = venueIsVerified(_court!['is_verified']);

    return Scaffold(
      backgroundColor: AppColors.surfaceWhite,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 200,
            pinned: true,
            backgroundColor: context.brand.primaryDark,
            foregroundColor: Colors.white,
            flexibleSpace: FlexibleSpaceBar(
              // The business's own photo; until it adds one, the purple of the app with its kind's icon
              // (a stock court photo would be wrong for a salon or a hall).
              background: ownPhoto.isNotEmpty
                  ? CachedNetworkImage(imageUrl: ownPhoto, fit: BoxFit.cover, errorWidget: (_, _, _) => _noPhoto(sports))
                  : _noPhoto(sports),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(_court!['name'] ?? '', style: AppFonts.display(fontSize: 24, fontWeight: FontWeight.w900)),
                      ),
                      if (verified) ...[const SizedBox(width: 8), const Icon(Icons.verified_rounded, size: 20, color: AppColors.primary)],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(AppIcons.mapPin, size: 14, color: AppColors.primary),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(_court!['location'] ?? '', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                      ),
                    ],
                  ),
                  if (sports && rupees(_court!['hourly_rate']).isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Slanted(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: context.brand.primary, borderRadius: BorderRadius.circular(8)),
                        child: Text('${rupees(_court!['hourly_rate'])}${ot('/hr')}', style: AppFonts.display(fontSize: 17, color: Colors.white)),
                      ),
                    ),
                  ],
                  if (can.desk && byTheSession) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _quickAction(AppIcons.calendarDays, ot('Month calendar'), () {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => month()));
                          }),
                        ),
                        if (can.settings) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: _quickAction(Icons.tune, service ? ot('Business setup') : ot('Place setup'), () {
                              Navigator.push(context, MaterialPageRoute(builder: (_) => PlaceSetupScreen(courtId: widget.courtId))).then((_) => _load());
                            }),
                          ),
                        ],
                      ],
                    ),
                  ],
                  if (can.desk && byTime) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _quickAction(AppIcons.calendarDays, visits ? ot('Visits') : ot('Appointments'), () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    visits ? VisitDayScreen(courtId: widget.courtId) : AppointmentDayScreen(courtId: widget.courtId, kind: '${_court!['category']}'),
                              ),
                            );
                          }),
                        ),
                        if (can.settings) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: _quickAction(Icons.list_alt_rounded, ot('Menu'), () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => AppointmentMenuScreen(courtId: widget.courtId, kind: '${_court!['category']}')),
                              ).then((_) => _load());
                            }),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _quickAction(Icons.tune, ot('Business setup'), () {
                              Navigator.push(context, MaterialPageRoute(builder: (_) => PlaceSetupScreen(courtId: widget.courtId))).then((_) => _load());
                            }),
                          ),
                        ],
                      ],
                    ),
                  ],
                  if (can.desk && classes) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _quickAction(Icons.groups_outlined, ot('Batches'), () {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => ClassBatchesScreen(courtId: widget.courtId, canEdit: can.settings)));
                          }),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _quickAction(Icons.currency_rupee, ot('Fees'), () {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => FeesDueScreen(courtId: widget.courtId)));
                          }),
                        ),
                        if (can.settings) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: _quickAction(Icons.tune, ot('Business setup'), () {
                              Navigator.push(context, MaterialPageRoute(builder: (_) => PlaceSetupScreen(courtId: widget.courtId))).then((_) => _load());
                            }),
                          ),
                        ],
                      ],
                    ),
                  ],
                  if (can.desk && sports) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _quickAction(Icons.point_of_sale_rounded, ot('Court register'), () {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => CourtRegisterScreen(courtId: widget.courtId)));
                          }),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _quickAction(AppIcons.calendarDays, ot('Calendar'), () {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => CalendarScreen(courtId: widget.courtId, canAdd: true)));
                          }),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _quickAction(AppIcons.plus, ot('Add booking'), () async {
                            await WalkInSheet.open(context, courtId: widget.courtId, date: bookingDay(DateTime.now()));
                          }),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  // Private or public, what is missing, and Start taking bookings.
                  VenueGoLiveCard(courtId: widget.courtId, isOwner: canManage, onChanged: _load),
                  // The pause switch is for a public venue; it never publishes a private one.
                  if (canManage && (_court!['publication_state'] ?? 'live') == 'live') ...[const SizedBox(height: 16), _bookingSwitch()],
                  // A public venue needs no separate card: the switch says it and the
                  // verification line sits under it. A private venue, or a claim under
                  // review or rejected, keeps its own card, since players can't see it.
                  if (!canManage || !venueIsListed(_court!['claim_status']) || (_court!['publication_state'] ?? 'live') != 'live') ...[
                    const SizedBox(height: 16),
                    _statusCard(
                      ot(venueListingLabel(_court!['claim_status'], publicationState: _court!['publication_state'])),
                      ot(venueVerificationLabel(_court!['is_verified'])),
                      _court!['claim_rejection_reason']?.toString(),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (!can.desk && byTheSession)
                    _menuItem(AppIcons.calendarDays, ot('Month calendar'), service ? ot('Events on each date') : ot('Who has each session'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => month(canAdd: false)));
                    }),
                  if (!can.desk && appointments)
                    _menuItem(AppIcons.calendarDays, ot('Appointments'), ot('Who is booked, and when'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => AppointmentDayScreen(courtId: widget.courtId, canAdd: false)));
                    }),
                  if (!can.desk && visits)
                    _menuItem(AppIcons.calendarDays, ot('Visits'), ot('Who is booked, when and where'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => VisitDayScreen(courtId: widget.courtId, canAdd: false)));
                    }),
                  if (!can.desk && classes)
                    _menuItem(Icons.groups_outlined, ot('Batches'), ot('Batches and their students'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => ClassBatchesScreen(courtId: widget.courtId, canEdit: false)));
                    }),
                  if (!can.desk && sports)
                    _menuItem(AppIcons.calendarDays, ot('Booking calendar'), ot('Day view'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => CalendarScreen(courtId: widget.courtId, canAdd: false)));
                    }),
                  if (byTheSession) ...[
                    _sectionLabel(ot('Bookings')),
                    _menuItem(Icons.forum_outlined, ot('Enquiries'), ot('Reply with a quote, or decline'), () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PlaceEnquiriesScreen(courtId: widget.courtId, canReply: can.desk),
                        ),
                      );
                    }),
                    _menuItem(Icons.account_balance_wallet_outlined, ot('Balances'), ot('What customers still owe, and what was paid at the venue'), () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PlaceBalancesScreen(courtId: widget.courtId, canCollect: can.desk),
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                  ],
                  if (can.desk) ...[
                    if (sports) ...[
                      _sectionLabel(ot('Bookings')),
                      _menuItem(Icons.menu_book_outlined, ot('Today’s ledger'), ot('One line per court and hour, like the paper ledger'), () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => DailyLedgerScreen(courtId: widget.courtId)));
                      }),
                      _menuItem(Icons.block, ot('Block Slots'), ot('Block venue for a period'), () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => BlockSlotsScreen(courtId: widget.courtId)));
                      }),
                      if (releaseFlags.shows('equipment'))
                        _menuItem(Icons.inventory_2_outlined, ot('Equipment'), ot('Rentals, quantity, and deposit'), () {
                          Navigator.push(context, MaterialPageRoute(builder: (_) => VenueEquipmentScreen(courtId: widget.courtId)));
                        }),
                      const SizedBox(height: 16),
                    ],
                    _sectionLabel(sports ? ot('Players') : ot('Customers')),
                    _menuItem(AppIcons.users, ot('Customers'), ot('Customers who booked this venue'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => VenueCustomersScreen(courtId: widget.courtId)));
                    }),
                    _menuItem(Icons.support_agent_outlined, ot('Customer help'), ot('Customers who need help with a booking'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => CustomerHelpScreen(courtId: widget.courtId)));
                    }),
                    if (sports)
                      _menuItem(AppIcons.award, ot('Members'), ot('Active subscribers'), () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => VenueMembersScreen(courtId: widget.courtId, isOwner: can.settings),
                          ),
                        );
                      }),
                    if (releaseFlags.shows('coaching') && sports)
                      _menuItem(Icons.sports, ot('Coach'), ot('Add a class and a coach name'), () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => VenueCoachingScreen(courtId: widget.courtId)));
                      }),
                    if (can.settings) ...[
                      const SizedBox(height: 16),
                      _sectionLabel(ot('Money')),
                      _menuItem(Icons.trending_up, ot('Venue earnings'), ot('Booking prices, with CSV export'), () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => VenueEarningsScreen(courtId: widget.courtId)));
                      }),
                      _menuItem(Icons.insights_outlined, ot('Report'), ot('Prices, collections, and cancellations'), () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => VenueReportScreen(courtId: widget.courtId)));
                      }),
                    ],
                    const SizedBox(height: 16),
                  ],
                  // No photo the business took itself yet: customers pass over listings without one.
                  if (canManage && '${_court!['own_photos'] ?? ''}' == '0') ...[
                    _addPhotosCard(),
                    const SizedBox(height: 16),
                  ],
                  _sectionLabel(ot('Venue settings')),
                  if (canManage)
                    _menuItem(AppIcons.pencil, sports ? ot('Edit Venue') : ot('Edit business'), sports ? ot('Update name, location, rate, photos') : ot('Name, location, phone, starting price, photos'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => EditVenueScreen(courtId: widget.courtId))).then((_) => _load());
                    }),
                  if (!service && !byTime && !classes)
                    _menuItem(AppIcons.layoutGrid, ot('Spaces'), sports ? (canManage ? ot('Manage courts, lanes, rooms') : ot('View courts, lanes, rooms')) : (canManage ? ot('Manage halls and rooms') : ot('View halls and rooms')), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => SpacesScreen(courtId: widget.courtId))).then((_) => _load());
                    }),
                  if (canManage && sports)
                    _menuItem(Icons.celebration_outlined, ot('A hall, a service, a salon or a home service?'), ot('Sessions, quotes, appointments or visits instead of hourly bookings'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => PlaceSetupScreen(courtId: widget.courtId))).then((_) => _load());
                    }),
                  if (canManage && classes)
                    _menuItem(Icons.tune, ot('Business setup'), ot('What you teach, and your batches'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => PlaceSetupScreen(courtId: widget.courtId))).then((_) => _load());
                    }),
                  if (canManage && byTime)
                    _menuItem(
                      Icons.tune,
                      ot('Business setup'),
                      visits ? ot('Visits per window, how far you travel, working hours') : ot('Customers at once, opening hours, closed days'),
                      () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => PlaceSetupScreen(courtId: widget.courtId))).then((_) => _load());
                    }),
                  if (canManage && byTheSession)
                    _menuItem(
                      Icons.tune,
                      service ? ot('Business setup') : ot('Place setup'),
                      service ? ot('Details, events at once, prices, distance, advance and GST') : ot('Sessions, prices, special dates, advance and GST'),
                      () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => PlaceSetupScreen(courtId: widget.courtId))).then((_) => _load());
                      },
                    ),
                  if (can.desk && can.settings) ...[
                    if (sports) ...[
                      _menuItem(Icons.price_change_outlined, ot('Pricing Rules'), ot('Peak, off-peak, weekend rates'), () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => PricingScreen(courtId: widget.courtId)));
                      }),
                      _menuItem(AppIcons.award, ot('Subscription Plans'), ot('Create and manage plans'), () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => ManagePlansScreen(courtId: widget.courtId)));
                      }),
                      _menuItem(Icons.policy_outlined, ot('Cancellation terms'), ot('Refund windows players see for this court'), () {
                        Navigator.push(context, MaterialPageRoute(builder: (_) => CancellationTermsScreen(courtId: widget.courtId)));
                      }),
                    ],
                    _menuItem(AppIcons.users, ot('Staff'), ot('Add a staff account for this venue'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => StaffScreen(courtId: widget.courtId)));
                    }),
                  ],
                  const SizedBox(height: 16),
                  _sectionLabel(ot('PROMOTE')),
                  if (sports && can.settings)
                    _menuItem(Icons.local_offer_outlined, ot('Offers'), ot('Discounts and stamp cards for customers'), () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => OffersScreen(courtId: widget.courtId)));
                    }),
                  _menuItem(Icons.share_outlined, ot('Share Venue'), ot('Share with any app on this phone'), () {
                    final name = _court!['name'] ?? 'Reservd Venue';
                    final location = _court!['location'] ?? '';
                    final rate = _court!['hourly_rate'] ?? '';
                    final text =
                        '$name\n${location.isNotEmpty ? '$location\n' : ''}'
                        '${rate.toString().isNotEmpty && sports ? '\u20B9$rate/hr\n' : ''}'
                        '\nBook now on Reservd!\nhttps://www.kocourt.com/courts/${widget.courtId}';
                    SharePlus.instance.share(ShareParams(text: text));
                  }),
                  const SizedBox(height: 24),
                  if (canManage)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => _deleteCourt(),
                        icon: const Icon(Icons.delete_outline, color: AppColors.error, size: 18),
                        label: Text(ot('Delete Venue'), style: TextStyle(color: AppColors.error)),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: AppColors.error.withValues(alpha: 0.3)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusCard(String listing, String verification, String? rejection) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(listing, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.4)),
          const SizedBox(height: 4),
          Text(verification, style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.4)),
          if (rejection != null && rejection.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(rejection, style: const TextStyle(fontSize: 13, color: AppColors.error, height: 1.4)),
          ],
        ],
      ),
    );
  }

  bool get _listed {
    final value = _court?['accepting_bookings'];
    if (value == null) return true;
    final text = value.toString();
    return text != '0' && text != 'false';
  }

  Future<void> _setListed(bool available) async {
    try {
      await Api().post('/courts/${widget.courtId}/availability', data: {'available': available});
      if (!mounted) return;
      setState(() => _court!['accepting_bookings'] = available ? 1 : 0);
    } catch (error) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(error));
    }
  }

  Widget _quickAction(IconData icon, String label, VoidCallback onTap) {
    return Material(
      color: context.brand.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints.tightFor(height: 88),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 26, color: context.brand.primary),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bookingSwitch() {
    final on = _listed;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ot('Taking bookings'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  on ? ot('Customers can find and book this venue.') : ot('Hidden from customers. Turn on to take bookings again.'),
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.3),
                ),
                const SizedBox(height: 2),
                Text(ot(venueVerificationLabel(_court!['is_verified'])), style: TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.3)),
              ],
            ),
          ),
          Semantics(
            identifier: 'taking_bookings_switch',
            child: Switch(value: on, onChanged: (value) => _setListed(value)),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.isEmpty ? text : text[0].toUpperCase() + text.substring(1).toLowerCase(),
        style: AppFonts.display(fontSize: 16, color: AppColors.textSecondary),
      ),
    );
  }

  Widget _noPhoto(bool sports) => DecoratedBox(
        decoration: BoxDecoration(gradient: context.brand.gradient),
        child: Center(
          child: Icon(sports ? Icons.sports_tennis_rounded : Icons.storefront_outlined, size: 64, color: Colors.white.withValues(alpha: 0.85)),
        ),
      );

  Widget _addPhotosCard() {
    final brand = context.brand;
    return Material(
      color: brand.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => EditVenueScreen(courtId: widget.courtId))).then((_) => _load()),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.add_a_photo_outlined, color: brand.primary, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ot('Add photos of your place'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: brand.primary)),
                    const SizedBox(height: 2),
                    Text(ot('Customers choose places with real photos. Add a cover and a few more.'),
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              Icon(AppIcons.chevronRight, size: 18, color: brand.primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menuItem(IconData icon, String label, String desc, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            MenuIcon(icon),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  Text(desc, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                ],
              ),
            ),
            Icon(AppIcons.chevronRight, size: 18, color: AppColors.textDisabled),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteCourt() async {
    final confirm = await AppConfirmDialog.show(
      context,
      title: ot('Delete venue?'),
      body:
          'This removes the venue. Existing booking records stay until you delete a venue with no upcoming bookings. A venue with an upcoming booking cannot be deleted.',
      confirmLabel: ot('Delete'),
      destructive: true,
      icon: Icons.delete_forever_rounded,
    );
    if (confirm != true) return;
    try {
      await Api().delete('/courts/${widget.courtId}');
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(error, fallback: 'Could not delete this venue.'));
    }
  }
}
