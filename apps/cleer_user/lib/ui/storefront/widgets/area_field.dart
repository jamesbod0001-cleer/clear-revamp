import 'package:cleer/ui/storefront/widgets/ng_places.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// The map point of the place typed in an area box, when it is one we know ("Ikeja", "Lekki, Lagos").
/// Sent with the area so the shop is placed on the map; the server works it out too when this is null.
({double latitude, double longitude})? pointOfArea(String text) {
  final place = placeNamed(text.split(',').first);
  return place == null ? null : (latitude: place.latitude, longitude: place.longitude);
}

/// A city or area box that suggests known places as the seller types. Any text is allowed; picking a suggestion
/// fills the box with "Ikeja, Lagos".
class AreaField extends HookWidget {
  const AreaField({super.key, required this.controller, required this.label, this.helper});
  final TextEditingController controller;
  final String label;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    useListenable(controller);
    final focus = useFocusNode();
    useListenable(focus);
    final typed = controller.text.trim();
    // Suggestions while typing, until the box holds exactly one of them.
    final hits = !focus.hasFocus || typed.isEmpty ? const <NgPlace>[] : searchPlaces(typed.split(',').first).take(6).toList();
    final settled = hits.any((p) => p.label.toLowerCase() == typed.toLowerCase());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      TextField(
        controller: controller,
        focusNode: focus,
        maxLength: 60,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2, counterText: ''),
      ),
      if (hits.isNotEmpty && !settled)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in hits)
              ActionChip(
                key: ValueKey('area-${p.name}'),
                label: Text(p.label),
                backgroundColor: AppColors.brandTint,
                side: BorderSide.none,
                onPressed: () {
                  controller.text = p.label;
                  controller.selection = TextSelection.collapsed(offset: p.label.length);
                },
              ),
          ]),
        ),
    ]);
  }
}
