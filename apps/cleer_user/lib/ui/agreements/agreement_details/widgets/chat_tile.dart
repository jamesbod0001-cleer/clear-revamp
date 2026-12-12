import 'package:cleer/domain/providers/chat/chat_seen.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Where a chat row on the deal page sits: at the top when there is something new to read, lower down otherwise.
enum ChatTilePlace { top, usual }

/// "Chat with Adeola" on the deal page. When the other person has written since the chat was last open, the row
/// says so: how many new messages, the latest one, and a green count. It is then shown at the top of the page
/// ([ChatTilePlace.top]) in place of its usual spot, so a new message is the first thing seen.
class DealChatTile extends ConsumerWidget {
  const DealChatTile({super.key, required this.agreementId, required this.otherFirstName, required this.place, required this.onOpen});
  final String agreementId, otherFirstName;
  final ChatTilePlace place;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = ref.watch(dealChatMessagesProvider(agreementId)).value;
    final seen = ref.watch(chatSeenProvider).value;
    // Until both are read there is nothing to say about new messages: the row shows in its usual place.
    final unread = messages == null || seen == null
        ? const <ChatMessage>[]
        : unreadChat(messages, me: ref.watch(userProfileProvider).value?.id, seenAt: seen[agreementId]);
    final hasNew = unread.isNotEmpty;
    if (hasNew != (place == ChatTilePlace.top)) return const SizedBox.shrink();
    final latest = hasNew ? unread.last : null;
    final preview = latest == null ? tr.detailsChatSub : (latest.kind == ChatKind.photo || (latest.body ?? '').trim().isEmpty ? tr.chatSentPhoto : latest.body!.trim());
    return Padding(
      padding: EdgeInsets.only(bottom: place == ChatTilePlace.top ? 12 : 8),
      child: Material(
        key: Key(hasNew ? 'chatTileNew' : 'chatTile'),
        color: hasNew ? AppColors.brandTint : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: hasNew ? AppColors.brandDeep : AppColors.outline, width: hasNew ? 1.5 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: hasNew ? Colors.white : AppColors.brandTint, borderRadius: BorderRadius.circular(10)),
                child: const Center(child: PhosphorIcon(PhosphorIconsFill.chatCircleDots, size: 19, color: AppColors.secondary)),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(hasNew ? tr.chatNewFrom(unread.length, otherFirstName) : tr.detailsChatWith(otherFirstName),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
                  const Gap(1),
                  Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: hasNew ? FontWeight.w500 : FontWeight.w400, height: 1.35, color: hasNew ? AppColors.grey1000 : AppColors.grey600)),
                ]),
              ),
              if (hasNew) ...[
                const Gap(8),
                Container(
                  key: const Key('chatNewCount'),
                  constraints: const BoxConstraints(minWidth: 22),
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(11)),
                  child: Text(unread.length > 9 ? '9+' : '${unread.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                ),
              ],
              const Gap(6),
              PhosphorIcon(PhosphorIconsBold.caretRight, size: 13, color: hasNew ? AppColors.brandDeep : AppColors.grey300),
            ]),
          ),
        ),
      ),
    );
  }
}
