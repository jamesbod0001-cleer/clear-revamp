import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/business/tools/open_store_first.dart';
import 'package:cleer/ui/business/tools/staff_tools.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_common.dart';
import 'package:cleer/ui/service/service_staged_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// ---------------- Svc-9 · Run it by voice note ----------------

/// Svc-9 in the app: the seller says the job in one voice note ("Ngozi, dress, ₦25,000, ready Saturday"), Cleer
/// says back what it heard, and on "Yes" the job opens filled in, to check the stages and send. Nothing is sent
/// before the seller sees it. (The same by WhatsApp voice note needs the bot to take voice notes: needs backend.)
class SvcVoiceNoteScreen extends HookConsumerWidget {
  const SvcVoiceNoteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trade = ref.watch(serviceTradeProvider);
    final heard = useState<SvcJobDraft?>(null);
    final phone = useTextEditingController();
    final h = heard.value;

    String line(SvcJobDraft d) => [
          if (d.name != null) d.name!,
          if (d.job.isNotEmpty) d.job,
          if (d.price != null) naira(d.price!),
          if (d.day != null) tr.svcReadyOnDay(svcDay(d.day!)),
        ].join(' · ');

    // A tailor's job is paid at the fittings; any other job opens as a quote with the heard price as the work.
    // Preview, with no trade picked yet, follows the sample tailor.
    final kind = trade == ServiceTrade.tailor || (trade == null && ref.watch(guestModeProvider)) ? OrderKind.asoEbi : null;

    return FlowPage(
      title: tr.svcVoiceNoteTitle,
      listenText: h == null ? tr.svcVoiceNoteListen : tr.svcHeardListen(line(h)),
      primaryLabel: h == null ? null : tr.svcHeardYes,
      primaryKey: const Key('svc-heard-yes'),
      onPrimary: h == null
          ? null
          : () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
                builder: (_) => SvcQuoteScreen(kind: kind, draft: (name: h.name, job: h.job, price: h.price, day: h.day, phone: phone.text.trim())),
              )),
      secondaryLabel: h == null ? null : tr.svcHeardAgain,
      onSecondary: () => heard.value = null,
      children: [
        FlowHeading(tr.svcVoiceNoteHeading, sub: tr.svcVoiceNoteSub),
        SvcVoiceButton(
          label: tr.svcVoiceNoteButton,
          hint: tr.svcVoiceNoteHint,
          sample: SvcSamples.heardJob,
          onHeard: (v) => heard.value = jobFromSpeech(v.heard, title: v.title, price: v.price, today: svcToday()),
        ),
        if (h != null) ...[
          const Gap(14),
          KitCard(
            key: const Key('svc-heard-job'),
            color: AppColors.surfaceMuted,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.svcIHeard, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
              const Gap(4),
              Text(line(h), style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
              const Gap(10),
              TextField(
                key: const Key('svc-heard-phone'),
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: tr.svcCustomerPhone),
              ),
              const Gap(10),
              Text(tr.svcIsThatRight, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            ]),
          ),
          const Gap(10),
          KitNote(icon: PhosphorIconsFill.shieldCheck, text: tr.svcHeardNote),
        ],
      ],
    );
  }
}

// ---------------- Svc-10 · Help from a person ----------------

/// Svc-10: talk to a person (support chat with a person), ask Cleer to call back, a voice note that sets up a job,
/// and someone to set things up — a Cleer agent, or a person the seller trusts added to their shop for listings only.
class SvcHelpScreen extends HookConsumerWidget {
  const SvcHelpScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final asked = useState<bool?>(null); // null: not asked; false: call back; true: set-up help
    final busy = useState(false);
    final error = useState<String?>(null);

    Future<void> ask({required bool setUp}) async {
      busy.value = true;
      error.value = null;
      try {
        await requestServiceHelp(ref, setUp: setUp);
        asked.value = setUp;
      } catch (e) {
        error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return FlowPage(
      title: tr.svcHelpTitle,
      listenText: tr.svcHelpListen,
      children: [
        FlowHeading(tr.svcTalkToPerson, sub: tr.svcTalkToPersonSub),
        KitOptionTile(
          key: const Key('svc-help-chat'),
          icon: PhosphorIconsFill.chatsCircle,
          title: tr.svcHelpChat,
          subtitle: tr.svcHelpChatSub,
          selected: false,
          onTap: () => guest ? svcSnack(context, tr.svcPreviewOnly) : HelpSupportRoute().push(context),
        ),
        const Gap(8),
        KitOptionTile(
          key: const Key('svc-help-call-me'),
          icon: PhosphorIconsFill.phoneIncoming,
          title: tr.svcAskCallMe,
          subtitle: asked.value == false ? tr.svcWeWillCall : tr.svcAskCallMeSub,
          selected: asked.value == false,
          onTap: busy.value || asked.value != null ? () {} : () => ask(setUp: false),
        ),
        const Gap(8),
        KitOptionTile(
          key: const Key('svc-help-voice'),
          icon: PhosphorIconsFill.microphone,
          title: tr.svcSendVoiceNote,
          subtitle: tr.svcSendVoiceNoteSub,
          selected: false,
          onTap: () => svcPush<void>(context, const SvcVoiceNoteScreen()),
        ),
        const Gap(16),
        FlowLabel(tr.svcSetUpForYou),
        Text(tr.svcSetUpForYouSub, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800, height: 1.45)),
        const Gap(10),
        KitOptionTile(
          key: const Key('svc-help-agent'),
          icon: PhosphorIconsFill.headset,
          title: tr.svcAskAgent,
          subtitle: asked.value == true ? tr.svcWeWillCall : tr.svcAskAgentSub,
          selected: asked.value == true,
          onTap: busy.value || asked.value != null ? () {} : () => ask(setUp: true),
        ),
        const Gap(8),
        KitOptionTile(
          key: const Key('svc-help-trusted'),
          icon: PhosphorIconsFill.userPlus,
          title: tr.svcTrustedPerson,
          subtitle: tr.svcTrustedPersonSub,
          selected: false,
          onTap: () => guest
              ? svcSnack(context, tr.svcPreviewOnly)
              : withStorefront(context, () => svcPush<void>(context, const RealStaffScreen())),
        ),
        if (error.value != null) ...[
          const Gap(10),
          KitBanner(tone: KitTone.bad, text: error.value!),
        ],
        const Gap(14),
        KitNote(icon: PhosphorIconsFill.lockKey, caution: true, text: tr.svcNeverAskPin),
      ],
    );
  }
}
