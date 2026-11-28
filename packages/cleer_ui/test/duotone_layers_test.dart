import 'dart:io';
import 'package:cleer_ui/icons/duotone_layers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every two-tone icon the apps use has its background layer (run tool/gen_duotone.py)', () {
    final used = <String>{};
    for (final dir in ['lib', '../../apps/cleer_user/lib', '../../apps/cleer_admin/lib']) {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        used.addAll(RegExp(r'PhosphorIconsDuotone\.([a-zA-Z0-9]+)').allMatches(f.readAsStringSync()).map((m) => m.group(1)!));
      }
    }
    expect(used.difference(duotoneIconNames), isEmpty);
  });
}
