import 'dart:convert';
import 'dart:typed_data';

import 'package:cleer/ui/common/voice_capture.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recorded audio is wrapped as a 16 kHz mono 16-bit WAV', () {
    final wav = wavFromPcm16(Uint8List(32000), 16000);
    expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
    expect(ascii.decode(wav.sublist(8, 12)), 'WAVE');
    final h = ByteData.sublistView(wav, 0, 44);
    expect(h.getUint16(22, Endian.little), 1);
    expect(h.getUint32(24, Endian.little), 16000);
    expect(h.getUint16(34, Endian.little), 16);
    expect(h.getUint32(40, Endian.little), 32000);
    expect(wav.length, 44 + 32000);
  });
}
