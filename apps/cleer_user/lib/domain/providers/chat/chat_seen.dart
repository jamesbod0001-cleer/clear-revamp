import 'dart:convert';

import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/services/home_privacy.dart' show devicePrefsProvider;
import 'package:cleer/utils/riverpod_extensions.dart';
import 'package:cleer_api/cleer_api.dart' show chatRepositoryProvider;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// When this person last had each deal's chat open, so the deal page can say "2 new messages". Kept on the phone:
/// it is about what has been looked at on this screen, and needs no server record. A phone that has never opened a
/// chat counts every message from the other person as new.
class ChatSeen extends AsyncNotifier<Map<String, DateTime>> {
  static const _key = 'cleer.chat.seen';

  /// Only the most recently opened chats are remembered.
  static const _kept = 200;

  @override
  Future<Map<String, DateTime>> build() async {
    try {
      final raw = await ref.read(devicePrefsProvider).read(key: _key);
      if (raw == null || raw.isEmpty) return const {};
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          if (DateTime.tryParse('${e.value}') case final at?) '${e.key}': at,
      };
    } catch (_) {
      // Storage that can't be read means "nothing seen yet", never a broken deal page.
      return const {};
    }
  }

  /// The chat for [agreementId] was on screen at [at].
  Future<void> mark(String agreementId, DateTime at) async {
    final seen = state.value ?? const <String, DateTime>{};
    final before = seen[agreementId];
    if (before != null && !at.isAfter(before)) return;
    final latest = ({...seen, agreementId: at}.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(_kept);
    final next = {for (final e in latest) e.key: e.value};
    state = AsyncData(next);
    try {
      await ref.read(devicePrefsProvider).write(key: _key, value: jsonEncode({for (final e in next.entries) e.key: e.value.toIso8601String()}));
    } catch (_) {
      // Still right for this session.
    }
  }
}

final chatSeenProvider = AsyncNotifierProvider<ChatSeen, Map<String, DateTime>>(ChatSeen.new);

/// The messages the other person sent since this chat was last open, oldest first. Cleer's own notes in a chat
/// (system lines and warnings) are not "a message came in".
List<ChatMessage> unreadChat(List<ChatMessage> all, {required String? me, required DateTime? seenAt}) => [
      for (final m in all)
        if (m.senderId != me && (m.kind == ChatKind.text || m.kind == ChatKind.photo) && (seenAt == null || m.createdAt.isAfter(seenAt))) m,
    ];


/// A deal's messages, for the deal page's chat row. One small read when the page opens, and again only when the
/// server reports a change to this deal: no subscription of its own and nothing on a timer. A failed read just
/// means the row says nothing about new messages; it is not retried in the background.
final dealChatMessagesProvider = FutureProvider.autoDispose.family<List<ChatMessage>, String>((ref, agreementId) async {
  if (ref.watch(guestModeProvider)) return const [];
  rereadOnChange(ref, agreementId: agreementId);
  return (await ref.watch(chatRepositoryProvider).messages(agreementId)).getOrThrow();
}, retry: noRetry);
