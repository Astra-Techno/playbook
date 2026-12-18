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

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
      context.toastError(ot('Enter the venue name.'));
      return;
    }
    final rate = double.tryParse(_rateCtrl.text.trim());
    if (rate == null || rate <= 0) {
      context.toastError(ot('Enter the hourly rate as a number, like 500.'));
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
        'type': _type,
        'hourly_rate': _rateCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'image_url': _imageUrl ?? '',
        'open_time': _openTimeCtrl.text.trim(),
        'close_time': _closeTimeCtrl.text.trim(),
        'amenities': _amenities,
        'landmark': _landmarkCtrl.text.trim(),
        'contact_phone': phone,
        'pay_at_venue': _payAtVenue,
      };
      if (isCreate) {
        await Api().post('/courts', data: data);
      } else {
        await Api().put('/courts/${widget.courtId}', data: data);
      }
      if (mounted) {
        context.toastSuccess(isCreate ? ot('Venue added.') : ot('Venue saved.'));
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) context.toastError(Api.failureMessage(error, fallback: ot('Save failed')));
    }
    if (mounted) setState(() => _saving = false);
  }

  bool get _formReady => !_loading && _loadError == null && _canManage;

  bool get _canSave => _formReady && !_saving;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(isCreate ? ot('Add Venue') : ot('Edit Venue'), style: const TextStyle(fontWeight: FontWeight.w800)),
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
                      ot('These photos appear on the player listing. The cover above stays the venue image.'),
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
                  _label(ot('VENUE NAME')),
                  TextField(controller: _nameCtrl, decoration: const InputDecoration(hintText: 'e.g. KO Sports Arena')),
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
                    decoration: InputDecoration(labelText: ot('Phone players can call (optional)'), hintText: '10-digit mobile', prefixText: '+91 '),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _payAtVenue,
                    onChanged: (v) => setState(() => _payAtVenue = v),
                    title: Text(ot('Let players pay at the venue')),
                    subtitle: Text(ot('They book now and pay cash or UPI at the desk. Mark each one collected in the booking.')),
                  ),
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
                  const SizedBox(height: 16),
                  _label(ot('HOURLY RATE (\u20B9)')),
                  TextField(
                    controller: _rateCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                    decoration: const InputDecoration(hintText: 'e.g. 500'),
                  ),
                  const SizedBox(height: 16),
                  _label(ot('DESCRIPTION')),
                  TextField(controller: _descCtrl, maxLines: 3, decoration: InputDecoration(hintText: ot('Facilities, parking, etc.'))),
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
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text.isEmpty ? text : text[0].toUpperCase() + text.substring(1).toLowerCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
  );
}
