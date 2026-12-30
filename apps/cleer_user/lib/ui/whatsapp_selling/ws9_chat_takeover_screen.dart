import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp_selling/ws11_routes.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_data.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_widgets.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// ws9 · One buyer chat. "Take over" makes Ava stop replying in it and lets the seller write from here (sent from Cleer's
/// WhatsApp, under the shop’s name); "Hand back to Ava" lets her answer again, and she takes the chat back by herself 2 hours
/// after the seller’s last message.
class WsChatTakeoverScreen extends HookConsumerWidget {
  const WsChatTakeoverScreen({super.key, required this.threadId});
  final String threadId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(wsChatProvider(threadId));
    final busy = useState(false);
    final reply = useTextEditingController();
    useListenable(reply);
    final chat = async.value;
    final mine = chat?.mine ?? false;

    Future<void> run(String op, {Map<String, dynamic> extra = const {}, String? done}) async {
      busy.value = true;
      try {
        await wsDesk(ref.read(growthRepositoryProvider), op, {'threadId': threadId, ...extra});
        if (op == 'send') reply.clear();
        ref.invalidate(wsChatProvider(threadId));
        if (done != null && context.mounted) wsSnack(context, done);
      } catch (e) {
        if (context.mounted) wsFailure(context, e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return FlowPage(
      title: chat == null ? tr.ws7xInboxTitle : tr.ws7xChatTitle(chat.buyer),
      showLanguage: false,
      onBack: wsBack(context, wsInboxPath),
      primaryKey: Key(mine ? 'ws9-hand-back' : 'ws9-take-over'),
      primaryLabel: chat == null ? null : (mine ? tr.ws7xHandBack : tr.ws7xTakeOver),
      onPrimary: chat == null || busy.value ? null : () => run(mine ? 'handBack' : 'takeOver', done: mine ? tr.ws7xHandedBack : tr.ws7xTookOver),
      children: [
        ...async.when(
          loading: () => [wsLoading()],
          error: (e, _) => [wsFailed(e, () => ref.invalidate(wsChatProvider(threadId)))],
          data: (c) => [
            KitBanner(
              key: const Key('ws9-banner'),
              tone: c.mine ? KitTone.info : KitTone.good,
              icon: c.mine ? PhosphorIconsFill.user : PhosphorIconsFill.robot,
              text: c.mine ? tr.ws7xYouHandling : tr.ws7xAvaHandling,
            ),
            // The takeover lapses 2 hours after the seller's last message (shared/wa-bot/shop-desk.ts TAKE_TTL_SEC).
            if (c.mine) ...[const Gap(8), KitNote(key: const Key('ws9-lapse-note'), text: tr.ws7xTakeoverLapse)],
            const Gap(14),
            for (final l in c.lines) _Bubble(line: l),
            if (c.mine) ...[
              const Gap(8),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: TextField(
                    key: const Key('ws9-reply'),
                    controller: reply,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 1000,
                    decoration: InputDecoration(hintText: tr.ws7xReplyHint, counterText: ''),
                  ),
                ),
                const Gap(8),
                IconButton.filled(
                  key: const Key('ws9-send'),
                  tooltip: tr.ws7xSend,
                  style: IconButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.secondary),
                  onPressed: busy.value || reply.text.trim().isEmpty ? null : () => run('send', extra: {'text': reply.text.trim(), 'requestId': wsRequestId()}),
                  icon: const PhosphorIcon(PhosphorIconsFill.paperPlaneTilt, size: 20),
                ),
              ]),
              const Gap(10),
              KitNote(text: tr.ws7xWindowNote, caution: true),
            ],
            TextButton.icon(onPressed: () => ref.invalidate(wsChatProvider(threadId)), icon: const Icon(Icons.refresh, color: AppColors.brandDeep), label: Text(tr.ws7xRefresh)),
          ],
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.line});
  final WsLine line;
  @override
  Widget build(BuildContext context) {
    final seller = line.who == 'seller', ava = line.who == 'ava';
    final who = seller ? tr.ws7xWhoYou : ava ? tr.ws7xWhoAva : tr.ws7xWhoBuyer;
    return Align(
      alignment: seller ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: seller ? AppColors.successLight : ava ? AppColors.infoLight : AppColors.grayComponent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(who, style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.grey700)),
            const Gap(2),
            Text(line.text, style: context.typo.bodySmall.copyWith(fontSize: 14, height: 1.4, color: AppColors.grey1000)),
          ]),
        ),
      ),
    );
  }
}
