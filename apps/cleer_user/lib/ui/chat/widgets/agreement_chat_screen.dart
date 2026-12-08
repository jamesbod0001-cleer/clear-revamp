import 'package:cleer/ui/chat/widgets/chat_link_guard.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show webSafeMaxWidth, webSafeQuality;
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Route: AgreementChatRoute (/agreements/details/:id/chat). Saved as dispute evidence.
/// Off-platform payment attempts are flagged server-side (scan-chat-message) and a warning appears for both sides.
class AgreementChatScreen extends HookConsumerWidget {
  const AgreementChatScreen({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(agreementDetailsProvider(agreementId)).value?.chatAccepted == true ? ref.watch(agreementChatProvider(agreementId)) : const AsyncData<List<ChatMessage>>([]);
    final agreement = ref.watch(agreementDetailsProvider(agreementId)).value;
    final me = ref.watch(userProfileProvider).value;
    final c = useTextEditingController();
    final scroll = useScrollController();
    final sending = useState(false);
    useListenable(c);

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent); });
      return null;
    }, [async.value?.length]);

    Future<void> send({String? photoKey}) async {
      final participants = agreement?.participants ?? [];
      if (participants.isEmpty || agreement?.canSendChat != true) return;
      final body = c.text.trim();
      if (body.isEmpty && photoKey == null) return;
      sending.value = true;
      try {
        await ref.read(agreementChatProvider(agreementId).notifier).send(participants: participants, body: body.isEmpty ? null : body, photoKey: photoKey);
        c.clear();
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        sending.value = false;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(agreement?.counterpartyName(me).isNotEmpty == true ? agreement!.counterpartyName(me) : tr.chat, style: context.typo.titleMedium),
        if (agreement != null) Text(agreement.description, style: context.typo.bodySmall, overflow: TextOverflow.ellipsis),
      ])),
      body: Column(children: [
        Container(
          width: double.infinity, margin: const EdgeInsets.fromLTRB(16, 0, 16, 8), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.color.outline)),
          child: Row(children: [PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 16, color: AppColors.brandDeep), const Gap(8),
            Expanded(child: Text(tr.keepPaymentsInCleerThisChat, style: context.typo.bodySmall))]),
        ),
        Expanded(child: async.when(
          loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
          error: (e, _) => Center(child: Text(failureText(e))),
          data: (msgs) => msgs.isEmpty
              ? Center(child: Text(agreement?.chatAccepted == true ? tr.sayHelloAndAgreeOnDelivery : tr.chatOpensAfterAcceptance, style: context.typo.bodyMedium))
              : ListView.builder(controller: scroll, padding: const EdgeInsets.symmetric(horizontal: 16), itemCount: msgs.length, itemBuilder: (_, i) => _Msg(m: msgs[i], mine: msgs[i].senderId == me?.id)),
        )),
        SafeArea(top: false, child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
          child: Row(children: [
            IconButton(icon: const Icon(Icons.add_a_photo_outlined), onPressed: sending.value || agreement?.canSendChat != true ? null : () async {
              final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality);
              if (f == null) return;
              final key = await ref.uploadProof(f, folder: 'deliveries', scope: 'chat-$agreementId');
              await send(photoKey: key);
            }),
            Expanded(child: TextField(controller: c, enabled: agreement?.canSendChat == true, minLines: 1, maxLines: 4, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: tr.message))),
            const Gap(6),
            IconButton.filled(onPressed: c.text.trim().isEmpty || sending.value || agreement?.canSendChat != true ? null : () => send(), icon: const Icon(Icons.send)),
          ]),
        )),
      ]),
    );
  }
}

class _Msg extends StatelessWidget {
  const _Msg({required this.m, required this.mine});
  final ChatMessage m;
  final bool mine;
  @override
  Widget build(BuildContext context) {
    final t = DateFormat('h:mm a').format(m.createdAt);
    if (m.kind == ChatKind.warning || m.kind == ChatKind.system) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 8), padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: m.kind == ChatKind.warning ? AppColors.errorLight : context.color.grayComponent, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(m.kind == ChatKind.warning ? PhosphorIconsFill.warning : PhosphorIconsRegular.info, size: 18, color: m.kind == ChatKind.warning ? AppColors.error : null),
          const Gap(8), Expanded(child: Text(m.body ?? '', style: context.typo.bodySmall)),
        ]),
      );
    }
    // A link from the other person that doesn't go to Cleer is hidden, with a note saying where it went.
    final (body, hiddenHosts) = m.body == null || mine ? (m.body, const <String>[]) : hideOutsideLinks(m.body!);
    final bubble = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.all(10), constraints: const BoxConstraints(maxWidth: 290),
        decoration: BoxDecoration(color: mine ? context.color.primary : context.color.white, borderRadius: BorderRadius.circular(14), border: m.flagged ? Border.all(color: AppColors.error) : Border.all(color: context.color.outline)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (m.photoKey != null) SizedBox(width: 200, height: 200, child: ProofThumbs(keys: [m.photoKey!])),
          if (body != null) Text(body, style: context.typo.bodyMedium.copyWith(color: mine ? context.color.secondary : null)),
          const Gap(2),
          Text(t, style: context.typo.labelSmall.copyWith(color: mine ? AppColors.secondaryA60 : context.color.grey800)),
        ]),
      ),
    );
    if (body == m.body) return bubble;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      bubble,
      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 290), child: HiddenLinkNote(hosts: hiddenHosts)),
      const Gap(6),
    ]);
  }
}
