import 'dart:async';
import 'package:flutter/widgets.dart';

/// Coalesces events, serializes reads, and reconciles missed events without overlapping requests.
class LiveRefreshController {
  LiveRefreshController({required this.refresh, this.interval = const Duration(seconds: 5), this.debounce = const Duration(milliseconds: 1000), this.onError});
  final Future<void> Function() refresh;
  final Duration interval;
  /// One action (e.g. creating an agreement) writes several records; waiting lets the burst cause one re-read.
  final Duration debounce;
  final void Function(Object, StackTrace)? onError;
  Timer? _timer, _debounce;
  Future<void>? _flight;
  bool _active = true, _disposed = false, _again = false;
  void start() { if (!_disposed && _active) _timer ??= Timer.periodic(interval, (_) { if (_flight == null) request(); }); }
  void notify() {
    if (_disposed || !_active || _debounce != null) return;
    _debounce = Timer(debounce, () { _debounce = null; request(); });
  }
  Future<void> request() {
    if (_disposed || !_active) return Future.value();
    _again = true;
    return _flight ??= _drain().whenComplete(() => _flight = null);
  }
  Future<void> _drain() async {
    while (_again && _active && !_disposed) {
      _again = false;
      try { await refresh(); } catch (e, st) { onError?.call(e, st); }
    }
  }
  void pause() { _active = false; _timer?.cancel(); _timer = null; _debounce?.cancel(); _debounce = null; }
  void resume() { if (_disposed || _active) return; _active = true; start(); request(); }
  void dispose() { pause(); _disposed = true; }
}

/// Reconciliation runs only for watched screens while the application is in the foreground.
class LiveRefreshLifecycle with WidgetsBindingObserver {
  LiveRefreshLifecycle(this.controller) {
    WidgetsBinding.instance.addObserver(this);
    _apply();
  }
  final LiveRefreshController controller;
  bool _watched = true;
  void _apply() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (_watched && (state == null || state == AppLifecycleState.resumed)) { controller.resume(); controller.start(); }
    else { controller.pause(); }
  }
  void pause() { _watched = false; _apply(); }
  void resume() { _watched = true; _apply(); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) => _apply();
  void dispose() { WidgetsBinding.instance.removeObserver(this); controller.dispose(); }
}
