import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/bring/phone_contacts.dart';
import 'package:cleer/domain/providers/guest/sample_sell.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';

export 'package:cleer/domain/providers/bring/phone_contacts.dart';

/// Bring buyers (Bring-1..4): the seller tells past customers about Cleer from their own WhatsApp.
/// Server: amplify/functions/shared/bring-buyers.ts. First names only; Cleer never holds a phone number.

enum BringState { sent, opened, paid }

DateTime? _date(Object? raw) => raw == null ? null : DateTime.tryParse('$raw');

class BringResult {
  const BringResult({required this.id, required this.firstName, required this.state, this.sentAt, this.amount, this.agreementId, this.newBuyer = false, this.canNudge = false});
  final String id, firstName;
  final BringState state;
  final DateTime? sentAt;
  final double? amount;
  final String? agreementId;
  final bool newBuyer, canNudge;
  factory BringResult.fromJson(Map j) => BringResult(
        id: '${j['id']}', firstName: '${j['firstName'] ?? ''}',
        state: switch ('${j['state']}') { 'PAID' => BringState.paid, 'OPENED' => BringState.opened, _ => BringState.sent },
        sentAt: _date(j['sentAt']), amount: (j['amount'] as num?)?.toDouble(), agreementId: j['agreementId'] as String?,
        newBuyer: j['newBuyer'] == true, canNudge: j['canNudge'] == true,
      );
}

class BringStatus {
  const BringStatus({this.newBuyers = 0, this.milestone = 10, this.toward = 0, this.toNext = 10, this.feeFreeEarned = 0, this.rewardsOpen = false,
      this.told = 0, this.opened = 0, this.paid = 0, this.results = const []});
  final int newBuyers, milestone, toward, toNext, feeFreeEarned, told, opened, paid;
  final bool rewardsOpen;
  final List<BringResult> results;
  factory BringStatus.fromJson(Map j) {
    int n(String k, [int d = 0]) => (j[k] as num?)?.toInt() ?? d;
    return BringStatus(
      newBuyers: n('newBuyers'), milestone: n('milestone', 10), toward: n('toward'), toNext: n('toNext', 10), feeFreeEarned: n('feeFreeEarned'),
      rewardsOpen: j['rewardsOpen'] == true, told: n('told'), opened: n('opened'), paid: n('paid'),
      results: [for (final r in (j['results'] as List? ?? const [])) BringResult.fromJson(r as Map)],
    );
  }
}

enum BringCustomerKind { bought, started }

class BringCustomer {
  const BringCustomer({required this.id, required this.firstName, this.orders = 0, this.lastAt, this.kind = BringCustomerKind.bought, this.toldAt, this.canTell = true});
  final String id, firstName;
  final int orders;
  final DateTime? lastAt, toldAt;
  final BringCustomerKind kind;
  final bool canTell;
  factory BringCustomer.fromJson(Map j) => BringCustomer(
        id: '${j['id']}', firstName: '${j['firstName'] ?? ''}', orders: (j['orders'] as num?)?.toInt() ?? 0, lastAt: _date(j['lastAt']),
        kind: j['kind'] == 'STARTED' ? BringCustomerKind.started : BringCustomerKind.bought, toldAt: _date(j['toldAt']), canTell: j['canTell'] != false,
      );
}

/// One message to open in WhatsApp: who it is for and the token that goes on the shop link. [whatsApp] is set for
/// someone picked from the phone's contacts (their number never leaves the phone), so their own chat opens.
typedef BringSend = ({String firstName, String token, String? whatsApp});

final bringStatusProvider = FutureProvider.autoDispose<BringStatus>((ref) async {
  if (ref.watch(guestModeProvider)) return SampleSell.bringStatus;
  return BringStatus.fromJson(await runGrowth(ref.watch(growthRepositoryProvider), 'bringStatus') as Map);
});

final bringCustomersProvider = FutureProvider.autoDispose<List<BringCustomer>>((ref) async {
  if (ref.watch(guestModeProvider)) return SampleSell.bringCustomers;
  final j = await runGrowth(ref.watch(growthRepositoryProvider), 'bringCustomers') as Map;
  return [for (final c in (j['customers'] as List? ?? const [])) BringCustomer.fromJson(c as Map)];
});

/// Prepares one message per picked customer and per person picked from the phone's contacts (first names only go to
/// Cleer). Returns the shop handle and the messages to open.
Future<({String handle, List<BringSend> sends})> bringTell(WidgetRef ref, List<String> ids, [List<PhoneContact> contacts = const []]) async {
  if (ref.read(guestModeProvider)) {
    final picked = SampleSell.bringCustomers.where((c) => ids.contains(c.id));
    return (handle: SampleSell.bringHandle, sends: [
      for (final c in picked) (firstName: c.firstName, token: 'guest${c.id.padRight(7, '0').substring(0, 7)}', whatsApp: null),
      for (final (i, c) in contacts.indexed) (firstName: c.firstName, token: 'guestk${'$i'.padLeft(6, '0')}', whatsApp: c.whatsApp),
    ]);
  }
  final j = await runGrowth(ref.read(growthRepositoryProvider), 'bringTell', {
    'ids': ids,
    if (contacts.isNotEmpty) 'contacts': [for (final c in contacts) {'ref': c.ref, 'firstName': c.firstName}],
  }) as Map;
  ref.invalidate(bringCustomersProvider);
  ref.invalidate(bringStatusProvider);
  final byRef = {for (final c in contacts) c.ref: c.whatsApp};
  return (handle: '${j['handle']}', sends: [
    for (final s in (j['sent'] as List? ?? const []))
      (firstName: '${(s as Map)['firstName']}', token: '${s['token']}', whatsApp: s['contact'] == true ? byRef['${s['id']}'] : null),
  ]);
}

/// One more message to someone who hasn't paid. The server allows it once.
Future<({String handle, BringSend send})> bringNudge(WidgetRef ref, String inviteId) async {
  if (ref.read(guestModeProvider)) {
    final r = SampleSell.bringStatus.results.firstWhere((r) => r.id == inviteId);
    return (handle: SampleSell.bringHandle, send: (firstName: r.firstName, token: 'guestnudge01', whatsApp: null));
  }
  final j = await runGrowth(ref.read(growthRepositoryProvider), 'bringNudge', {'id': inviteId}) as Map;
  ref.invalidate(bringStatusProvider);
  return (handle: '${j['handle']}', send: (firstName: '${j['firstName']}', token: '${j['token']}', whatsApp: null));
}
