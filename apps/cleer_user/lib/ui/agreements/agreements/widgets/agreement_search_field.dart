import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'dart:async';

/// Gap 08 — search by description, counterparty name or short code.
class AgreementSearchField extends HookConsumerWidget {
  const AgreementSearchField({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final controller = useTextEditingController(text: ref.read(agreementsViewModelProvider).searchQuery);
    final debounce = useRef<Timer?>(null);
    useEffect(() => () => debounce.value?.cancel(), const []);

    return SizedBox(
      height: 42,
      child: TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      style: context.typo.bodyMedium,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF2F3F2),
        contentPadding: const EdgeInsets.symmetric(vertical: 11),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF030551))),
        hintText: l10n.searchAgreementsHint,
        hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF848784)),
        prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 18),
        prefixIcon: const PhosphorIcon(PhosphorIconsRegular.magnifyingGlass, size: 18, color: Color(0xFF848784)),
        suffixIcon: ValueListenableBuilder(
          valueListenable: controller,
          builder: (_, v, __) => v.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  icon: PhosphorIcon(PhosphorIconsFill.xCircle, size: Dimens.size.s20),
                  onPressed: () {
                    controller.clear();
                    ref.read(agreementsViewModelProvider.notifier).setSearchQuery('');
                  },
                ),
        ),
      ),
      onChanged: (q) {
        debounce.value?.cancel();
        debounce.value = Timer(const Duration(milliseconds: 250),
            () => ref.read(agreementsViewModelProvider.notifier).setSearchQuery(q));
      },
    ),
    );
  }
}
