import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

/// What a voice screen needs from the microphone. [VoiceCapture] is the real one; tests use a fake.
abstract interface class VoiceMic {
  /// Starts recording; false when the mic is unavailable or refused. [onLimit] fires once when it should end.
  Future<bool> start({void Function()? onLimit});
  /// Stops and returns the recording as base64 WAV, or null when nothing usable was said.
  Future<String?> stop();
  /// The recording so far as base64 WAV, without stopping. Null until something has been said.
  String? snapshot();
  /// True once the speaker has been heard in this recording.
  bool get spoke;
  bool get isRecording;
  /// How loud the speaker is right now, 0 to 1, for a moving listening picture.
  ValueListenable<double> get level;
}

/// Records up to [maxSeconds] of speech as 16 kHz mono WAV, the format Cleer's server transcribes.
/// Works the same in a browser and on a phone, so the mic doesn't depend on the browser's own speech engine.
class VoiceCapture implements VoiceMic {
  VoiceCapture({this.maxSeconds = 15, this.endAfterQuiet = const Duration(milliseconds: 1600)});
  final int maxSeconds;

  /// Quiet after speech that ends the recording. Long descriptions (a listing) need more room to pause than a quick answer.
  final Duration endAfterQuiet;
  static const sampleRate = 16000;

  // Created on first use, so opening a page with a mic does no plugin work.
  AudioRecorder? _rec;
  AudioRecorder get _recorder => _rec ??= AudioRecorder();
  final _chunks = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? _sub;
  Timer? _limit;
  bool _recording = false;
  @override
  bool get isRecording => _recording;
  final _level = ValueNotifier<double>(0);
  @override
  ValueListenable<double> get level => _level;
  @override
  bool get spoke => _spoke;

  /// Starts recording. Returns false when the mic is unavailable or permission was refused.
  // Simple end-of-speech detection: once someone has spoken, [endAfterQuiet] of quiet ends the recording.
  DateTime? _lastLoud;
  bool _spoke = false;
  void Function()? _onEnd;
  bool _ended = false;
  void _end() {
    if (_ended) return;
    _ended = true;
    _onEnd?.call();
  }

  void _hear(Uint8List chunk) {
    _chunks.add(chunk);
    final data = ByteData.sublistView(chunk);
    var peak = 0;
    for (var i = 0; i + 1 < chunk.length; i += 2) {
      final a = data.getInt16(i, Endian.little).abs();
      if (a > peak) peak = a;
    }
    // Rises at once and falls away gently, so the picture follows the voice without flickering.
    final loud = (peak / 12000).clamp(0.0, 1.0);
    _level.value = loud > _level.value ? loud : _level.value * 0.7 + loud * 0.3;
    final now = DateTime.now();
    if (peak > 1800) {
      _spoke = true;
      _lastLoud = now;
    } else if (_spoke && _lastLoud != null && now.difference(_lastLoud!) > endAfterQuiet) {
      _end();
    }
  }

  /// [onLimit] fires once when the recording should end: the speaker went quiet, or the time limit was reached.
  @override
  Future<bool> start({void Function()? onLimit}) async {
    if (_recording) return true;
    try {
      if (!await _recorder.hasPermission()) return false;
      _chunks.clear();
      _spoke = false;
      _lastLoud = null;
      _ended = false;
      _onEnd = onLimit;
      final stream = await _recorder.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: sampleRate, numChannels: 1));
      _recording = true;
      _sub = stream.listen(_hear);
      _limit = Timer(Duration(seconds: maxSeconds), _end);
      return true;
    } catch (e, st) {
      // Shown in the browser console and device logs so a failing mic can be diagnosed.
      debugPrint('VoiceCapture.start failed: $e\n$st');
      _recording = false;
      return false;
    }
  }

  /// Stops and returns the recording as base64 WAV, or null if nothing usable was captured (under half a second).
  @override
  String? snapshot() {
    if (!_recording || !_spoke) return null;
    var pcm = _chunks.toBytes();
    final max = sampleRate * 2 * maxSeconds;
    if (pcm.length > max) pcm = Uint8List.sublistView(pcm, 0, max);
    if (pcm.length < sampleRate || isSilentPcm16(pcm)) return null;
    return base64Encode(wavFromPcm16(pcm, sampleRate));
  }

  @override
  Future<String?> stop() async {
    if (!_recording) return null;
    _recording = false;
    _level.value = 0;
    _limit?.cancel();
    try {
      await _recorder.stop();
    } catch (_) {
      // Already stopped.
    }
    await _sub?.cancel();
    _sub = null;
    var pcm = _chunks.takeBytes();
    final max = sampleRate * 2 * maxSeconds;
    if (pcm.length > max) pcm = Uint8List.sublistView(pcm, 0, max);
    if (pcm.length < sampleRate || isSilentPcm16(pcm)) return null;
    return base64Encode(wavFromPcm16(pcm, sampleRate));
  }

  Future<void> dispose() async {
    _limit?.cancel();
    await _sub?.cancel();
    try {
      await _rec?.dispose();
    } catch (_) {
      // Nothing to release.
    }
  }
}

/// True when the clip is silence or close to it (mic muted, nothing said). Same thresholds as the server.
bool isSilentPcm16(Uint8List pcm) {
  final data = ByteData.sublistView(pcm);
  final n = pcm.length ~/ 2;
  if (n == 0) return true;
  var peak = 0;
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    final v = data.getInt16(i * 2, Endian.little);
    final a = v.abs();
    if (a > peak) peak = a;
    sum += v * v;
  }
  return peak < 700 || (sum / n) < 120 * 120;
}

/// Wraps 16-bit mono PCM in a WAV header.
Uint8List wavFromPcm16(Uint8List pcm, int sampleRate) {
  final header = ByteData(44);
  void ascii(int offset, String s) { for (var i = 0; i < s.length; i++) { header.setUint8(offset + i, s.codeUnitAt(i)); } }
  ascii(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // mono
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...pcm]);
}
