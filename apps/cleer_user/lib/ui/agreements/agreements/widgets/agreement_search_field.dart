import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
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

    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      style: context.typo.bodyMedium,
      decoration: InputDecoration(
        hintText: l10n.searchAgreementsHint,
        prefixIcon: PhosphorIcon(PhosphorIcons.magnifyingGlass(), size: Dimens.size.s20),
        suffixIcon: ValueListenableBuilder(
          valueListenable: controller,
          builder: (_, v, __) => v.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  icon: PhosphorIcon(PhosphorIcons.xCircle(PhosphorIconsStyle.fill), size: Dimens.size.s20),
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
    );
  }
}
