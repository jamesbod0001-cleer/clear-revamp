import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// v6 · goods step on Send / Request: marks the item perishable (2h inspection window).
class PerishableToggleTile extends StatelessWidget {
  const PerishableToggleTile({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFE6E8EB))),
        child: Row(children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(color: const Color(0xFFFDF0E1), borderRadius: BorderRadius.circular(10)),
            child: PhosphorIcon(PhosphorIcons.orangeSlice(PhosphorIconsStyle.bold), size: 18, color: const Color(0xFF563105)),
          ),
          const SizedBox(width: 12),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Perishable item', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF1C211C))),
            SizedBox(height: 1),
            Text('Food, cakes, flowers or fresh produce. The buyer gets 2 hours to report a problem instead of 24.',
                style: TextStyle(fontSize: 12, height: 1.35, color: Color(0xFF6D716D))),
          ])),
          const SizedBox(width: 8),
          Switch.adaptive(value: value, onChanged: onChanged, activeTrackColor: const Color(0xFF3B935C)),
        ]),
      ),
    );
  }
}
