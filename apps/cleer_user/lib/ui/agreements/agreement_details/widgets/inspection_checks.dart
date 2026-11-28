import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';

enum InspectionKind { tech, fashion, furniture, food, service, general }

final _furniture = RegExp(r'sofa|chair|table|bed|wardrobe|cabinet|shelf|desk|mattress', caseSensitive: false);
final _fashion = RegExp(r'dress|gown|shoe|sneaker|bag|shirt|ankara|wear|jean|trouser|skirt|aso|lace|wig|hair', caseSensitive: false);
final _tech = RegExp(r'phone|iphone|samsung|galaxy|pixel|tecno|infinix|itel|redmi|xiaomi|laptop|macbook|ipad|tablet|airpods|playstation|ps5|xbox|console|camera|watch|tv\b|television', caseSensitive: false);

/// Which checklist fits the deal. Services and perishables first, then the item name. Anything unrecognised gets the
/// general list rather than a phone checklist, so a buyer is never asked about an IMEI on a book.
InspectionKind inspectionKind({required AgreementCategory category, required String itemName, required bool perishable}) {
  if (category != AgreementCategory.physicalGoods) return InspectionKind.service;
  if (perishable) return InspectionKind.food;
  if (_furniture.hasMatch(itemName)) return InspectionKind.furniture;
  if (_fashion.hasMatch(itemName)) return InspectionKind.fashion;
  if (_tech.hasMatch(itemName)) return InspectionKind.tech;
  return InspectionKind.general;
}

/// The three checks and, when the clock is running down, the tip for this kind of item (null keeps the default text).
(List<String>, String?) inspectionChecks(InspectionKind kind) => switch (kind) {
      InspectionKind.tech => ([tr.chkTech1, tr.chkTech2, tr.chkTech3], tr.chkTechTip),
      InspectionKind.fashion => ([tr.chkFashion1, tr.chkFashion2, tr.chkFashion3], tr.chkFashionTip),
      InspectionKind.furniture => ([tr.chkFurniture1, tr.chkFurniture2, tr.chkFurniture3], tr.chkFurnitureTip),
      InspectionKind.food => ([tr.chkFood1, tr.chkFood2, tr.chkFood3], tr.chkFoodTip),
      InspectionKind.service => ([tr.chkService1, tr.chkService2, tr.chkService3], tr.chkServiceTip),
      InspectionKind.general => ([tr.matchesTheListingModelColourSize, tr.powersOnAndWorksAsDescribed, tr.noDamageMissingPartsOrSwaps], null),
    };
