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
  String _type = 'shuttle';
  // Adding: a sports venue (booked by the hour) or another kind of business, set up
  // next in Business setup. Null until the owner picks.
  bool? _sports;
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
    if (isCreate) _loadKinds();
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
          await _loadPhotos();
        }
      }
    } catch (error) {
      _loadError = Api.failureMessage(error, fallback: ot('Could not load this venue.'));
    }
    if (mounted) setState(() => _loading = false);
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
      await Api().post('/court-photos', data: courtPhotoBody(
        courtId: courtId,
        url: url,
        sortOrder: _photos.length,
      ));
      await _loadPhotos();
      if (mounted) setState(() {});
    } catch (error) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(error, fallback: ot('Could not add this photo.')));
    }
  }

  Future<void> _removeGalleryPhoto(dynamic rawId) async {
    final id = asVenueId(rawId);
    if (id == null) return;
    try {
      await Api().delete('/court-photos/$id');
      await _loadPhotos();
      if (mounted) setState(() {});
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
              if (c is Map && c['model'] != 'slot' && c['key'] != 'sports') Map<String, dynamic>.from(c),
          ]);
    } catch (_) {
      // Business setup still asks for the kind after saving.
    }
  }

  String _kindLabel(Map c, [String key = 'label']) =>
      ownerLanguage.value == 'ta' && '${c['${key}_ta'] ?? ''}' != '' ? '${c['${key}_ta']}' : '${c[key] ?? ''}';

  Future<void> _pickKind() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _KindSheet(kinds: _kinds, label: _kindLabel, selected: _kind?['key']),
    );
    if (picked != null && mounted) setState(() => _kind = picked);
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
      context.toastError(ot('Enter the venue name.'));
      return;
    }
    if (isCreate && _sports == null) {
      context.toastError(ot('Choose a sports venue or another business.'));
      return;
    }
    if (_business && _kind == null && _kinds.isNotEmpty) {
      context.toastError(ot('Choose the type of business.'));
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
      if (isCreate) {
        final res = await Api().post('/courts', data: data);
        newId = int.tryParse('${res.data is Map ? res.data['id'] : ''}');
      } else {
        await Api().put('/courts/${widget.courtId}', data: data);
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
      context.toastSuccess(isCreate ? ot('Venue added.') : ot('Venue saved.'));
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
                  if (isCreate) ...[
                    _label(ot('WHAT DO YOU RUN?')),
                    _kindCard(
                      true,
                      Icons.sports_soccer_outlined,
                      ot('A sports venue'),
                      ot('Courts, turfs, pools, nets. Players book by the hour.'),
                    ),
                    const SizedBox(height: 10),
                    _kindCard(
                      false,
                      Icons.storefront_outlined,
                      ot('Another business'),
                      ot('Hall, wedding service, salon, garage, home service, classes and more.'),
                    ),
                    if (_business && _kinds.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _label(ot('TYPE OF BUSINESS')),
                      Material(
                        color: AppColors.surfaceDim,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: _pickKind,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            child: Row(
                              children: [
                                Icon(Icons.category_outlined, color: _kind == null ? AppColors.textSecondary : AppColors.primary),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _kind == null ? ot('Choose: hall, caterer, salon, plumber, tuition...') : _kindLabel(_kind!),
                                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _kind == null ? AppColors.textSecondary : AppColors.textPrimary),
                                      ),
                                      if (_kind != null)
                                        Text(_kindLabel(_kind!, 'sector_label'), style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                  ],
                  if (!isCreate || _sports != null) ...[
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
                  const SizedBox(height: 20),
                  _label(_business ? ot('BUSINESS NAME') : ot('VENUE NAME')),
                  TextField(controller: _nameCtrl, decoration: InputDecoration(hintText: _business ? ot('e.g. Lakshmi Mahal') : 'e.g. KO Sports Arena')),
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
                  if (!_business) SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _payAtVenue,
                    onChanged: (v) => setState(() => _payAtVenue = v),
                    title: Text(ot('Let customers pay at the venue')),
                    subtitle: Text(ot('They book now and pay cash or UPI at the desk. Mark each one collected in the booking.')),
                  ),
                  if (!_business) ...[
                  const SizedBox(height: 16),
                  _label(ot('SPORT TYPE')),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8, runSpacing: 8,
                    children: sportCategories.where((c) => c.id != 'All').map((c) {
                      final sel = _type == c.id;
                      return GestureDetector(
                        onTap: () => setState(() => _type = c.id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: sel ? AppColors.primary : AppColors.surfaceDim,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(c.icon, size: 14, color: sel ? Colors.white : AppColors.textSecondary),
                              const SizedBox(width: 6),
                              Text(ot(c.label), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: sel ? Colors.white : AppColors.textSecondary)),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  ],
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
                  _label(ot('DESCRIPTION')),
                  TextField(controller: _descCtrl, maxLines: 3, decoration: InputDecoration(hintText: _business ? ot('What you offer, and anything customers should know') : ot('Facilities, parking, etc.'))),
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
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _kindCard(bool sports, IconData icon, String title, String subtitle) {
    final sel = _sports == sports;
    return Material(
      color: sel ? AppColors.primary.withValues(alpha: 0.08) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: sel ? AppColors.primary : AppColors.border, width: sel ? 1.6 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _sports = sports),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: sel ? AppColors.primary : AppColors.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.35)),
                  ],
                ),
              ),
              Icon(sel ? Icons.radio_button_checked : Icons.radio_button_off, color: sel ? AppColors.primary : AppColors.textDisabled),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text.isEmpty ? text : text[0].toUpperCase() + text.substring(1).toLowerCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
  );
}

/// Every kind of business, grouped as the customer app's sections are, with a search box.
class _KindSheet extends StatefulWidget {
  final List<Map<String, dynamic>> kinds;
  final String Function(Map c, [String key]) label;
  final Object? selected;
  const _KindSheet({required this.kinds, required this.label, this.selected});

  @override
  State<_KindSheet> createState() => _KindSheetState();
}

class _KindSheetState extends State<_KindSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final c in widget.kinds) {
      final hay = '${c['label']} ${c['label_ta'] ?? ''} ${c['sector_label']}'.toLowerCase();
      if (q.isNotEmpty && !hay.contains(q)) continue;
      groups.putIfAbsent(widget.label(c, 'sector_label'), () => []).add(c);
    }
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ot('What kind of business is it?'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                TextField(
                  autofocus: false,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: ot('Search, like salon or caterer')),
                ),
              ],
            ),
          ),
          Expanded(
            child: groups.isEmpty
                ? Center(child: Text(ot('Nothing matches. Try another word.'), style: TextStyle(color: AppColors.textSecondary)))
                : ListView(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    children: [
                      for (final g in groups.entries) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 14, bottom: 8),
                          child: Text(g.key, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final c in g.value)
                              ChoiceChip(
                                label: Text(widget.label(c)),
                                selected: widget.selected == c['key'],
                                onSelected: (_) => Navigator.pop(context, c),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
