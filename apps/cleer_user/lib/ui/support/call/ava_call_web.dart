import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'ava_call_engine.dart';

AvaCallEngine createAvaCallEngine() => _WebCall();

extension type _Js._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> start(JSObject options);
  external void stop();
}

/// Browsers: the call runs in web/ava_call.js, fetched the first time a call starts so it costs nothing at page load.
class _WebCall implements AvaCallEngine {
  Future<void>? _script;

  @override
  bool get supported =>
      globalContext.has('AudioWorkletNode') && globalContext.has('WebSocket') && (globalContext.has('AudioContext') || globalContext.has('webkitAudioContext'));

  _Js? get _js => globalContext.getProperty<JSObject?>('cleerAvaCall'.toJS) as _Js?;

  Future<void> _load() => _script ??= () {
        if (_js != null) return Future<void>.value();
        final done = Completer<void>();
        final tag = web.HTMLScriptElement()..src = 'ava_call.js';
        tag.onload = ((web.Event _) => done.complete()).toJS;
        tag.onerror = ((web.Event _) {
          _script = null;
          done.completeError(StateError('ava_call.js'));
        }).toJS;
        web.document.head!.append(tag);
        return done.future;
      }();

  @override
  Future<void> start({
    required String url,
    required Map<String, dynamic> session,
    required void Function(String type, String data) onEvent,
    required Future<String> Function(String name, String arguments) runTool,
  }) async {
    try {
      await _load();
    } catch (_) {
      onEvent('ended', 'failed');
      return;
    }
    final options = JSObject()
      ..setProperty('url'.toJS, url.toJS)
      ..setProperty('session'.toJS, session.jsify())
      ..setProperty('onEvent'.toJS, ((JSString type, JSString data) => onEvent(type.toDart, data.toDart)).toJS)
      ..setProperty('runTool'.toJS, ((JSString name, JSString arguments) => runTool(name.toDart, arguments.toDart).then((s) => s.toJS).toJS).toJS);
    await _js!.start(options).toDart;
  }

  @override
  void stop() => _js?.stop();
}
