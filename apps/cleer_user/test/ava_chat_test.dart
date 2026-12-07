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

/// A connection that can drop: each time the chat listens it gets a new stream, and loading fails while offline.
class _Flaky extends _Growth {
  final streams = <StreamController<Map<String, dynamic>>>[];
  final stored = <Map<String, dynamic>>[];
  bool offline = false;
  int loads = 0;
  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    loads++;
    if (offline) return const Failure(DataFailure.unknown(code: 'TIMEOUT'));
    return Success({
      'thread': {'id': 't', 'status': 'AI'},
      'messages': [...stored],
    });
  }

  @override
  Stream<Map<String, dynamic>> observeSupport(String id) {
    streams.add(StreamController<Map<String, dynamic>>());
    return streams.last.stream;
  }
}

void main() {
  test(
    'a dropped connection is retried until the chat is listening again, without losing what is on screen',
    () async {
      final normal = SupportChatViewModel.reconnectDelay;
      SupportChatViewModel.reconnectDelay = const Duration(milliseconds: 20);
      addTearDown(() => SupportChatViewModel.reconnectDelay = normal);
      final repo = _Flaky();
      final c = ProviderContainer(
        overrides: [growthRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      addTearDown(repo.events.close);
      final sub = c.listen(supportChatViewModelProvider, (_, _) {});
      addTearDown(sub.close);
      final vm = c.read(supportChatViewModelProvider.notifier);
      await vm.reload();
      await Future<void>.delayed(Duration.zero);
      final loaded = repo.loads;

      // A message is on its way to Ava when the connection drops.
      final sending = vm.sendMessage('Is my money safe?');
      await Future<void>.delayed(Duration.zero);
      final used = c.read(avaLastActivityProvider);
      repo.offline = true;
      // The error and the close both report the one drop.
      repo.streams.last.addError(StateError('socket closed'));
      await repo.streams.last.close();

      // Still offline after the first wait (20 ms) and the second (40 ms): it keeps trying.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(repo.loads, loaded + 1);
      expect(c.read(supportChatViewModelProvider).error, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 45));
      expect(repo.loads, loaded + 2);

      // Back online, with a staff reply that was missed while away.
      repo.offline = false;
      repo.stored.add({
        'id': 'staff-1',
        'sender': 'ADMIN',
        'senderName': 'Jane',
        'text': 'We are looking into it.',
        'createdAt': '2026-11-12T12:00:00Z',
      });
      final listeners = repo.streams.length;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(repo.loads, loaded + 3);
      expect(repo.streams.length, listeners + 1);
      final state = c.read(supportChatViewModelProvider);
      expect(state.error, isNull);
      expect(state.messages.any((m) => m.id == 'staff-1'), isTrue);
      // The message still being sent keeps its bubble, and reconnecting is not the customer using the chat.
      expect(state.messages.where((m) => m.text == 'Is my money safe?').length, 1);
      expect(state.isTyping, isTrue);
      expect(c.read(avaLastActivityProvider), used);

      // Listening again: a message on the new connection is shown.
      repo.streams.last.add({
        'id': 'staff-2',
        'sender': 'ADMIN',
        'senderName': 'Jane',
        'text': 'All sorted.',
        'createdAt': '2026-11-12T12:01:00Z',
      });
      await Future<void>.delayed(Duration.zero);
      expect(
        c.read(supportChatViewModelProvider).messages.any((m) => m.id == 'staff-2'),
        isTrue,
      );
      repo.pending.complete();
      await sending;
    },
  );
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
  test(
    'a message typed while another is sending is not taken, and a failed one is not shown as delivered',
    () async {
      final repo = _Growth();
      final c = ProviderContainer(
        overrides: [growthRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      addTearDown(repo.events.close);
      final sub = c.listen(supportChatViewModelProvider, (_, _) {});
      addTearDown(sub.close);
      final vm = c.read(supportChatViewModelProvider.notifier);
      await vm.reload();
      var accepted = 0;
      final first = vm.sendMessage('First', onAccepted: () => accepted++);
      expect(await vm.sendMessage('Second', onAccepted: () => accepted++), isFalse);
      expect(accepted, 1);
      repo.pending.completeError(const DataFailure.unknown(code: 'TIMEOUT'));
      expect(await first, isFalse);
      final state = c.read(supportChatViewModelProvider);
      expect(state.messages.any((m) => m.text == 'First'), isFalse);
      expect(state.error, isNotNull);
      expect(state.isTyping, isFalse);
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
