import 'ava_call_engine.dart';

/// Phones and desktops: no live call yet, so it is not offered.
AvaCallEngine createAvaCallEngine() => const _NoCall();

class _NoCall implements AvaCallEngine {
  const _NoCall();
  @override
  bool get supported => false;
  @override
  Future<void> start({
    required String url,
    required Map<String, dynamic> session,
    required void Function(String type, String data) onEvent,
    required Future<String> Function(String name, String arguments) runTool,
  }) async => onEvent('ended', 'unsupported');
  @override
  void stop() {}
}
