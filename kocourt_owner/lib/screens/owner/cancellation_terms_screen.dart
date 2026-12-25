import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

class CancellationTermsScreen extends StatefulWidget {
  final int courtId;
  const CancellationTermsScreen({super.key, required this.courtId});

  @override
  State<CancellationTermsScreen> createState() => _CancellationTermsScreenState();
}

class _CancellationTermsScreenState extends State<CancellationTermsScreen> {
  final _full = TextEditingController();
  final _partial = TextEditingController();
  final _partialPercent = TextEditingController();
  final _latePercent = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _full.dispose();
    _partial.dispose();
    _partialPercent.dispose();
    _latePercent.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await Api().get('/courts/${widget.courtId}/cancellation');
      _fill(res.data);
      _error = null;
    } catch (error) {
      _error = error is FormatException ? error.message : Api.failureMessage(error, fallback: 'Could not load cancellation terms.');
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Never falls back to defaults: a reply without the four values is an error, so a failed
  /// load can't pass for "your terms were reset".
  void _fill(Object? data) {
    if (data is! Map || !data.containsKey('full_hours')) {
      throw const FormatException('Could not read the saved cancellation terms. Pull down to try again.');
    }
    _full.text = '${data['full_hours']}';
    _partial.text = '${data['partial_hours']}';
    _partialPercent.text = '${data['partial_percent']}';
    _latePercent.text = '${data['late_percent']}';
  }

  Future<void> _save() async {
    // Saving over terms we never read, or with a blank box, would store 0 and refund everything.
    if (_error != null) {
      context.toastError('Load the saved terms before changing them. Pull down to try again.');
      return;
    }
    final fields = [_full, _partial, _partialPercent, _latePercent];
    if (fields.any((c) => num.tryParse(c.text.trim()) == null)) {
      context.toastError('Fill in all four values. Use 0 for none.');
      return;
    }
    setState(() => _saving = true);
    try {
      final res = await Api().post('/courts/${widget.courtId}/cancellation', data: {
        'full_hours': num.tryParse(_full.text.trim()) ?? 0,
        'partial_hours': num.tryParse(_partial.text.trim()) ?? 0,
        'partial_percent': num.tryParse(_partialPercent.text.trim()) ?? 0,
        'late_percent': num.tryParse(_latePercent.text.trim()) ?? 0,
      });
      if (!mounted) return;
      setState(() => _fill(res.data)); // show what the server stored, not what was typed
      context.toastSuccess('Cancellation terms saved');
    } catch (error) {
      if (!mounted) return;
      context.toastError(error is FormatException ? error.message : Api.failureMessage(error));
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: const Text('Cancellation terms', style: TextStyle(fontWeight: FontWeight.w800))),
      body: _loading
          ? const AppLoader()
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.error)),
                const Text('Customers see these windows when they cancel a booking at this venue.'),
                const SizedBox(height: 16),
                _field(_full, 'Full refund window (hours)', 'Full refund if they cancel at least this many hours before play'),
                _field(_partial, 'Partial refund window (hours)', 'Partial refund if they cancel at least this many hours before play'),
                _field(_partialPercent, 'Partial refund (%)', 'Share of the price refunded inside the partial window'),
                _field(_latePercent, 'Late refund (%)', 'Refunded after the partial window; 0 for none'),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving' : 'Save terms'),
                ),
              ],
            ),
    );
  }

  Widget _field(TextEditingController controller, String label, String help) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(labelText: label, helperText: help, helperMaxLines: 2),
      ),
    );
  }
}
