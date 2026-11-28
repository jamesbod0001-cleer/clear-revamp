import 'package:cleer/ui/agreements/agreement_details/widgets/inspection_checks.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  InspectionKind kind(String item, {AgreementCategory c = AgreementCategory.physicalGoods, bool perishable = false}) =>
      inspectionKind(category: c, itemName: item, perishable: perishable);

  test('the checklist follows the item, and unknown items never get the phone list', () {
    expect(kind('iPhone 15 Pro Max'), InspectionKind.tech);
    expect(kind('Ankara gown'), InspectionKind.fashion);
    expect(kind('3-seater sofa'), InspectionKind.furniture);
    expect(kind('Party jollof tray', perishable: true), InspectionKind.food);
    expect(kind('Logo design', c: AgreementCategory.servicesWork), InspectionKind.service);
    expect(kind('Things Fall Apart (book)'), InspectionKind.general);
  });
}
