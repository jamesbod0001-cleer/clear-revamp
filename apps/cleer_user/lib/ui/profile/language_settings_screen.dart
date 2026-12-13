import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/accessibility/reading_settings.dart';
import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Profile → Language (Edge-Language): the app's language, reading important screens aloud and bigger text and
/// buttons. Nothing changes until Save, so trying a choice is safe.
class LanguageSettingsScreen extends HookConsumerWidget {
  const LanguageSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(readingSettingsProvider);
    final lang = useState<String?>(ref.read(appLanguageProvider)?.languageCode);
    final reading = useState(saved);
    return FlowPage(
      title: tr.xtraLangTitle,
      listenText: tr.xtraLangListen,
      showLanguage: false,
      primaryLabel: tr.xtraLangSave,
      primaryKey: const Key('lang-save'),
      onPrimary: () async {
        final messenger = ScaffoldMessenger.of(context);
        final nav = Navigator.of(context);
        await ref.read(readingSettingsProvider.notifier).save(reading.value);
        if (lang.value != ref.read(appLanguageProvider)?.languageCode) await ref.read(appLanguageProvider.notifier).choose(lang.value);
        messenger.showSnackBar(SnackBar(content: Text(tr.xtraLangSaved)));
        if (nav.canPop()) nav.pop();
      },
      children: [
        FlowLabel(tr.xtraLangHeading),
        KitOptionTile(
          key: const Key('lang-phone'),
          icon: PhosphorIconsRegular.deviceMobile,
          title: tr.languagePhone,
          selected: lang.value == null,
          onTap: () => lang.value = null,
        ),
        for (final (code, name) in appLanguages) ...[
          const Gap(8),
          KitOptionTile(
            key: Key('lang-$code'),
            icon: PhosphorIconsRegular.translate,
            title: name,
            selected: lang.value == code,
            onTap: () => lang.value = code,
          ),
        ],
        const Gap(8),
        Text(tr.languageBetaNote, style: context.typo.bodySmall),
        const Gap(18),
        KitCard(
          child: Column(children: [
            KitSwitchRow(
              key: const Key('read-aloud'),
              title: tr.xtraReadAloud,
              subtitle: tr.xtraReadAloudSub,
              value: reading.value.readAloud,
              onChanged: (v) => reading.value = reading.value.copyWith(readAloud: v),
            ),
            const Divider(height: 20),
            KitSwitchRow(
              key: const Key('big-text'),
              title: tr.xtraBigText,
              subtitle: tr.xtraBigTextSub,
              value: reading.value.bigText,
              onChanged: (v) => reading.value = reading.value.copyWith(bigText: v),
            ),
          ]),
        ),
        const Gap(12),
        KitNote(icon: PhosphorIconsRegular.speakerHigh, text: tr.xtraLangListenNote),
      ],
    );
  }
}
