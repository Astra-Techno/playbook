import 'package:flutter/material.dart';

import '../core/player_copy.dart';
import '../core/theme.dart';

/// "English | தமிழ்": each language in its own words, so anyone can find theirs.
class PlayerLanguageSwitch extends StatelessWidget {
  const PlayerLanguageSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final brand = context.brand.primary;
    return ValueListenableBuilder<String>(
      valueListenable: playerLanguage,
      builder: (context, chosen, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (code, name) in const [('en', 'English'), ('ta', 'தமிழ்')])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                label: Text(name),
                selected: chosen == code,
                showCheckmark: false,
                selectedColor: brand,
                backgroundColor: Colors.white,
                side: BorderSide(color: chosen == code ? brand : AppColors.border),
                shape: const StadiumBorder(),
                labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: chosen == code ? Colors.white : AppColors.textPrimary),
                onSelected: (_) => choosePlayerLanguage(code),
              ),
            ),
        ],
      ),
    );
  }
}
