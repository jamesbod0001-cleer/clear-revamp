import 'package:cleer/ui/common/voice_reply.dart';
import 'package:cleer/ui/core/accessibility/reading_settings.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer/ui/core/localization/app_language.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The page shape the "Cleer app flows" design uses for its newer screens: a back button and a short title,
/// "Listen" and "Pidgin" on the right, the content, and the main button pinned to the bottom.
///
/// [listenText] is what "Listen" reads out. Leave it null where a page has nothing worth reading aloud; the
/// chip is then left out. The language chip swaps between Pidgin and English for the whole app, the same
/// choice as Profile → Language.
class FlowPage extends ConsumerWidget {
  const FlowPage({
    super.key,
    required this.title,
    required this.children,
    this.listenText,
    this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
    this.primaryKey,
    this.showLanguage = true,
    this.onBack,
  });

  final String title;
  final List<Widget> children;
  final String? listenText;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final Key? primaryKey;
  final bool showLanguage;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final primary = primaryLabel;
    final secondary = secondaryLabel;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                  child: Row(
                    children: [
                      if (Navigator.of(context).canPop() || onBack != null) ...[
                        AppBackButton(onPressed: onBack ?? () => Navigator.of(context).maybePop()),
                        const Gap(10),
                      ],
                      Expanded(
                        child: Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                      ),
                      if (listenText != null) _ListenChip(text: listenText!),
                      if (showLanguage) ...[const Gap(6), const _LanguageChip()],
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                    children: children,
                  ),
                ),
                if (primary != null || secondary != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (primary != null)
                          PrimaryButton(key: primaryKey, onPressed: onPrimary, child: Text(primary)),
                        if (secondary != null) ...[
                          const Gap(6),
                          TextButton(onPressed: onSecondary, child: Text(secondary)),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The big question or statement at the top of a flow page.
class FlowHeading extends StatelessWidget {
  const FlowHeading(this.text, {super.key, this.sub});
  final String text;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final s = sub;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: context.typo.headlineSmall.copyWith(fontSize: 24, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
          if (s != null) ...[
            const Gap(6),
            Text(s, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w500, color: AppColors.grey800)),
          ],
        ],
      ),
    );
  }
}

/// A small grey label above a group, like "1 · Pick a style".
class FlowLabel extends StatelessWidget {
  const FlowLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 8),
        child: Text(text, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey700)),
      );
}

/// A row with a label on the left and a figure on the right, for totals and breakdowns.
class FlowRow extends StatelessWidget {
  const FlowRow(this.label, this.value, {super.key, this.strong = false, this.valueColor});
  final String label;
  final String value;
  final bool strong;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final style = context.typo.bodyMedium.copyWith(
      fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
      color: AppColors.grey1000,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style.copyWith(color: strong ? AppColors.grey1000 : AppColors.grey800))),
          const Gap(12),
          Text(value, style: style.copyWith(color: valueColor ?? AppColors.grey1000)),
        ],
      ),
    );
  }
}

class _ListenChip extends HookConsumerWidget {
  const _ListenChip({required this.text});
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voice = ref.watch(voiceReplyProvider);
    // "Read important screens aloud" (Profile → Language): read this page's key facts once when it opens.
    final readAloud = ref.watch(readingSettingsProvider.select((s) => s.readAloud));
    useEffect(() {
      if (!readAloud) return null;
      var live = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!live) return;
        await voice.prime();
        if (live) await voice.speak(text);
      });
      return () {
        live = false;
        voice.stop();
      };
    }, const []);
    return ValueListenableBuilder<bool>(
      valueListenable: voice.speaking,
      builder: (context, speaking, _) => _Chip(
        key: const Key('flow-listen'),
        icon: speaking ? PhosphorIconsBold.stop : PhosphorIconsBold.speakerHigh,
        label: speaking ? tr.flowStop : tr.flowListen,
        onTap: () async {
          if (speaking) {
            await voice.stop();
          } else {
            await voice.prime();
            await voice.speak(text);
          }
        },
      ),
    );
  }
}

/// Swaps the app between Pidgin and English. Shows the language it will switch to.
class _LanguageChip extends ConsumerWidget {
  const _LanguageChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pidgin = ref.watch(appLanguageProvider)?.languageCode == 'pcm';
    return _Chip(
      key: const Key('flow-language'),
      icon: PhosphorIconsBold.translate,
      label: pidgin ? tr.flowEnglish : tr.flowPidgin,
      onTap: () => ref.read(appLanguageProvider.notifier).choose(pidgin ? 'en' : 'pcm'),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.brandTint,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 14, color: AppColors.brand),
              const Gap(4),
              Text(label, style: context.typo.labelSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.brand)),
            ]),
          ),
        ),
      );
}
