import 'package:cleer_core/config/nigerian_networks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  NigerianNetwork? networkOf(String e164) => NigerianMobile.tryParse(e164)?.network;

  group('which network a number is on', () {
    test('each network is found from its number ranges', () {
      for (final number in ['+2348031234567', '+2347061234567', '+2349131234567', '+2348161234567']) {
        expect(networkOf(number), NigerianNetwork.mtn, reason: number);
      }
      for (final number in ['+2348021234567', '+2347081234567', '+2349121234567', '+2349011234567']) {
        expect(networkOf(number), NigerianNetwork.airtel, reason: number);
      }
      for (final number in ['+2348051234567', '+2347051234567', '+2349151234567', '+2348111234567']) {
        expect(networkOf(number), NigerianNetwork.glo, reason: number);
      }
      for (final number in ['+2348091234567', '+2348171234567', '+2349081234567', '+2349091234567']) {
        expect(networkOf(number), NigerianNetwork.t2, reason: number);
      }
    });

    test('0702 is MTN only in the two ranges MTN took over', () {
      expect(networkOf('+2347025123456'), NigerianNetwork.mtn);
      expect(networkOf('+2347026123456'), NigerianNetwork.mtn);
      expect(networkOf('+2347020123456'), isNull);
      expect(networkOf('+2347028123456'), isNull);
    });

    test('a range nobody here knows is still a Nigerian number, with no network named', () {
      final line = NigerianMobile.tryParse('+2348041234567');
      expect(line, isNotNull);
      expect(line!.network, isNull);
      expect(line.national, '08041234567');
    });

    test('numbers that are not Nigerian mobiles are not read at all', () {
      for (final other in ['+447700900123', '+14695550123', '08031234567', '+234803123456', '+23480312345678', '+2341234567890', '', null]) {
        expect(NigerianMobile.tryParse(other), isNull, reason: '$other');
      }
    });
  });

  test('the number is shown with its middle hidden', () {
    final line = NigerianMobile.tryParse(' +2348031234567 ')!;
    expect(line.national, '08031234567');
    expect(line.masked, '0803 ••• 4567');
  });

  test('each network has its own words for lifting Do Not Disturb', () {
    expect(NigerianNetwork.mtn.dndAllowKeyword, 'ALLOW');
    expect(NigerianNetwork.airtel.dndAllowKeyword, 'ALLOW');
    expect(NigerianNetwork.glo.dndAllowKeyword, 'CANCEL');
    expect(NigerianNetwork.t2.dndAllowKeyword, 'START');
    expect(NigerianNetwork.t2.label, 'T2 (9mobile)');
  });
}
