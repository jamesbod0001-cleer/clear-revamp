import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp_selling/ws11_routes.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_data.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_widgets.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// ws8 · Inbox: buyer chats about the seller's shop on Cleer's WhatsApp, with who is answering each (Ava or the seller).
class WsInboxScreen extends ConsumerWidget {
  const WsInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(wsChatsProvider);
    return FlowPage(
      title: tr.ws7xInboxTitle,
      showLanguage: false,
      onBack: wsBack(context, wsMorePath),
      children: [
        KitNote(text: tr.ws7xInboxSub),
        const Gap(14),
        ...async.when(
          loading: () => [wsLoading()],
          error: (e, _) => [wsFailed(e, () => ref.invalidate(wsChatsProvider))],
          data: (chats) => chats.isEmpty
              ? [WsEmpty(icon: PhosphorIconsFill.chatsCircle, title: tr.ws7xInboxEmpty, body: tr.ws7xInboxEmptySub)]
              : [
                  for (final c in chats)
                    WsItem(
                      key: Key('ws8-chat-${c.threadId}'),
                      icon: PhosphorIconsBold.whatsappLogo,
                      title: tr.ws7xChatTitle(c.buyer),
                      subtitle: c.last,
                      trailing: KitPill(c.mine ? tr.ws7xByYou : tr.ws7xByAva, tone: c.mine ? KitTone.info : KitTone.good),
                      onTap: () async {
                        await context.push(wsChatPath(c.threadId));
                        ref.invalidate(wsChatsProvider);
                      },
                    ),
                ],
        ),
        if (async.hasValue) TextButton.icon(onPressed: () => ref.invalidate(wsChatsProvider), icon: const Icon(Icons.refresh, color: AppColors.brandDeep), label: Text(tr.ws7xRefresh)),
      ],
    );
  }
}
