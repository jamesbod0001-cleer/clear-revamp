import 'dart:async';
import 'package:cleer/ui/support/view_model/support_chat_view_model.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

class _Growth implements GrowthRepository {
  final events = StreamController<Map<String, dynamic>>.broadcast();
  final pending = Completer<void>();
  int requests = 0;
  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async => Success({
    'thread': {'id': 't', 'status': 'AI'},
    'messages': [],
  });
  @override
  Stream<Map<String, dynamic>> observeSupport(String id) => events.stream;
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> askSupportAgent(
    String id,
    String message, [
    Map<String, dynamic>? context,
  ]) async {
    requests++;
    await pending.future;
    events.add({
      'id': 'reply-1',
      'sender': 'AI',
      'senderName': 'Ava',
      'text': 'Please review your agreement.',
      'createdAt': '2026-11-12T12:00:00Z',
    });
    return const Success({
      'reply': 'Please review your agreement.',
      'messageId': 'reply-1',
      'actions': [],
      'handoff': false,
    });
  }

  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(
    String kind,
    Map<String, dynamic> params,
  ) => throw UnimplementedError();
}

void main() {
  test(
    'Ava chat blocks duplicate sends and merges response/subscription by server message ID',
    () async {
      final repo = _Growth();
      final c = ProviderContainer(
        overrides: [growthRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      addTearDown(repo.events.close);
      final sub = c.listen(supportChatViewModelProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(supportChatViewModelProvider.notifier).reload();
      final vm = c.read(supportChatViewModelProvider.notifier);
      final first = vm.sendMessage('Where do I check my agreement?');
      await vm.sendMessage('Where do I check my agreement?');
      expect(repo.requests, 1);
      repo.pending.complete();
      await first;
      await Future<void>.delayed(Duration.zero);
      expect(
        c
            .read(supportChatViewModelProvider)
            .messages
            .where((m) => m.id == 'reply-1')
            .length,
        1,
      );
      expect(c.read(supportChatViewModelProvider).isTyping, isFalse);
    },
  );
  test('historical AI sender labels show Ava without renaming human staff', () {
    expect(
      SupportMessage.fromJson({
        'id': 'a',
        'sender': 'AI',
        'senderName': 'Ada',
      }).senderName,
      'Ava',
    );
    expect(
      SupportMessage.fromJson({
        'id': 's',
        'sender': 'ADMIN',
        'senderName': 'Jane',
      }).senderName,
      'Jane',
    );
  });
}
