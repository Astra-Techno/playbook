import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'licence_fields.dart';
import 'owner_copy.dart';

/// The licence step of Business setup, for electricians, pest control and health care: where the
/// check stands, and the form to send a licence (or its renewal) with a photo of the certificate.
class LicenceScreen extends StatefulWidget {
  const LicenceScreen({super.key, required this.courtId});
  final int courtId;

  @override
  State<LicenceScreen> createState() => _LicenceScreenState();
}

class _LicenceScreenState extends State<LicenceScreen> {
  Map<String, dynamic>? _licence;
  String? _error;
  bool _busy = false;
  bool _showForm = false;

  final _number = TextEditingController();
  final _holder = TextEditingController();
  final _issuedBy = TextEditingController();
  DateTime? _until;
  bool _noEnd = false;
  Uint8List? _photo;
  String _photoName = 'licence.jpg';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _number.dispose();
    _holder.dispose();
    _issuedBy.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/places/${widget.courtId}/licence');
      if (!mounted) return;
      final data = Map<String, dynamic>.from(res.data as Map);
      setState(() {
        _licence = data;
        _error = null;
        _showForm = licenceFormFirst(data);
        // Start from what was sent last, so a renewal or a fix needs only what changed.
        final last = (data['pending'] ?? data['rejected'] ?? data['approved']) as Map?;
        if (_number.text.isEmpty && last != null) _number.text = '${last['number'] ?? ''}';
        if (_holder.text.isEmpty && last != null) _holder.text = '${last['holder_name'] ?? ''}';
        if (_issuedBy.text.isEmpty) _issuedBy.text = '${last?['issued_by'] ?? (data['doc'] as Map?)?['issued_by'] ?? ''}';
      });
    } catch (e) {
      if (mounted) setState(() => _error = Api.failureMessage(e, fallback: ot('Could not load.')));
    }
  }

  Future<void> _pick(ImageSource source) async {
    try {
      // Big enough to read the small print, small enough to send on a slow connection.
      final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, imageQuality: 85);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _photo = bytes;
        _photoName = file.name.isEmpty ? 'licence.jpg' : file.name;
      });
    } catch (e) {
      if (mounted) context.toastError(ot('Could not open the photo. Try again.'));
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _until ?? DateTime(now.year + 1, now.month, now.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 30),
      helpText: ot('Valid until'),
    );
    if (picked != null && mounted) setState(() => _until = picked);
  }

  Future<void> _send() async {
    final (fields, error) = licenceBody(
      number: _number.text,
      holderName: _holder.text,
      issuedBy: _issuedBy.text,
      validUntil: _until,
      noEndDate: _noEnd,
      hasPhoto: _photo != null,
    );
    if (error != null) {
      context.toastError(ot(error));
      return;
    }
    setState(() => _busy = true);
    try {
      final form = FormData.fromMap({...fields!, 'file': MultipartFile.fromBytes(_photo!, filename: _photoName)});
      final res = await Api().post('/places/${widget.courtId}/licence', data: form);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      context.toastSuccess(ot('Sent. KoCourt checks it within two working days.'));
      setState(() {
        _licence = Map<String, dynamic>.from(res.data as Map)..['cleared'] = _licence?['cleared'];
        _photo = null;
        _showForm = false;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      context.toastError(Api.failureMessage(e, fallback: ot('Could not send. Try again.')));
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(ot('Licence'))),
      body: _error != null
          ? LoadError(message: _error!, onRetry: _load)
          : _licence == null
          ? const AppLoader()
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  _status(),
                  if (_licence!['rejected'] != null) ...[const SizedBox(height: 12), _rejected(_licence!['rejected'] as Map)],
                  for (final key in ['pending', 'approved'])
                    if (_licence![key] != null) ...[const SizedBox(height: 12), _sent(_licence![key] as Map, key)],
                  const SizedBox(height: 16),
                  if (_showForm)
                    _form()
                  else
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _showForm = true),
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(_licence!['pending'] != null ? ot('Send it again') : ot('Send a renewed licence')),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _status() {
    final state = '${_licence!['state']}';
    final good = state == 'approved';
    final waiting = state == 'pending';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: good ? AppColors.secondary.withValues(alpha: 0.08) : (waiting ? AppColors.surface : AppColors.accent.withValues(alpha: 0.14)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            good ? Icons.verified_outlined : (waiting ? Icons.hourglass_top_outlined : Icons.info_outline),
            color: good ? AppColors.secondary : AppColors.accentDark,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(ot(licenceTitle(state)), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(otf(licenceLine(_licence), [licenceUntil(_licence)]), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                if ((_licence!['doc'] as Map?)?['doc'] != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    otf('What to send: {0}', [ot('${(_licence!['doc'] as Map)['doc']}')]),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rejected(Map r) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: AppColors.errorLight, borderRadius: BorderRadius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          ot('Why it was not approved'),
          style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.error),
        ),
        const SizedBox(height: 4),
        Text('${r['reason'] ?? ''}'),
      ],
    ),
  );

  Widget _sent(Map l, String key) {
    final until = untilWords(l['valid_until']);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(key == 'approved' ? Icons.verified_outlined : Icons.schedule_outlined),
        title: Text('${l['number']}', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          [
            '${l['holder_name']}',
            '${l['issued_by']}',
            until == null ? ot('No end date') : otf('Valid until {0}', [until]),
            key == 'approved' ? ot('Checked by KoCourt') : ot('Waiting for review'),
          ].join('\n'),
        ),
        isThreeLine: true,
      ),
    );
  }

  Widget _form() {
    final until = _until == null ? null : untilWords(ymdOf(_until!));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppTextField(controller: _number, label: ot('Licence or registration number'), hint: ot('As on the certificate'), maxLength: 40),
        AppTextField(controller: _holder, label: ot('Name on the certificate'), maxLength: 80),
        AppTextField(controller: _issuedBy, label: ot('Issued by'), maxLength: 120),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _noEnd ? null : _pickDate,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(_noEnd ? ot('No end date') : (until == null ? ot('Valid until') : otf('Valid until {0}', [until]))),
              ),
            ),
          ],
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _noEnd,
          onChanged: (v) => setState(() => _noEnd = v ?? false),
          title: Text(ot('No end date')),
          subtitle: Text(ot('Only if the certificate shows none')),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        const SizedBox(height: 4),
        Text(ot('Photo of the certificate'), style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (_photo != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(_photo!, height: 180, fit: BoxFit.cover, semanticLabel: ot('Photo of the certificate')),
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: Text(ot('Take photo')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(ot('From gallery')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          ot('All of it, in good light, so the number and name can be read. Only KoCourt sees the photo; customers see the number.'),
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _busy ? null : _send, child: Text(_busy ? ot('Sending…') : ot('Send for checking'))),
      ],
    );
  }
}
