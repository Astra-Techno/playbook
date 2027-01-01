import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:dio/dio.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'venue_listing.dart';
import 'location_pick.dart';
import '../../widgets/sheets/location_sheet.dart';
import 'owner_copy.dart';
import 'place_setup_screen.dart';
import 'place_fields.dart';
import 'section_look.dart';

class EditVenueScreen extends StatefulWidget {
  final int? courtId;
  const EditVenueScreen({super.key, this.courtId});

  @override
  State<EditVenueScreen> createState() => _EditVenueScreenState();
}

class _EditVenueScreenState extends State<EditVenueScreen> {
  bool get isCreate => widget.courtId == null;
  bool _loading = false;
  bool _saving = false;

  final _nameCtrl = TextEditingController();
  final _locationCtrl = TextEditingController();
  double? _lat;
  double? _lng;
  final _rateCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _landmarkCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  bool _payAtVenue = false;
  late String _type = isCreate ? '' : 'shuttle';
  // Adding: a sports venue (booked by the hour) or another kind of business, set up
  // next in Business setup. Null until the owner picks.
  bool? _sports;
  // Adding: the chosen category (sector), e.g. sports, venues, beauty. Picking it shows the
  // sub categories in it; picking one of those fills in the rest of the form.
  String? _sector;
  // Main fields stay on top; the rest sits in tabs: photos, more details, facilities.
  int _tab = 0;
  // The saved kind of an existing business (hall, salon, plumber, tuition...); null for sports.
  String? _category;
  // A hall, service, salon, home service or class: no sport, amenities, hourly rate or
  // pay-at-venue switch; those live in Business setup.
  bool get _business => isCreate ? _sports == false : isOtherBusiness(_category);
  // Every kind of business the platform takes (hall, caterer, salon, plumber, tuition...),
  // picked here so Business setup opens on it.
  List<Map<String, dynamic>> _kinds = [];
  Map<String, dynamic>? _kind;
  String? _imageUrl;
  List<Map<String, dynamic>> _photos = [];
  // Once listed, changes to the main details wait for the Reservd team.
  bool _needsApproval = false;
  Map<String, dynamic>? _pending;
  bool _canManage = true;
  String? _loadError;
  final _openTimeCtrl = TextEditingController(text: '06:00');
  final _closeTimeCtrl = TextEditingController(text: '22:00');
  List<String> _amenities = [];

  static const _amenitiesList = ['Parking', 'Floodlights', 'Changing Room', 'Shower', 'Equipment Rental', 'Cafeteria', 'WiFi', 'First Aid'];

  @override
  void initState() {
    super.initState();
    if (!isCreate) _loadCourt();
    _loadKinds();
  }

  Future<void> _loadCourt() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final res = await Api().get('/courts/${widget.courtId}');
      final raw = res.data['court'] ?? res.data;
      if (raw is! Map) {
        _loadError = ot('Venue not found.');
      } else {
        final c = Map<String, dynamic>.from(raw);
        if (!mounted) return;
        final auth = context.read<AuthProvider>();
        _canManage = venueOwnedBy(c, auth.userId);
        if (_canManage) {
          _nameCtrl.text = c['name'] ?? '';
          _locationCtrl.text = c['location'] ?? '';
          _landmarkCtrl.text = '${c['landmark'] ?? ''}';
          _phoneCtrl.text = '${c['contact_phone'] ?? ''}';
          _payAtVenue = '${c['pay_at_venue'] ?? 0}' == '1';
          _lat = double.tryParse('${c['lat']}');
          _lng = double.tryParse('${c['lng']}');
          _rateCtrl.text = '${c['hourly_rate'] ?? ''}';
          _descCtrl.text = c['description'] ?? '';
          _type = c['type'] ?? 'shuttle';
          _category = c['category'] == null ? null : '${c['category']}';
          _imageUrl = c['image_url'];
          _openTimeCtrl.text = _clock(c['open_time']);
          _closeTimeCtrl.text = _clock(c['close_time']);
          if (c['amenities'] is List) _amenities = List<String>.from(c['amenities']);
          _needsApproval = c['changes_need_approval'] == true;
          _pending = c['pending_changes'] is Map ? Map<String, dynamic>.from(c['pending_changes']) : null;
          _showPending();
          await _loadPhotos();
        }
      }
    } catch (error) {
      _loadError = Api.failureMessage(error, fallback: ot('Could not load this venue.'));
    }
    if (mounted) setState(() => _loading = false);
  }

  /// The form shows what the owner asked for while it waits, so a second edit builds on it.
  void _showPending() {
    final changes = _pending?['changes'];
    if (changes is! Map) return;
    if (changes.containsKey('name')) _nameCtrl.text = '${changes['name'] ?? ''}';
    if (changes.containsKey('location')) _locationCtrl.text = '${changes['location'] ?? ''}';
    if (changes.containsKey('landmark')) _landmarkCtrl.text = '${changes['landmark'] ?? ''}';
    if (changes.containsKey('contact_phone')) _phoneCtrl.text = '${changes['contact_phone'] ?? ''}';
    if (changes.containsKey('description')) _descCtrl.text = '${changes['description'] ?? ''}';
    if (changes.containsKey('image_url')) _imageUrl = changes['image_url'] as String?;
    if (changes.containsKey('lat')) _lat = double.tryParse('${changes['lat']}');
    if (changes.containsKey('lng')) _lng = double.tryParse('${changes['lng']}');
  }

  static const _fieldNames = {
    'name': 'Name',
    'location': 'Location',
    'lat': 'Location',
    'lng': 'Location',
    'landmark': 'Landmark',
    'image_url': 'Cover photo',
    'description': 'Description',
    'contact_phone': 'Phone number',
  };

  /// "Waiting for Reservd approval" with what waits, or the rule before anything is sent.
  Widget _approvalNote() {
    final changes = _pending?['changes'] is Map ? Map<String, dynamic>.from(_pending!['changes']) : <String, dynamic>{};
    final photos = _pending?['photos'] is List ? (_pending!['photos'] as List).length : 0;
    final names = <String>{for (final k in changes.keys) ot(_fieldNames[k] ?? k)};
    if (photos > 0) names.add(photos == 1 ? ot('1 new photo') : otf('{0} new photos', [photos]));
    final waiting = names.isNotEmpty;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: waiting ? AppColors.amber.withValues(alpha: 0.16) : AppColors.surfaceDim,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(waiting ? Icons.hourglass_top_rounded : Icons.verified_user_outlined, size: 20, color: waiting ? const Color(0xFFB45309) : AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(waiting ? ot('Waiting for Reservd approval') : ot('Changes are checked by Reservd'),
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
                const SizedBox(height: 2),
                Text(
                  waiting
                      ? '${names.join(', ')}. ${ot('Customers see your old details until then.')}'
                      : ot('Name, location, photos, description and phone number show once the Reservd team approves them. Prices and hours change at once.'),
                  style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _clock(dynamic value) {
    final text = '${value ?? ''}'.trim();
    if (text.length >= 5) return text.substring(0, 5);
    return text.isEmpty ? '06:00' : text;
  }

  Future<void> _loadPhotos() async {
    final res = await Api().get('/court-photos', params: {'court_id': widget.courtId});
    _photos = List<Map<String, dynamic>>.from(
      (res.data['photos'] ?? []).map((photo) => Map<String, dynamic>.from(photo as Map)),
    );
  }

  Future<void> _addGalleryPhoto() async {
    final courtId = widget.courtId;
    if (courtId == null) return;
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (file == null) return;
    try {
      final formData = FormData.fromMap({'image': await MultipartFile.fromFile(file.path)});
      final uploaded = await Api().dio.post('${Api.baseUrl}/upload', data: formData);
      final url = '${uploaded.data['url'] ?? uploaded.data['file_url'] ?? ''}'.trim();
      if (url.isEmpty) throw StateError('Upload did not return a photo url.');
      final added = await Api().post('/court-photos', data: courtPhotoBody(
        courtId: courtId,
        url: url,
        sortOrder: _photos.length,
      ));
      await _loadPhotos();
      if (!mounted) return;
      setState(() {});
      if (added.data is Map && added.data['pending'] == true) {
        context.toastSuccess(ot('Photo added. It shows once Reservd approves it.'));
        _refreshPending();
      }
    } catch (error) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(error, fallback: ot('Could not add this photo.')));
    }
  }

  /// Fetches what waits for approval again, after a photo is added or removed.
  Future<void> _refreshPending() async {
    try {
      final res = await Api().get('/courts/${widget.courtId}');
      final c = res.data is Map ? res.data['court'] : null;
      if (!mounted || c is! Map) return;
      setState(() => _pending = c['pending_changes'] is Map ? Map<String, dynamic>.from(c['pending_changes']) : null);
    } catch (_) {
      // The note catches up on the next visit.
    }
  }

  Future<void> _removeGalleryPhoto(dynamic rawId) async {
    final id = asVenueId(rawId);
    if (id == null) return;
    try {
      await Api().delete('/court-photos/$id');
      await _loadPhotos();
      if (mounted) setState(() {});
      if (_needsApproval) _refreshPending();
    } catch (error) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(error, fallback: ot('Could not remove this photo.')));
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (file == null) return;
    try {
      final formData = FormData.fromMap({'image': await MultipartFile.fromFile(file.path)});
      final res = await Api().dio.post('${Api.baseUrl}/upload', data: formData);
      if (mounted) setState(() => _imageUrl = res.data['url']);
    } catch (error) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(error, fallback: ot('Could not upload this photo.')));
    }
  }

  Future<void> _loadKinds() async {
    try {
      final res = await Api().get('/places/categories');
      final list = (res.data is Map ? res.data['categories'] : null) as List? ?? const [];
      if (!mounted) return;
      setState(() => _kinds = [
            for (final c in list)
              if (c is Map && c['model'] != 'slot' && c['key'] != 'sports' && c['sector'] != null) Map<String, dynamic>.from(c),
          ]);
    } catch (_) {
      // Business setup still asks for the kind after saving.
    }
  }

  String _kindLabel(Map c, [String key = 'label']) =>
      ownerLanguage.value == 'ta' && '${c['${key}_ta'] ?? ''}' != '' ? '${c['${key}_ta']}' : '${c[key] ?? ''}';

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
      context.toastError(ot('Enter the venue name.'));
      return;
    }
    if (isCreate && _sports == null) {
      context.toastError(ot('Choose a category.'));
      return;
    }
    if (isCreate && _sports == true && _type.isEmpty) {
      context.toastError(ot('Choose a sub category.'));
      return;
    }
    // Only a new business picks its sub category here; an existing one keeps the one it has.
    if (isCreate && _business && _kind == null && _kinds.isNotEmpty) {
      context.toastError(ot('Choose a sub category.'));
      return;
    }
    final rate = double.tryParse(_rateCtrl.text.trim());
    if (rate == null || rate <= 0) {
      context.toastError(_business ? ot('Enter your starting price as a number, like 500.') : ot('Enter the hourly rate as a number, like 500.'));
      return;
    }
    if (!locationReady(_locationCtrl.text, _lat, _lng)) {
      context.toastError(ot('Choose a location from search, or use current location.'));
      return;
    }
    final String phone;
    try {
      phone = normalizeIndianMobile(_phoneCtrl.text, required: false);
    } on PhoneFieldError catch (error) {
      context.toastError(error.message);
      return;
    }
    setState(() => _saving = true);
    try {
      final data = {
        'name': _nameCtrl.text.trim(),
        'location': _locationCtrl.text.trim(),
        'lat': _lat,
        'lng': _lng,
        'type': isCreate && _business ? 'other' : _type,
        'hourly_rate': _rateCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'image_url': _imageUrl ?? '',
        'open_time': _openTimeCtrl.text.trim(),
        'close_time': _closeTimeCtrl.text.trim(),
        'amenities': isCreate && _business ? <String>[] : _amenities,
        'landmark': _landmarkCtrl.text.trim(),
        'contact_phone': phone,
        'pay_at_venue': _payAtVenue,
      };
      int? newId;
      var waiting = false;
      if (isCreate) {
        final res = await Api().post('/courts', data: data);
        newId = int.tryParse('${res.data is Map ? res.data['id'] : ''}');
      } else {
        final res = await Api().put('/courts/${widget.courtId}', data: data);
        waiting = res.data is Map && res.data['pending_changes'] is Map;
      }
      if (!mounted) return;
      if (_business && newId != null) {
        // Straight on to what kind of business it is: sessions, quotes, appointments, visits or classes.
        context.toastSuccess(_kind == null ? ot('Saved. Now tell us what kind of business it is.') : ot('Saved. Now add your details and prices, then tap Save.'));
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => PlaceSetupScreen(courtId: newId!, initialCategory: _kind?['key'] as String?)),
        );
        return;
      }
      context.toastSuccess(isCreate
          ? ot('Venue added.')
          : waiting
              ? ot('Saved. Changes to your name, location, photos or details show once Reservd approves them.')
              : ot('Venue saved.'));
      Navigator.pop(context);
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: ot('Save failed')));
    }
    if (mounted) setState(() => _saving = false);
  }

  bool get _formReady => !_loading && _loadError == null && _canManage;

  bool get _canSave => _formReady && !_saving && (!isCreate || _sports != null);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(isCreate ? ot('Add a business') : (_business ? ot('Edit business') : ot('Edit Venue')), style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton(
            onPressed: _canSave ? _save : null,
            child: _saving
                ? const AppSpinner(size: 18)
                : Text(ot('Save'), style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
          ),
        ],
      ),
      bottomNavigationBar: _formReady
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  height: 52,
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _canSave ? _save : null,
                    child: _saving
                        ? const AppSpinner(size: 18, color: Colors.white)
                        : Text(ot('Save'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  ),
                ),
              ),
            )
          : null,
      body: _loading
          ? const AppLoader()
          : _loadError != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_loadError!, textAlign: TextAlign.center),
                      TextButton(onPressed: _loadCourt, child: Text(ot('Try again'))),
                    ],
                  ),
                ))
              : !_canManage
                  ? Center(child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        ot('Only the venue owner can edit this venue.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isCreate && _needsApproval) _approvalNote(),
                  _section(ot('Business type')),
                  ..._typeFields(),
                  const SizedBox(height: 8),
                  if (!isCreate || _sports != null) ...[
                  _label(_business ? ot('BUSINESS NAME') : ot('VENUE NAME')),
                  TextField(controller: _nameCtrl, decoration: InputDecoration(hintText: !_business ? 'e.g. KO Sports Arena' : (isCreate ? _sector : _savedKind?['sector']) == 'venues' ? ot('e.g. Lakshmi Mahal') : ot('Your shop or business name'))),
                  const SizedBox(height: 16),
                  _label(_business ? ot('STARTING PRICE (\u20B9)') : ot('HOURLY RATE (\u20B9)')),
                  if (_business)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        isCreate ? ot('Your lowest price, shown on your listing. You set your full prices in the next step.') : ot('Your lowest price, shown on your listing. Change your full prices in Business setup.'),
                        style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.4),
                      ),
                    ),
                  TextField(
                    controller: _rateCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    decoration: const InputDecoration(hintText: 'e.g. 500'),
                  ),
                  const SizedBox(height: 16),
                  _label(ot('LOCATION')),
                  const SizedBox(height: 8),
                  Material(
                    color: AppColors.surfaceDim,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        final place = await LocationSheet.show(context);
                        if (place == null || !mounted) return;
                        setState(() {
                          _locationCtrl.text = place.label;
                          _lat = place.lat;
                          _lng = place.lng;
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                        child: Row(
                          children: [
                            const Icon(Icons.place_outlined, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _locationCtrl.text.trim().isEmpty
                                        ? ot('Search an area or use current location')
                                        : _locationCtrl.text.trim(),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: locationReady(_locationCtrl.text, _lat, _lng) ? AppColors.textPrimary : AppColors.textSecondary,
                                    ),
                                  ),
                                  if (!locationReady(_locationCtrl.text, _lat, _lng))
                                    Text(
                                      ot('Select a search result or current location'),
                                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                    ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  _tabBar(),
                  const SizedBox(height: 16),
                  if (_tab == 0) ...[
                  GestureDetector(
                    onTap: _pickImage,
                    child: Container(
                      height: 180,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceDim,
                        borderRadius: BorderRadius.circular(16),
                        image: _imageUrl != null ? DecorationImage(image: NetworkImage(_imageUrl!), fit: BoxFit.cover) : null,
                      ),
                      child: _imageUrl == null
                          ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(AppIcons.camera, size: 32, color: AppColors.textMuted),
                              const SizedBox(height: 8),
                              Text(ot('Tap to add photo'), style: TextStyle(color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                            ])
                          : null,
                    ),
                  ),
                  if (!isCreate) ...[
                    const SizedBox(height: 16),
                    _label(ot('GALLERY')),
                    const SizedBox(height: 4),
                    Text(
                      ot('These photos appear on your listing. The cover above stays the venue image.'),
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.4),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 88,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          ..._photos.map((photo) {
                            final url = '${photo['url'] ?? ''}';
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.network(url, width: 88, height: 88, fit: BoxFit.cover),
                                  ),
                                  if (photo['pending'] == true)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: 0,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(vertical: 3),
                                        decoration: const BoxDecoration(
                                          color: AppColors.amber,
                                          borderRadius: BorderRadius.vertical(bottom: Radius.circular(12)),
                                        ),
                                        child: Text(ot('Waiting'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary)),
                                      ),
                                    ),
                                  Positioned(
                                    top: 2,
                                    right: 2,
                                    child: IconButton(
                                      onPressed: () => _removeGalleryPhoto(photo['id']),
                                      icon: const Icon(Icons.close, size: 16, color: Colors.white),
                                      style: IconButton.styleFrom(backgroundColor: Colors.black54, minimumSize: const Size(28, 28)),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          OutlinedButton(
                            onPressed: _addGalleryPhoto,
                            child: Text(ot('Add')),
                          ),
                        ],
                      ),
                    ),
                  ],
                  ],
                  if (_tab == 1) ...[
                  _label(ot('DESCRIPTION')),
                  TextField(controller: _descCtrl, maxLines: 3, decoration: InputDecoration(hintText: _business ? ot('What you offer, and anything customers should know') : ot('Facilities, parking, etc.'))),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _landmarkCtrl,
                    decoration: InputDecoration(labelText: ot('Landmark (optional)'), hintText: ot('Near the bus stand, opposite the petrol bunk')),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    inputFormatters: const [IndianMobileFormatter()],
                    decoration: InputDecoration(labelText: ot('Phone customers can call (optional)'), hintText: '10-digit mobile', prefixText: '+91 '),
                  ),
                  ],
                  if (_tab == 2 && !_business) ...[
                  if (!_business) SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _payAtVenue,
                    onChanged: (v) => setState(() => _payAtVenue = v),
                    title: Text(ot('Let customers pay at the venue')),
                    subtitle: Text(ot('They book now and pay cash or UPI at the desk. Mark each one collected in the booking.')),
                  ),
                  if (!_business) ...[
                  const SizedBox(height: 16),
                  _label(ot('AMENITIES')),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8, runSpacing: 8,
                    children: _amenitiesList.map((a) {
                      final sel = _amenities.contains(a);
                      return GestureDetector(
                        onTap: () => setState(() => sel ? _amenities.remove(a) : _amenities.add(a)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: sel ? AppColors.primary.withValues(alpha: 0.1) : AppColors.surfaceDim,
                            borderRadius: BorderRadius.circular(20),
                            border: sel ? Border.all(color: AppColors.primary.withValues(alpha: 0.3)) : null,
                          ),
                          child: Text(ot(a), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: sel ? AppColors.primary : AppColors.textSecondary)),
                        ),
                      );
                    }).toList(),
                  ),
                  ],
                  ],
                  ],
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  /// Categories in the order the server lists them, sports first. Without the list (offline),
  /// just sports or another business; Business setup then asks for the kind.
  List<MapEntry<String, String>> get _sectors {
    final out = <String, String>{'sports': ot('Sports venue')};
    for (final c in _kinds) {
      out.putIfAbsent('${c['sector']}', () => _kindLabel(c, 'sector_label'));
    }
    if (_kinds.isEmpty) out['other'] = ot('Another business');
    return out.entries.toList();
  }

  void _pickSector(String? sector) => setState(() {
        _sector = sector;
        _sports = sector == null ? null : sector == 'sports';
        _kind = null;
        _type = '';
      });

  Map<String, dynamic>? get _savedKind {
    for (final c in _kinds) {
      if (c['key'] == _category) return c;
    }
    return null;
  }

  Widget _dropdown<T>({Key? key, required String label, required T? value, required List<DropdownMenuItem<T>> items, ValueChanged<T?>? onChanged, String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<T>(
          key: key,
          initialValue: value,
          isExpanded: true,
          itemHeight: 56,
          menuMaxHeight: 460,
          borderRadius: BorderRadius.circular(14),
          items: items,
          onChanged: onChanged,
          hint: hint == null ? null : Text(hint),
          decoration: InputDecoration(labelText: label),
        ),
      );

  Widget _fixed(String label, String value, String section, {IconData? icon}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, enabled: false),
          child: SectionOption(section: section, label: value, icon: icon),
        ),
      );

  List<DropdownMenuItem<String>> get _sportItems => [
        for (final c in sportCategories.where((c) => c.id != 'All'))
          DropdownMenuItem(
            value: c.id,
            child: SectionOption(section: 'sports', label: ot(c.label), icon: c.icon),
          ),
      ];

  /// Category, then sub category. A business already set up shows its kind; it is changed in Business setup.
  List<Widget> _typeFields() {
    if (!isCreate) {
      if (!_business) {
        return [
          _fixed(ot('Category'), ot('Sports venue'), 'sports'),
          _dropdown<String>(
            label: ot('Sub category'),
            value: _sportItems.any((i) => i.value == _type) ? _type : null,
            items: _sportItems,
            // A listed venue keeps its sport: only the Reservd team changes it.
            onChanged: _needsApproval ? null : (v) => setState(() => _type = v ?? _type),
          ),
        ];
      }
      final kind = _savedKind;
      return [
        _fixed(ot('Category'), kind == null ? ot('Another business') : _kindLabel(kind, 'sector_label'), '${kind?['sector'] ?? ''}'),
        _fixed(ot('Sub category'), kind == null ? _category ?? '' : _kindLabel(kind), '${kind?['sector'] ?? ''}', icon: kind == null ? null : kindIcon(kind['icon'], '${kind['sector']}')),
        Text(ot('Your business type is set. To change it, contact the Reservd team.'), style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
      ];
    }
    final subKinds = [for (final c in _kinds) if ('${c['sector']}' == _sector) c];
    return [
      _dropdown<String>(
        key: ValueKey('sector'),
        label: ot('Category'),
        hint: ot('Choose a category'),
        value: _sector,
        items: [for (final e in _sectors) DropdownMenuItem(value: e.key, child: SectionOption(section: e.key, label: e.value))],
        onChanged: _pickSector,
      ),
      if (_sector == 'sports')
        _dropdown<String>(
          key: ValueKey('sub-sports'),
          label: ot('Sub category'),
          hint: ot('Choose a sub category'),
          value: _type.isEmpty ? null : _type,
          items: _sportItems,
          onChanged: (v) => setState(() => _type = v ?? ''),
        )
      else if (subKinds.isNotEmpty)
        _dropdown<String>(
          key: ValueKey('sub-$_sector'),
          label: ot('Sub category'),
          hint: ot('Choose a sub category'),
          value: _kind?['key'] as String?,
          items: [for (final c in subKinds) DropdownMenuItem(value: '${c['key']}', child: SectionOption(section: '${c['sector']}', label: _kindLabel(c), icon: kindIcon(c['icon'], '${c['sector']}')))],
          onChanged: (v) => setState(() => _kind = subKinds.firstWhere((c) => '${c['key']}' == v)),
        ),
    ];
  }

  Widget _tabBar() {
    final tabs = [ot('Photos'), ot('More details'), if (!_business) ot('Facilities')];
    if (_tab >= tabs.length) _tab = 0;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.surfaceDim, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (var i = 0; i < tabs.length; i++)
            Expanded(
              child: Material(
                color: _tab == i ? AppColors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _tab = i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      tabs[i],
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _tab == i ? Colors.white : AppColors.textSecondary),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _section(String text) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 12),
        child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
      );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text.isEmpty ? text : text[0].toUpperCase() + text.substring(1).toLowerCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
  );
}
