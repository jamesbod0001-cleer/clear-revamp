import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a landmark is written once as “near …”, never “near Near …”', () {
    expect(landmarkPhrase('Tinubu Square'), 'near Tinubu Square');
    expect(landmarkPhrase('Near Tinubu Square'), 'Near Tinubu Square');
    expect(landmarkPhrase('opposite GTBank'), 'opposite GTBank');
    expect(landmarkPhrase('Bypass junction'), 'near Bypass junction');
  });
}
