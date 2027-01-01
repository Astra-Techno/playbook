import 'package:flutter/material.dart';
import 'package:kocourt_shared/kocourt_shared.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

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

  /// Voice: the phone's own speech recognition, in Tamil or English as the app is set. What is heard goes
  /// into the box and is sent as if typed. The microphone is asked for only on the first tap.
  final _speech = SpeechToText();
  bool _listening = false;

  @override
  void dispose() {
    if (_listening) _speech.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _listen() async {
    if (_listening) return _speech.stop();
    final ready = await askInTurn(() => _speech.initialize(
          onStatus: (s) {
            if (!mounted) return;
            if (s == SpeechToText.doneStatus || s == SpeechToText.notListeningStatus) {
              if (_listening) setState(() => _listening = false);
            }
          },
          onError: (e) {
            if (!mounted) return;
            setState(() => _listening = false);
            if (e.errorMsg.contains('permission')) context.toastError(tr('Allow the microphone to speak, or type instead.'));
          },
        ));
    if (!mounted) return;
    if (!ready) return context.toastError(tr('Allow the microphone to speak, or type instead.'));
    setState(() => _listening = true);
    await _speech.listen(
      listenOptions: SpeechListenOptions(
        localeId: inTamil ? 'ta_IN' : 'en_IN',
        partialResults: true,
        cancelOnError: true,
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 3),
      ),
      onResult: (SpeechRecognitionResult r) {
        if (!mounted) return;
        _text.text = r.recognizedWords;
        if (r.finalResult) {
          setState(() => _listening = false);
          if (r.recognizedWords.trim().isNotEmpty) _send();
        }
      },
    );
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
        hintText: _listening ? tr('Listening…') : widget.hint,
        prefixIcon: const Icon(Icons.auto_awesome_rounded),
        suffixIcon: _busy
            ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: _listening ? tr('Stop listening') : tr('Speak'),
                    isSelected: _listening,
                    style: _listening ? IconButton.styleFrom(backgroundColor: AppColors.amber, foregroundColor: AppColors.primary) : null,
                    icon: const Icon(Icons.mic_none_rounded),
                    selectedIcon: const Icon(Icons.mic_rounded),
                    onPressed: _listen,
                  ),
                  IconButton(tooltip: tr('Fill it in'), icon: const Icon(Icons.arrow_forward_rounded), onPressed: _send),
                ],
              ),
      ),
    );
  }
}
