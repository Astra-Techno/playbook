import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';

import '../../core/lang.dart';

/// "Tell us what you need": a sentence such as "haircut and shave tomorrow evening" goes to the booking
/// assistant (POST /places/:id/assist), and the page fills in what it understood from the place's real
/// free times. Nothing is booked here; the customer still confirms on the usual sheet.
class AskBox extends StatefulWidget {
  const AskBox({super.key, required this.placeId, required this.hint, required this.onReply});
  final int placeId;
  final String hint;
  final Future<void> Function(Map<String, dynamic> reply) onReply;

  @override
  State<AskBox> createState() => _AskBoxState();
}

class _AskBoxState extends State<AskBox> {
  final _text = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final res = await Api().post('/places/${widget.placeId}/assist', data: {'text': text});
      if (!mounted) return;
      if (res.data is Map) await widget.onReply(Map<String, dynamic>.from(res.data as Map));
    } catch (e) {
      if (mounted) context.toastError(Api.failureMessage(e, fallback: tr('Could not read that. Please pick below.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _text,
      textInputAction: TextInputAction.send,
      onSubmitted: (_) => _send(),
      maxLength: 300,
      minLines: 1,
      maxLines: 3,
      decoration: InputDecoration(
        counterText: '',
        labelText: tr('Tell us what you need'),
        hintText: widget.hint,
        prefixIcon: const Icon(Icons.auto_awesome_rounded),
        suffixIcon: _busy
            ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
            : IconButton(tooltip: tr('Fill it in'), icon: const Icon(Icons.arrow_forward_rounded), onPressed: _send),
      ),
    );
  }
}
