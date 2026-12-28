import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme.dart';

/// Digit OTP boxes. Controllers and focus nodes must match [length].
/// Spreads what landed in box [index] across the boxes: a pasted or
/// autofilled code, or a second digit typed before the focus moved on.
/// Returns the new box values and the box to focus next.
({List<String> boxes, int focus}) otpSpread(List<String> boxes, int index, String typed, int count) {
  final out = [...boxes];
  final digits = typed.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) {
    out[index] = '';
    return (boxes: out, focus: index > 0 ? index - 1 : 0);
  }
  var at = index;
  for (final d in digits.split('')) {
    if (at >= count) break;
    out[at] = d;
    at++;
  }
  return (boxes: out, focus: at >= count ? count - 1 : at);
}

class AppOtpRow extends StatelessWidget {
  final List<TextEditingController> controllers;
  final List<FocusNode> focusNodes;
  final int length;
  final ValueChanged<String>? onCompleted;

  const AppOtpRow({
    super.key,
    required this.controllers,
    required this.focusNodes,
    this.length = 4,
    this.onCompleted,
  }) : assert(controllers.length == focusNodes.length);

  String get code => controllers.map((c) => c.text).join();

  @override
  Widget build(BuildContext context) {
    final brand = context.brand;
    final count = length.clamp(1, controllers.length);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(count, (i) {
        return SizedBox(
          width: 56,
          height: 64,
          child: TextField(
            controller: controllers[i],
            focusNode: focusNodes[i],
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            // The keyboard offers the code from the SMS (iOS and Android); it lands in the
            // first box and is spread across the rest.
            autofillHints: i == 0 ? const [AutofillHints.oneTimeCode] : null,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: brand.ink,
            ),
            // More than one digit is allowed in, then spread across the
            // boxes: a pasted code, or fast typing before the focus moves.
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(count),
            ],
            decoration: InputDecoration(
              filled: true,
              fillColor: AppColors.surfaceWhite,
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: brand.primary, width: 2),
              ),
              counterText: '',
            ),
            onChanged: (v) {
              // "12" in one box: the old digit plus a fast second one. Spread it.
              final before = [for (var k = 0; k < count; k++) controllers[k].text];
              final next = otpSpread(before, i, v, count);
              for (var k = 0; k < count; k++) {
                if (controllers[k].text != next.boxes[k]) {
                  controllers[k].value = TextEditingValue(
                    text: next.boxes[k],
                    selection: TextSelection.collapsed(offset: next.boxes[k].length),
                  );
                }
              }
              focusNodes[next.focus].requestFocus();
              final joined = next.boxes.join();
              if (joined.length == count) onCompleted?.call(joined);
            },
          ),
        );
      }),
    );
  }
}
