import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:async';

import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart'
    show Notifier, NotifierProvider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'support_chat_view_model.g.dart';

enum SupportSender { user, ai, admin, system }

/// Where the user was when they opened AVA, so she can answer about what's on screen.
class AvaContext extends Notifier<Map<String, dynamic>?> {
  @override
  Map<String, dynamic>? build() => null;
  void set(Map<String, dynamic>? value) => state = value;
}

final avaContextProvider = NotifierProvider<AvaContext, Map<String, dynamic>?>(
  AvaContext.new,
);

/// When the customer last used Ava's chat. The launcher's idle timer reads it, so a chat in use is never archived.
class AvaLastActivity extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;
  void touch() => state = DateTime.now();

  /// The chat was archived: nothing is open until it is used again.
  void clear() => state = null;
}

final avaLastActivityProvider = NotifierProvider<AvaLastActivity, DateTime?>(
  AvaLastActivity.new,
);

/// How long Ava's chat may sit unused before it is archived.
const avaIdleLimit = Duration(minutes: 2, seconds: 30);

bool avaChatIdle(DateTime? lastActivity, DateTime now) =>
    lastActivity == null || now.difference(lastActivity) >= avaIdleLimit;

class SupportMessage {
  const SupportMessage({
    required this.id,
    required this.sender,
    required this.text,
    required this.createdAt,
    this.senderName,
    this.attachmentKey,
  });
  final String id;
  final SupportSender sender;
  final String text;
  final DateTime createdAt;
  final String? senderName;
  final String? attachmentKey;

  factory SupportMessage.fromJson(Map j) => SupportMessage(
    id: j['id'],
    text: j['text'] ?? '',
    senderName: j['sender'] == 'AI' ? 'Ava' : j['senderName'],
    attachmentKey: j['attachmentKey'],
    createdAt:
        DateTime.tryParse(j['createdAt'] ?? '')?.toLocal() ?? DateTime.now(),
    sender: switch (j['sender']) {
      'USER' => SupportSender.user,
      'ADMIN' => SupportSender.admin,
      'SYSTEM' => SupportSender.system,
      _ => SupportSender.ai,
    },
  );
}

class SupportChatState {
  const SupportChatState({
    this.threadId,
    this.messages = const [],
    this.isTyping = false,
    this.isHuman = false,
    this.actions = const [],
    this.agentName = 'Ava',
    this.error,
  });
  final String? threadId;
  final List<SupportMessage> messages;
  final bool isTyping;
  final bool isHuman;
  final List<String> actions;
  final String agentName;
  final String? error;
  SupportChatState copyWith({
    String? threadId,
    List<SupportMessage>? messages,
    bool? isTyping,
    bool? isHuman,
    List<String>? actions,
    String? agentName,
    String? error,
  }) => SupportChatState(
    threadId: threadId ?? this.threadId,
    messages: messages ?? this.messages,
    isTyping: isTyping ?? this.isTyping,
    isHuman: isHuman ?? this.isHuman,
    actions: actions ?? this.actions,
    agentName: agentName ?? this.agentName,
    error: error,
  );
}

/// One open SupportThread per user. Every text message goes through askSupportAgent; the server routes it to an
/// actively replying staff member or to Ava (see amplify/functions/shared/support-routing.ts). Staff replies arrive
/// by subscription. Photos go to staff through growthAction supportSend.
@riverpod
class SupportChatViewModel extends _$SupportChatViewModel {
  StreamSubscription? _sub;
  Timer? _resubscribe;
  int _dropped = 0;
  bool _sending = false;
  static final _hello = SupportMessage(
    id: 'hello',
    sender: SupportSender.ai,
    createdAt: DateTime.now(),
    text: tr.hiIMAvaCleerS,
  );

  @override
  SupportChatState build() {
    ref.onDispose(() {
      _sub?.cancel();
      _resubscribe?.cancel();
    });
    Future.microtask(_load);
    return SupportChatState(messages: [_hello]);
  }

  /// Also the Try again button on the chat screen.
  Future<void> reload() => _load();

  /// How long to wait before the first attempt to listen again; doubled after each failure, up to 16 times this.
  static Duration reconnectDelay = const Duration(seconds: 5);
  DateTime? _listeningSince;

  static bool _unsaved(SupportMessage m) =>
      m.id.startsWith('local-') || m.id.startsWith('ai-');

  /// [reconnecting]: the app is restoring a dropped live connection by itself, not the customer opening or
  /// retrying the chat. It keeps trying until it is listening again, and does not count as the customer using the chat.
  Future<void> _load({bool reconnecting = false}) async {
    try {
      final r = Map<String, dynamic>.from(
        await runGrowth(ref.read(growthRepositoryProvider), 'supportThread'),
      );
      final t = Map<String, dynamic>.from(r['thread']);
      final msgs = [
        for (final m in (r['messages'] as List? ?? []))
          SupportMessage.fromJson(m),
      ];
      final human = t['status'] == 'WAITING_HUMAN' || t['status'] == 'HUMAN';
      if (!ref.mounted) return;
      // What this screen holds that the server copy does not have yet stays: a message still being sent, Ava's reply
      // shown ahead of the socket, a message that arrived after the copy was read. A local bubble is dropped only
      // for a server message that is new since the last copy and says the same thing, so an older identical
      // message does not swallow it.
      final sameThread = state.threadId == null || state.threadId == t['id'];
      final known = {for (final m in state.messages) m.id};
      final fresh = [
        for (final m in msgs)
          if (!known.contains(m.id)) m,
      ];
      final newest = msgs.isEmpty ? null : msgs.last.createdAt;
      final kept = <SupportMessage>[];
      for (final m in sameThread ? state.messages : const <SupportMessage>[]) {
        if (m.id == _hello.id || m.id.startsWith('sys-')) continue;
        if (msgs.any((x) => x.id == m.id)) continue;
        if (_unsaved(m)) {
          final at = fresh.indexWhere(
            (x) => x.sender == m.sender && x.text == m.text,
          );
          if (at < 0) {
            kept.add(m);
          } else {
            fresh.removeAt(at);
          }
        } else if (newest != null && m.createdAt.isAfter(newest)) {
          kept.add(m);
        }
      }
      state = state.copyWith(
        threadId: t['id'],
        messages: [_hello, ...msgs, ...kept],
        isHuman: human,
        agentName: t['assignedAdminName'] ?? (human ? tr.cleerSupport : tr.ava),
      );
      if (!reconnecting) ref.read(avaLastActivityProvider.notifier).touch();
      _resubscribe?.cancel();
      _sub?.cancel();
      _listeningSince = DateTime.now();
      _sub = ref
          .read(growthRepositoryProvider)
          .observeSupport(t['id'])
          .listen(
            (j) {
              _dropped = 0;
              _onIncoming(j);
            },
            onError: (_) => _reconnect(),
            onDone: _reconnect,
          );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(error: failureText(e));
      // Still offline: keep trying, more slowly, until the chat is listening again.
      if (reconnecting) _reconnect();
    }
  }

  /// The live connection dropped: load what was missed and listen again, waiting longer after each failure.
  void _reconnect() {
    if (!ref.mounted) return;
    // An error and the stream closing can both report the same drop; one retry is already on its way.
    if (_resubscribe?.isActive ?? false) return;
    _sub?.cancel();
    _sub = null;
    // A connection that held for a while was healthy: start again from the short wait.
    final since = _listeningSince;
    if (since != null &&
        DateTime.now().difference(since) > const Duration(minutes: 2)) {
      _dropped = 0;
    }
    _listeningSince = null;
    final wait = reconnectDelay * (1 << _dropped.clamp(0, 4));
    _dropped++;
    _resubscribe = Timer(wait, () {
      if (ref.mounted) _load(reconnecting: true);
    });
  }

  void _onIncoming(Map<String, dynamic> j) {
    if (!ref.mounted) return;
    final m = SupportMessage.fromJson(j);
    if (state.messages.any((x) => x.id == m.id)) return;
    // Replace the optimistic local copy of our own message.
    final local = state.messages
        .where(
          (x) =>
              (x.id.startsWith('local-') || x.id.startsWith('ai-')) &&
              x.sender == m.sender &&
              x.text == m.text,
        )
        .firstOrNull;
    final list = [...state.messages.where((x) => x != local), m];
    state = state.copyWith(
      messages: list,
      isHuman: state.isHuman || m.sender == SupportSender.admin,
      agentName: m.sender == SupportSender.admin
          ? (m.senderName ?? tr.cleerSupport)
          : null,
    );
  }

  /// True once the message is with the server. [onAccepted] runs when the message is taken for sending, so the
  /// caller only clears what was typed when it will not be lost.
  Future<bool> sendMessage(
    String text, {
    String? attachmentKey,
    void Function()? onAccepted,
  }) async {
    if (_sending) return false;
    _sending = true;
    try {
      final t = text.trim();
      if (t.isEmpty && attachmentKey == null) return false;
      if (state.threadId == null)
        await _load(); // The first load failed: try again rather than do nothing.
      if (state.threadId == null || !ref.mounted) return false;
      final local = SupportMessage(
        id: 'local-${DateTime.now().microsecondsSinceEpoch}',
        sender: SupportSender.user,
        text: t.isEmpty ? '[photo]' : t,
        createdAt: DateTime.now(),
        attachmentKey: attachmentKey,
      );
      _append(local);
      onAccepted?.call();
      ref.read(avaLastActivityProvider.notifier).touch();
      final repo = ref.read(growthRepositoryProvider);
      try {
        // Text always goes to the server, which decides who answers: staff while they're actively replying,
        // otherwise Ava (also while waiting for a person). Only photos skip Ava.
        if (attachmentKey != null) {
          await runGrowth(repo, 'supportSend', {
            'threadId': state.threadId,
            'text': t,
            'attachmentKey': attachmentKey,
          });
          // A photo always goes to the team; the server adds the line that says so.
          if (ref.mounted && !state.isHuman) {
            state = state.copyWith(isHuman: true, agentName: tr.cleerSupport);
          }
          return true;
        }
        state = state.copyWith(isTyping: true);
        final r = (await repo.askSupportAgent(
          state.threadId!,
          t,
          ref.read(avaContextProvider),
        )).getOrThrow();
        if (!ref.mounted) return true;
        state = state.copyWith(
          actions: [for (final a in (r['actions'] as List? ?? const [])) '$a'],
        );
        if (r['handoff'] == true) _onEscalated();
        // The AI reply also arrives via subscription; append now in case the socket is slow.
        final reply = (r['reply'] as String?) ?? '';
        final replyId = r['messageId'] as String?;
        if (reply.isNotEmpty &&
            !state.messages.any(
              (m) => replyId != null
                  ? m.id == replyId
                  : m.sender == SupportSender.ai && m.text == reply,
            )) {
          _append(
            SupportMessage(
              id: replyId ?? 'ai-${DateTime.now().microsecondsSinceEpoch}',
              sender: SupportSender.ai,
              text: reply,
              createdAt: DateTime.now(),
            ),
          );
        }
        return true;
      } catch (e) {
        // The bubble goes, so nothing looks delivered that was not; the caller puts the text back to send again.
        if (ref.mounted) {
          state = state.copyWith(
            messages: [...state.messages.where((m) => m.id != local.id)],
            isTyping: false,
            error: failureText(e),
          );
        }
        return false;
      } finally {
        if (ref.mounted && state.isTyping) {
          state = state.copyWith(isTyping: false, error: state.error);
        }
      }
    } finally {
      _sending = false;
    }
  }

  Future<void> requestHuman() async {
    if (state.isHuman) return;
    if (state.threadId == null) await _load();
    if (state.threadId == null || !ref.mounted) return;
    try {
      await runGrowth(ref.read(growthRepositoryProvider), 'supportEscalate', {
        'threadId': state.threadId,
      });
      if (ref.mounted) _onEscalated();
    } catch (e) {
      if (ref.mounted) state = state.copyWith(error: failureText(e));
    }
  }

  void _onEscalated() {
    if (state.isHuman) return;
    _append(
      SupportMessage(
        id: 'sys-${DateTime.now().millisecondsSinceEpoch}',
        sender: SupportSender.system,
        text: tr.connectingYouToACleerSupport,
        createdAt: DateTime.now(),
      ),
    );
    state = state.copyWith(isHuman: true, agentName: tr.cleerSupport);
  }

  void _append(SupportMessage m) =>
      state = state.copyWith(messages: [...state.messages, m]);
}
