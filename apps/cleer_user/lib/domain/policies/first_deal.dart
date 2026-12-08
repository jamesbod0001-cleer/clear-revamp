import 'package:cleer_core/cleer_core.dart';

/// The five steps every deal goes through, as the first-deal guide counts them (First-2-Guide): agreed, paid,
/// on its way (or the work being done), the buyer's check, done. The same stages as the deal page's timeline.
const firstDealSteps = 5;

/// The step [a] is on, 0 to 4, or [firstDealSteps] once the seller has been paid. Null when the deal is in a
/// dispute or ended without finishing: the guide has nothing to say then, the case or refund card leads.
///
/// A paid goods deal whose delivery is marked delivered is at the buyer's check before the status catches up, as on
/// the "where the money is" strip.
int? firstDealStep(Agreement a, {Shipment? shipment}) {
  final delivered = shipment?.status == ShipmentStatus.delivered;
  return switch (a.status) {
    AgreementStatus.draft || AgreementStatus.awaitingRecipient => 0,
    AgreementStatus.awaitingFunding => 1,
    AgreementStatus.funded || AgreementStatus.inProgress => delivered ? 3 : 2,
    AgreementStatus.readyForRelease => 3,
    AgreementStatus.processingRelease => 4,
    AgreementStatus.released => firstDealSteps,
    AgreementStatus.disputed || AgreementStatus.cancelled || AgreementStatus.rejected => null,
  };
}

/// Whether [deal] is this person's first deal on Cleer.
///
/// While it is open: they have finished no deal yet, and of their open deals this is the one they started first.
/// Once it is released: it is the only deal they have finished. [completedCount] is the server's count of finished
/// deals, which can lag a moment behind a deal that has just been released, so [finished] (the deals the app has
/// loaded as ended) is checked as well.
bool isFirstDeal(Agreement deal, {required int completedCount, required List<Agreement> open, required List<Agreement> finished}) {
  final id = deal.id;
  if (id == null) return false;
  final othersDone = finished.where((a) => a.id != id && const [AgreementStatus.released, AgreementStatus.processingRelease].contains(a.status)).length;
  if (othersDone > 0) return false;
  if (deal.status == AgreementStatus.released || deal.status == AgreementStatus.processingRelease) return completedCount <= 1;
  if (completedCount > 0) return false;
  if (const [AgreementStatus.cancelled, AgreementStatus.rejected].contains(deal.status)) return false;
  final started = deal.createdAt;
  for (final other in open) {
    if (other.id == id || const [AgreementStatus.cancelled, AgreementStatus.rejected].contains(other.status)) continue;
    final otherStarted = other.createdAt;
    // A deal with no date can't be placed before this one; a dated one that is older makes this one not the first.
    if (started != null && otherStarted != null && otherStarted.isBefore(started)) return false;
  }
  return true;
}

/// A phone number from outside Nigeria: the person signed up from abroad. No number says nothing either way.
bool phoneOutsideNigeria(String? phone) {
  final p = (phone ?? '').replaceAll(RegExp(r'[^\d+]'), '');
  return p.startsWith('+') && p.length > 4 && !p.startsWith('+234');
}

/// "3 weeks ago" parts for a past moment: whole days under a week, then weeks, then months of 30 days.
({int days, int weeks, int months}) agoParts(DateTime then, DateTime now) {
  final days = now.difference(then).inDays.clamp(0, 100000);
  return (days: days, weeks: days ~/ 7, months: days ~/ 30);
}
