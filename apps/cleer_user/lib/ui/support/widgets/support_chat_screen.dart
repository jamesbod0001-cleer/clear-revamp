import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show ProofThumbs, webSafeMaxWidth, webSafeQuality;
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/support/call/ava_call_engine.dart';
import 'package:cleer/ui/support/call/ava_call_sheet.dart';
import 'package:cleer/ui/support/view_model/support_chat_view_model.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Help & support → chat with AVA (AI) with one-tap handoff to a human admin.
/// Route: replace HelpSupportRoute's screen with this (keep FAQs as a link in the app bar if needed).
/// Ava's product search sends `find:<item>:<area>` (both URL-encoded): where Find a product opens with them filled in.
/// Null for anything else, so only this one shape can open a search.
String? avaFindLocation(String action) {
  if (!action.startsWith('find:')) return null;
  final parts = action.substring(5).split(':');
  if (parts.length != 2) return null;
  try {
    final item = Uri.decodeComponent(parts[0]).trim(), area = Uri.decodeComponent(parts[1]).trim();
    if (item.isEmpty || item.length > 100 || area.length > 60) return null;
    return Uri(path: const NearbyStorefrontsRoute().location, queryParameters: {'q': item, if (area.isNotEmpty) 'area': area}).toString();
  } catch (_) {
    return null;
  }
}

/// Opens the screen AVA suggested. Only names on this list can open anything.
void _openAvaAction(BuildContext context, String action) => switch (action) {
      'agreements' => AgreementsRoute().go(context),
      'verify_identity' => VerifyIdentityRoute().push(context),
      'payout_accounts' => PayoutDestinationRoute().push(context),
      'referrals' => ReferralsRoute().push(context),
      'levels' => LevelsRoute().push(context),
      'statements' => StatementsRoute().push(context),
      'verify_link' => VerifyLinkRoute().push(context),
      'policies' => TermsAndPoliciesRoute().push(context),
      _ => switch (avaFindLocation(action)) { final to? => context.push(to), _ => null },
    };

String? _avaActionLabel(String action) => switch (action) {
      'agreements' => tr.avaOpenAgreements,
      'verify_identity' => tr.avaOpenVerify,
      'payout_accounts' => tr.avaOpenPayout,
      'referrals' => tr.avaOpenReferrals,
      'levels' => tr.avaOpenLevels,
      'statements' => tr.avaOpenStatements,
      'verify_link' => tr.avaOpenVerifyLink,
      'policies' => tr.avaOpenPolicies,
      _ => avaFindLocation(action) == null ? null : tr.avaOpenFind,
    };

class SupportChatScreen extends HookConsumerWidget {
  const SupportChatScreen({super.key, this.initialMessage});
  /// Sent once when the chat opens, e.g. "Ask Ava about this" on a policy.
  final String? initialMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(supportChatViewModelProvider);
    final vm = ref.read(supportChatViewModelProvider.notifier);
    final input = useTextEditingController();
    final scroll = useScrollController();
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });
      return null;
    }, [s.messages.length, s.isTyping]);

    // What was typed is only cleared once the message is taken, and comes back if it could not be sent.
    Future<void> send([String? t]) async {
      final text = t ?? input.text;
      final sent = await vm.sendMessage(text, onAccepted: () { if (t == null) input.clear(); });
      if (!sent && t == null && context.mounted && input.text.isEmpty) input.text = text;
    }
    final uploading = useState(false);
    useEffect(() {
      final q = initialMessage?.trim();
      if (q != null && q.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => send(q));
      return null;
    }, const []);

    final chips = s.isHuman ? [tr.checkMyDispute, tr.refundStatus, tr.thanks1da20] : [tr.whereSMyMoney, tr.howDoDisputesWork, tr.whatAreTheFees];

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: AppColors.brandTint,
            child: PhosphorIcon(s.isHuman ? PhosphorIconsBold.headset : PhosphorIconsFill.sparkle,
                size: 18, color: AppColors.brandDeep),
          ),
          const Gap(10),
          // Flexible: with the call button beside Human, a long line shortens instead of running under the buttons.
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.isHuman ? tr.cleerSupport14e57('${s.agentName}') : tr.avaCleerAi, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.titleSmall),
              Text(s.isHuman ? 'Cleer support · replies here' : 'Cleer AI assistant',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: context.color.green700)),
            ]),
          ),
        ]),
        actions: [
          // A live voice call with Ava, where this device and the server both offer it.
          if (!s.isHuman && ref.watch(avaCallOfferedProvider).value == true)
            IconButton(
              key: const Key('ava-call-button'),
              tooltip: tr.avaCallTooltip,
              onPressed: () async {
                final action = await showAvaCall(context);
                final to = action == null ? null : avaFindLocation(action);
                if (to != null && context.mounted) context.push(to);
              },
              icon: PhosphorIcon(PhosphorIconsBold.phoneCall, size: 20, color: AppColors.brandDeep),
            ),
          if (!s.isHuman)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 10)),
                onPressed: vm.requestHuman,
                icon: PhosphorIcon(PhosphorIconsBold.headset, size: 16),
                label: Text(tr.human),
              ),
            ),
        ],
      ),
      body: Column(children: [
        if (s.error != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            color: context.color.errorLight,
            child: Row(children: [
              Expanded(child: Text(s.error!, style: context.typo.bodySmall.copyWith(color: context.color.error))),
              TextButton(style: TextButton.styleFrom(minimumSize: const Size(0, 36)), onPressed: vm.reload, child: Text(tr.tryAgain)),
            ]),
          ),
        Expanded(
          child: ListView.separated(
            controller: scroll,
            padding: const EdgeInsets.all(14),
            itemCount: s.messages.length + (s.isTyping ? 1 : 0),
            separatorBuilder: (_, __) => const Gap(10),
            itemBuilder: (context, i) {
              if (i == s.messages.length) return const _Bubble(text: '•••', sender: SupportSender.ai, meta: '');
              final m = s.messages[i];
              final who = switch (m.sender) { SupportSender.user => tr.you905cb, SupportSender.admin => tr.cleerSupport14e57('${s.agentName}'), _ => tr.avaAi };
              return _Bubble(text: m.text, sender: m.sender, meta: '$who · ${DateFormat.jm().format(m.createdAt)}', attachmentKey: m.attachmentKey);
            },
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: [
              for (final action in s.actions)
                if (_avaActionLabel(action) case final label?)
                  Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(avatar: const Icon(Icons.arrow_forward, size: 16), label: Text(label), onPressed: () => _openAvaAction(context, action))),
              for (final c in chips) Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(label: Text(c), onPressed: () => send(c))),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(color: context.color.white, border: Border(top: BorderSide(color: context.color.outline))),
            child: Row(children: [
              IconButton(onPressed: uploading.value ? null : () async {
                final messenger = ScaffoldMessenger.of(context);
                var sent = false;
                try {
                  final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality);
                  if (f == null) return;
                  uploading.value = true;
                  final key = await ref.uploadProof(f, folder: 'deliveries', scope: 'support');
                  sent = await ref.read(supportChatViewModelProvider.notifier).sendMessage('', attachmentKey: key);
                } catch (_) {
                  sent = false;
                } finally {
                  if (context.mounted) uploading.value = false;
                }
                if (!sent) messenger.showSnackBar(SnackBar(content: Text(tr.supportPhotoNotSent)));
              }, icon: uploading.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : PhosphorIcon(PhosphorIconsRegular.paperclip)),
              Expanded(
                child: TextField(
                  controller: input,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => send(),
                  decoration: InputDecoration(hintText: s.isHuman ? tr.message6a8b6('${s.agentName}') : tr.askAvaAnything, border: OutlineInputBorder(borderRadius: BorderRadius.circular(24))),
                ),
              ),
              const Gap(8),
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: context.color.primary, foregroundColor: context.color.secondary),
                onPressed: send,
                icon: PhosphorIcon(PhosphorIconsFill.paperPlaneTilt),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.sender, required this.meta, this.attachmentKey});
  final String text;
  final SupportSender sender;
  final String meta;
  final String? attachmentKey;

  @override
  Widget build(BuildContext context) {
    if (sender == SupportSender.system) {
      return Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(color: AppColors.cFFE9EBEF, borderRadius: BorderRadius.circular(20)),
          child: Text(text, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
        ),
      );
    }
    final me = sender == SupportSender.user;
    final admin = sender == SupportSender.admin;
    return Column(crossAxisAlignment: me ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: me ? context.color.primary : admin ? context.color.infoLight : context.color.white,
            border: me ? null : Border.all(color: admin ? context.color.blue200 : context.color.outline),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(me ? 16 : 4),
              bottomRight: Radius.circular(me ? 4 : 16),
            ),
          ),
          child: attachmentKey != null
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  ProofThumbs(keys: [attachmentKey!]),
                  if (text.isNotEmpty && text != '[photo]' && text != '[attachment]') ...[const Gap(6), Text(text, style: context.typo.bodyMedium.copyWith(color: me ? context.color.secondary : context.color.grey1000, fontWeight: AppFontWeights.regular))],
                ])
              : Text(text, style: context.typo.bodyMedium.copyWith(color: me ? context.color.secondary : context.color.grey1000, fontWeight: AppFontWeights.regular)),
        ),
      ),
      if (meta.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(4, 3, 4, 0), child: Text(meta, style: context.typo.bodySmall.copyWith(color: context.color.grey400, fontSize: 11))),
    ]);
  }
}
