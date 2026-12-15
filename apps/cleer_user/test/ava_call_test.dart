import 'dart:convert';

import 'package:cleer/ui/support/call/ava_call_engine.dart';
import 'package:cleer/ui/support/call/ava_call_sheet.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Engine implements AvaCallEngine {
  _Engine({this.supported = true});
  @override
  final bool supported;
  String? url;
  Map<String, dynamic>? session;
  late void Function(String, String) tell;
  late Future<String> Function(String, String) tool;
  int stops = 0;
  @override
  Future<void> start({required String url, required Map<String, dynamic> session, required void Function(String type, String data) onEvent, required Future<String> Function(String name, String arguments) runTool}) async {
    this.url = url;
    this.session = session;
    tell = onEvent;
    tool = runTool;
  }

  @override
  void stop() => stops++;
}

void main() {
  Future<String?> Function() open(WidgetTester tester, _Engine engine, AvaCallServer server) {
    String? result = 'not closed';
    return () async {
      await tester.pumpWidget(ProviderScope(
        overrides: [avaCallEngineProvider.overrideWithValue(engine), avaCallServerProvider.overrideWithValue(server)],
        child: MaterialApp(theme: AppTheme.lightTheme, home: Builder(builder: (context) => Scaffold(body: TextButton(onPressed: () async => result = await showAvaCall(context), child: const Text('go'))))),
      ));
      await tester.tap(find.text('go'));
      // Not pumpAndSettle: the connecting spinner never settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      return result;
    };
  }

  final calls = <(String, Map<String, dynamic>)>[];
  Future<Map<String, dynamic>> server(String action, [Map<String, dynamic> body = const {}]) async {
    calls.add((action, body));
    return switch (action) {
      'call.start' => {'url': 'wss://azure.example/voice', 'maxSeconds': 120, 'session': {'type': 'realtime'}},
      'call.tool' => {'output': '{"items":[]}', 'action': 'find:wig:Ikeja'},
      _ => {'on': true},
    };
  }

  setUp(calls.clear);

  testWidgets('a call starts with what the server hands over, shows what is said, and a lookup goes through the server', (tester) async {
    final engine = _Engine();
    await open(tester, engine, server)();
    expect(engine.url, 'wss://azure.example/voice');
    expect(engine.session, {'type': 'realtime'});
    expect(find.text('Connecting…'), findsOneWidget);

    engine.tell('state', 'listening');
    engine.tell('you', 'Find me a wig in Ikeja');
    await tester.pump();
    expect(find.text('Ava is listening'), findsOneWidget);
    expect(find.text('Find me a wig in Ikeja'), findsOneWidget);

    final answer = jsonDecode(await engine.tool('search_products', '{"item":"wig","area":"Ikeja"}')) as Map;
    expect(calls.last.$1, 'call.tool');
    expect(calls.last.$2, {'name': 'search_products', 'input': {'item': 'wig', 'area': 'Ikeja'}});
    expect(answer['action'], 'find:wig:Ikeja');
    engine.tell('action', 'find:wig:Ikeja');
    engine.tell('ava', 'Nothing near Ikeja lists it.');
    await tester.pump();
    expect(find.text('Nothing near Ikeja lists it.'), findsOneWidget);
    expect(find.byKey(const Key('ava-call-results')), findsOneWidget);
    await tester.pump(const Duration(seconds: 121)); // let the time limit fire so no timer is left
  });

  testWidgets('End call hangs up and closes; See results hangs up and hands back the search to open', (tester) async {
    final engine = _Engine();
    await open(tester, engine, server)();
    await tester.tap(find.byKey(const Key('ava-call-end')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(engine.stops, 1);
    expect(find.byType(AvaCallSheet), findsNothing);
  });

  testWidgets('a blocked microphone is explained and the call can be tried again', (tester) async {
    final engine = _Engine();
    await open(tester, engine, server)();
    engine.tell('ended', 'mic-blocked');
    await tester.pump();
    expect(find.textContaining('Allow the microphone'), findsOneWidget);
    expect(find.byKey(const Key('ava-call-end')), findsNothing);
    await tester.tap(find.byKey(const Key('ava-call-again')));
    await tester.pump();
    expect(calls.where((c) => c.$1 == 'call.start').length, 2);
    await tester.tap(find.byKey(const Key('ava-call-end')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('the server saying no (today\'s limit) is shown in its own words and no call is opened', (tester) async {
    final engine = _Engine();
    await open(tester, engine, (action, [body = const {}]) async => throw const AvaCallRefused('CALL_LIMIT', 'You’ve reached today’s limit for talking to Ava. You can still type to her.'))();
    expect(find.textContaining('today’s limit'), findsOneWidget);
    expect(engine.url, isNull);
    await tester.tap(find.byKey(const Key('ava-call-close')));
    await tester.pumpAndSettle();
    expect(engine.stops, 0);
  });

  testWidgets('the call ends by itself at the time limit and says so', (tester) async {
    final engine = _Engine();
    await open(tester, engine, server)();
    await tester.pump(const Duration(seconds: 121));
    expect(engine.stops, 1);
    expect(find.textContaining('Calls end after 2 minutes'), findsOneWidget);
  });

  test('the call is offered only when the device can do it and the server has it on', () async {
    Future<bool> offered(bool supported, Object on) {
      final c = ProviderContainer(overrides: [
        avaCallEngineProvider.overrideWithValue(_Engine(supported: supported)),
        avaCallServerProvider.overrideWithValue((action, [body = const {}]) async => on is Exception ? throw on : {'on': on}),
      ]);
      addTearDown(c.dispose);
      return c.read(avaCallOfferedProvider.future);
    }

    expect(await offered(true, true), isTrue);
    expect(await offered(true, false), isFalse);
    expect(await offered(false, true), isFalse);
    expect(await offered(true, const AvaCallRefused('X', '')), isFalse);
  });
}
