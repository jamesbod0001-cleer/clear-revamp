import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _cols = ['CREATED', 'BOOKED', 'PICKED_UP', 'IN_TRANSIT', 'AT_PARK', 'OUT_FOR_DELIVERY', 'DELIVERED', 'ISSUE', 'FAILED'];

const _gap = SizedBox(height: 12);

/// Delivery statuses that need their own words here (the rest come from labels.dart).
const _statusLabels = {'BOOKED': 'Booked', 'DELIVERED': 'Delivered', 'ISSUE': 'Problem reported', 'FAILED': 'Failed', 'CANCELLED': 'Cancelled'};
String _status(Object? code) => _statusLabels['$code'] ?? statusWords(code);

const _methodLabels = {'COURIER': 'Courier', 'RIDER': 'Rider', 'BUS': 'Bus park', 'MEETUP': 'Meet-up', 'DIGITAL': 'Digital'};
String _method(Object? code) => _methodLabels['$code'] ?? codeWords(code);
/// What the delivery is, in plain words. Decides what staff can do with it (the same rules the app and server use).
const _kindLabels = {'COURIER_BOOKED': 'Courier booked in Cleer', 'COURIER_PRACTICE': 'Practice courier', 'OWN_WAYBILL': 'Seller’s own courier',
  'RIDER': 'Rider', 'BUS': 'Bus park', 'MEETUP': 'Meet-up', 'UNKNOWN': 'Unknown type'};
String _sentBy(Map s) => _kindLabels['${s['kind']}'] ?? _method(s['method']);
/// A problem was reported (the status keeps following the delivery), the delivery failed, or an older row in ISSUE.
bool _hasProblem(Map s) => s['status'] == 'ISSUE' || s['status'] == 'FAILED' || s['issueOpenAt'] != null;
IconData _methodIcon(Object? code) => switch (code) { 'RIDER' => Icons.two_wheeler, 'BUS' => Icons.directions_bus, 'MEETUP' => Icons.handshake_outlined, _ => Icons.local_shipping_outlined };

/// Each step in a delivery's history, in plain words.
const _eventLabels = {
  'BOOKED': 'Delivery booked',
  'ACCEPTED': 'Delivery accepted',
  'RIDER_ASSIGNED': 'Rider assigned',
  'RIDER_PHOTO': 'Rider photo added',
  'PICKED_UP': 'Parcel picked up',
  'PACKING_PHOTO': 'Packing photo added',
  'PACKING_VIDEO': 'Packing video added',
  'WAYBILL': 'Waybill added',
  'DEPARTED': 'Bus left the park',
  'IN_TRANSIT': 'On the way',
  'AT_PARK': 'Arrived at the bus park',
  'OUT_FOR_DELIVERY': 'Out for delivery',
  'LOCATION': 'Location update',
  'CODE_CONFIRMED': 'Handover code confirmed',
  'DELIVERED': 'Delivered',
  'BUYER_CONFIRMED': 'Buyer confirmed they got it',
  'ISSUE': 'Problem reported',
  'NOT_ARRIVED': 'Reported as not arrived',
  'ADMIN_NOTE': 'Note from Cleer staff',
  'CANCELLED': 'Delivery cancelled',
  'REVOKED': 'Access removed',
  'MEETUP_SET': 'Meet-up arranged',
  'MEETUP_CHECKIN': 'Checked in at the meet-up',
  'MEETUP_LATE': 'Running late for the meet-up',
  'MEETUP_CHECKLIST': 'Meet-up checklist done',
};
String _event(Object? code) => _eventLabels['$code'] ?? codeWords(code);

/// Who recorded a step.
const _sourceLabels = {
  'ADMIN': 'Cleer staff',
  'BUYER_APP': 'Buyer',
  'SELLER_APP': 'Seller',
  'COURIER_API': 'Courier company',
  'PARK_OFFICE': 'Bus park office',
  'RIDER_WEB': 'Rider',
  'TRUSTED_PERSON': 'Buyer’s trusted person',
  'SYSTEM': 'Cleer (automatic)',
};
String _source(Object? code) => _sourceLabels['$code'] ?? codeWords(code);

/// When anything was last recorded on a delivery: any step from the seller, buyer, rider or courier, not only a
/// carrier's position.
String? _lastUpdate(Map s) => (s['lastEventAt'] ?? s['lastLocationAt'] ?? s['createdAt']) as String?;

/// No update for a day on a delivery that has not arrived.
bool _quiet(Map s) {
  final last = _lastUpdate(s);
  return last != null && s['status'] != 'DELIVERED' && DateTime.now().difference(DateTime.parse(last)).inHours >= 24;
}

/// Every delivery that is moving, problems first. Filter by how it travels or by what needs a look.
class DeliveriesPage extends HookWidget {
  DeliveriesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final method = useState('ALL');
    final show = useState('ALL');
    return PageScaffold(
      title: tr.deliveries,
      subtitle: 'Every parcel that is on its way to a buyer. Problems and deliveries that have gone quiet are listed first. Open one to see what happened and add a note.',
      child: AdminView(view: 'deliveries', builder: (context, d, refresh) {
        final m = Map<String, dynamic>.from(d);
        final all = [
          for (final col in _cols)
            for (final s in List<Map>.from(m[col] ?? [])) {...s, 'status': s['status'] ?? col},
        ].where((s) => method.value == 'ALL' || s['method'] == method.value).toList();
        bool problem(Map s) => _hasProblem(s);
        bool moving(Map s) => !_hasProblem(s) && s['status'] != 'DELIVERED';
        bool done(Map s) => s['status'] == 'DELIVERED';
        final counts = {'PROBLEM': all.where(problem).length, 'QUIET': all.where(_quiet).length, 'MOVING': all.where(moving).length, 'DONE': all.where(done).length};
        int rank(Map s) => problem(s) ? 0 : _quiet(s) ? 1 : done(s) ? 3 : 2;
        final rows = all.where((s) => switch (show.value) { 'PROBLEM' => problem(s), 'QUIET' => _quiet(s), 'MOVING' => moving(s), 'DONE' => done(s), _ => true }).toList()
          ..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : '${_lastUpdate(a) ?? ''}'.compareTo('${_lastUpdate(b) ?? ''}'));
        void pick(String v) => show.value = show.value == v ? 'ALL' : v;
        final days = List<Map>.from(m['nonDeliveryDays'] ?? const []);
        return RefreshIndicator(onRefresh: () async => refresh(), child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitRow(perRow: 4, children: [
            KitStat(label: 'Problems reported', value: '${counts['PROBLEM']}', hint: 'Someone said something went wrong', icon: Icons.error_outline, tone: counts['PROBLEM']! > 0 ? PillTone.bad : PillTone.neutral, selected: show.value == 'PROBLEM', onTap: () => pick('PROBLEM')),
            KitStat(label: 'Gone quiet', value: '${counts['QUIET']}', hint: 'No update for 24 hours', icon: Icons.hourglass_empty, tone: counts['QUIET']! > 0 ? PillTone.warn : PillTone.neutral, selected: show.value == 'QUIET', onTap: () => pick('QUIET')),
            KitStat(label: 'On the way', value: '${counts['MOVING']}', hint: 'Booked and not yet delivered', icon: Icons.local_shipping_outlined, tone: PillTone.info, selected: show.value == 'MOVING', onTap: () => pick('MOVING')),
            KitStat(label: 'Delivered', value: '${counts['DONE']}', hint: 'Reached the buyer', icon: Icons.check_circle_outline, tone: PillTone.good, selected: show.value == 'DONE', onTap: () => pick('DONE')),
          ]),
          _gap,
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            KitSwitch<String>(
              options: const {'ALL': 'All', 'PROBLEM': 'Problems', 'QUIET': 'Gone quiet', 'MOVING': 'On the way', 'DONE': 'Delivered'},
              counts: {'PROBLEM': counts['PROBLEM']!, 'QUIET': counts['QUIET']!},
              value: show.value, onChanged: (v) => show.value = v,
            ),
            KitSwitch<String>(
              options: const {'ALL': 'Any method', 'COURIER': 'Courier', 'RIDER': 'Rider', 'BUS': 'Bus park', 'MEETUP': 'Meet-up'},
              value: method.value, onChanged: (v) => method.value = v,
            ),
          ]),
          _gap,
          KitTile(
            icon: Icons.local_shipping_outlined,
            title: 'Deliveries (${rows.length})',
            help: 'Tap a delivery to open it. A phone number is hidden until you ask to see it on the delivery’s page.',
            child: KitTable(
              columns: const ['Sent by', 'Details', 'Status', 'Last update', 'Check'],
              flex: const [3, 5, 3, 3, 4],
              empty: all.isEmpty ? 'No deliveries right now.' : 'No deliveries match these filters.',
              rows: [
                for (final s in rows)
                  KitTableRow(onTap: () => context.go('/deliveries/${s['id']}'), [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_methodIcon(s['method']), size: 18, color: kitMuted),
                      const SizedBox(width: 8),
                      Flexible(child: KitTable.cell(_sentBy(s), strong: true)),
                    ]),
                    KitTable.cell(_who(s)),
                    Pill(_status(s['status']), tone: toneFor('${s['status']}')),
                    KitTable.cell(when(_lastUpdate(s)), muted: true),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      if (_quiet(s)) const Pill('No update for 24 hours', tone: PillTone.warn),
                      if (s['method'] == 'BUS' && s['hasPackingVideo'] != true) const Pill('No packing video'),
                      if (!_quiet(s) && !(s['method'] == 'BUS' && s['hasPackingVideo'] != true)) KitTable.cell('—', muted: true),
                    ]),
                  ]),
              ],
            ),
          ),
          _gap,
          _NonDeliveryDays(days: days, refresh: refresh),
        ]));
      }),
    );
  }
}

/// Nigeria's states as couriers name them, for choosing where a day applies.
const _states = [
  'Abia', 'Adamawa', 'Akwa Ibom', 'Anambra', 'Bauchi', 'Bayelsa', 'Benue', 'Borno', 'Cross River', 'Delta', 'Ebonyi', 'Edo', 'Ekiti',
  'Enugu', 'FCT Abuja', 'Gombe', 'Imo', 'Jigawa', 'Kaduna', 'Kano', 'Katsina', 'Kebbi', 'Kogi', 'Kwara', 'Lagos', 'Nasarawa', 'Niger',
  'Ogun', 'Ondo', 'Osun', 'Oyo', 'Plateau', 'Rivers', 'Sokoto', 'Taraba', 'Yobe', 'Zamfara',
];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
String _day(Object? iso) {
  final d = DateTime.tryParse('$iso');
  return d == null ? '$iso' : '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// Days couriers are not moving. Delivery deadlines stop counting on them, so nobody loses a deal because of a holiday.
class _NonDeliveryDays extends ConsumerWidget {
  const _NonDeliveryDays({required this.days, required this.refresh});
  final List<Map> days;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    Future<void> add() async {
      final day = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _AddDayDialog());
      if (day != null && context.mounted && await runAdminAction(context, ref, 'nonDeliveryDay.add', day, sensitive: true, confirmText: 'Add ${_day(day['date'])} as a day couriers are not moving?')) refresh();
    }

    return KitTile(
      icon: Icons.event_busy_outlined,
      title: 'Days couriers are not moving (${days.length})',
      help: 'Public holidays, sit-at-home days, elections, curfews and strikes. On these days the delivery clock stops: a buyer cannot cancel for late delivery, and money is not released automatically, because of a day nothing could move.',
      trailing: FilledButton.icon(onPressed: add, icon: const Icon(Icons.add, size: 16), label: const Text('Add a day')),
      child: KitTable(
        columns: const ['Day', 'Where', 'Why', ''],
        flex: const [4, 3, 6, 2],
        empty: 'No days are listed. Add one when couriers will not be working.',
        rows: [
          for (final d in days)
            KitTableRow([
              Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: KitTable.cell(_day(d['date']), strong: true)),
                if ('${d['date']}'.compareTo(today) < 0) ...[const SizedBox(width: 8), const Pill('Past')],
              ]),
              KitTable.cell(d['state'] == '*' ? 'Whole country' : '${d['state']}'),
              KitTable.cell('${d['reason'] ?? ''}'.isEmpty ? '—' : '${d['reason']}', muted: '${d['reason'] ?? ''}'.isEmpty, lines: 3),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () async {
                    if (await runAdminAction(context, ref, 'nonDeliveryDay.remove', {'id': d['id']}, sensitive: true, confirmText: 'Remove ${_day(d['date'])}? Delivery clocks will count that day again.')) refresh();
                  },
                  child: const Text('Remove'),
                ),
              ),
            ]),
        ],
      ),
    );
  }
}

class _AddDayDialog extends HookWidget {
  const _AddDayDialog();
  @override
  Widget build(BuildContext context) {
    final date = useState<DateTime?>(null);
    final where = useState('*');
    final why = useTextEditingController();
    useListenable(why);
    final ready = date.value != null && why.text.trim().isNotEmpty;
    String iso(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
    return AlertDialog(
      title: const Text('Add a day couriers are not moving'),
      content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Delivery deadlines will stop counting on this day.', style: TextStyle(fontSize: 13, color: kitMuted)),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_today_outlined, size: 16),
          label: Text(date.value == null ? 'Choose the day' : _day(iso(date.value!))),
          onPressed: () async {
            final now = DateTime.now();
            final picked = await showDatePicker(context: context, firstDate: now.subtract(const Duration(days: 14)), lastDate: now.add(const Duration(days: 365)), initialDate: date.value ?? now);
            if (picked != null) date.value = picked;
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: where.value,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Where', border: OutlineInputBorder()),
          items: [const DropdownMenuItem(value: '*', child: Text('Whole country')), for (final s in _states) DropdownMenuItem(value: s, child: Text(s))],
          onChanged: (v) => where.value = v ?? '*',
        ),
        const SizedBox(height: 12),
        TextField(controller: why, maxLength: 200, decoration: const InputDecoration(labelText: 'Why (for example: Christmas Day, election day)', border: OutlineInputBorder())),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.cancel)),
        FilledButton(onPressed: ready ? () => Navigator.pop(context, {'date': iso(date.value!), 'state': where.value, 'note': why.text.trim()}) : null, child: const Text('Continue')),
      ],
    );
  }
}

/// The kinds of extra bill a courier sends, in plain words, with who normally pays.
const _chargeKinds = {
  'REWEIGH': ('Parcel was heavier or bigger than the seller said', 'SELLER'),
  'WASTED_TRIP': ('Courier came to collect and was turned away', 'SELLER'),
  'REDELIVERY': ('Second delivery attempt (buyer could not be reached)', 'BUYER'),
  'RETURN': ('Parcel was sent back to the seller', 'BUYER'),
};
String _naira(Object? n) {
  final v = (n as num? ?? 0), whole = v.truncate(), kobo = ((v - whole) * 100).round();
  final digits = '$whole'.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return '₦$digits${kobo == 0 ? '' : '.${'$kobo'.padLeft(2, '0')}'}';
}

class _ChargeDialog extends HookWidget {
  const _ChargeDialog();
  @override
  Widget build(BuildContext context) {
    final kind = useState('REWEIGH');
    final payer = useState('SELLER');
    final amount = useTextEditingController(), ref = useTextEditingController();
    useListenable(amount);
    useListenable(ref);
    final value = double.tryParse(amount.text.replaceAll(',', ''));
    final ready = value != null && value > 0 && RegExp(r'^[A-Za-z0-9_-]{3,60}$').hasMatch(ref.text.trim());
    return AlertDialog(
      title: const Text('Record a courier charge'),
      content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Use the courier’s bill. The amount is charged to the person you choose, never to Cleer.', style: TextStyle(fontSize: 13, color: kitMuted)),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: kind.value,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'What the courier charged for', border: OutlineInputBorder()),
          items: [for (final e in _chargeKinds.entries) DropdownMenuItem(value: e.key, child: Text(e.value.$1, overflow: TextOverflow.ellipsis))],
          onChanged: (v) { kind.value = v ?? 'REWEIGH'; payer.value = _chargeKinds[kind.value]!.$2; },
        ),
        const SizedBox(height: 12),
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount on the courier’s bill', prefixText: '₦ ', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: ref, decoration: const InputDecoration(labelText: 'Courier’s bill or waybill number', helperText: 'Letters, numbers and dashes. Stops the same bill being recorded twice.', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        const Text('Who pays', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kitInk)),
        const SizedBox(height: 6),
        KitSwitch<String>(options: const {'SELLER': 'Seller', 'BUYER': 'Buyer'}, value: payer.value, onChanged: (v) => payer.value = v),
        const SizedBox(height: 8),
        Text(payer.value == 'SELLER'
            ? 'It is taken from the seller’s payout for this deal. It can’t be added once that payout has gone.'
            : 'It is taken from any money going back to the buyer on this deal. Anything it can’t cover comes to staff to collect.', style: const TextStyle(fontSize: 12.5, color: kitMuted)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.cancel)),
        FilledButton(onPressed: ready ? () => Navigator.pop(context, {'kind': kind.value, 'amount': value, 'ref': ref.text.trim(), 'payer': payer.value}) : null, child: const Text('Continue')),
      ],
    );
  }
}

/// What a saved file is, instead of its file name.
String _fileLabel(String key) => RegExp(r'\.(mp4|mov|m4v)$').hasMatch(key) ? 'Watch video' : RegExp(r'\.pdf$').hasMatch(key) ? 'Open document' : 'View photo';

/// Who is carrying it, in one line.
String _who(Map s) {
  String? v(String k) => s[k] == null || '${s[k]}'.isEmpty ? null : '${s[k]}';
  return switch (s['method']) {
    'BUS' => [v('busCompany') ?? 'Bus company not given', if (v('waybillNumber') != null) 'waybill ${v('waybillNumber')}', if (v('destinationPark') != null) 'to ${v('destinationPark')}'].join(' · '),
    'RIDER' => [v('riderName') ?? 'Rider not assigned yet', if (v('riderPhone') != null) v('riderPhone')!].join(' · '),
    'COURIER' => v('provider') ?? 'Courier not chosen yet',
    'MEETUP' => 'Buyer and seller meet in person',
    _ => v('provider') ?? '—',
  };
}

/// One delivery: what it is, what is wrong or next, what staff can do, and every recorded step.
class ShipmentDetailPage extends HookConsumerWidget {
  const ShipmentDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reveal = useState(false);
    final revealReason = useState<String?>(null);
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: tr.delivery,
      subtitle: 'What happened to this parcel, step by step, and what you can do about it.',
      actions: [
        if (s?.can('pii.reveal') == true) OutlinedButton.icon(
          icon: Icon(reveal.value ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 16),
          onPressed: () async {
            if (reveal.value) { reveal.value = false; revealReason.value = null; return; }
            final reason = await requestDataRevealReason(context);
            if (reason != null && context.mounted) { revealReason.value = reason; reveal.value = true; }
          },
          label: Text(reveal.value ? 'Hide phone number' : 'Show full phone number'),
        ),
        OutlinedButton.icon(onPressed: () => context.go('/deliveries'), icon: const Icon(Icons.arrow_back, size: 16), label: const Text('All deliveries')),
      ],
      child: AdminView(view: 'shipment', params: {'id': id, 'reveal': reveal.value, if (revealReason.value != null) 'reason': revealReason.value}, builder: (context, d, refresh) {
        final sh = Map<String, dynamic>.from(d['shipment']);
        final events = List<Map>.from(d['events'] ?? const []);
        final chain = d['chain'] as Map?;
        final carrier = sh['courierName'] ?? sh['provider'] ?? sh['busCompany'] ?? sh['riderName'];
        final issue = events.where((e) => e['type'] == 'ISSUE' || e['type'] == 'NOT_ARRIVED').lastOrNull;
        final lastAt = events.isEmpty ? (sh['lastLocationAt'] ?? sh['createdAt']) : events.map((e) => '${e['occurredAt'] ?? ''}').reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
        final quiet = sh['status'] != 'DELIVERED' && sh['status'] != 'ISSUE' && lastAt != null && '$lastAt'.isNotEmpty && DateTime.now().difference(DateTime.parse('$lastAt')).inHours >= 24;

        final (String text, PillTone tone) = switch (sh['status']) {
          _ when sh['status'] == 'ISSUE' || sh['issueOpenAt'] != null => ('A problem was reported${issue?['note'] != null ? ': “${issue!['note']}”' : '.'} Check the steps below, then contact the buyer and seller. The money stays held until it is sorted out.', PillTone.bad),
          'FAILED' => ('The courier reported that the delivery failed. The money is held. Check with the courier, then contact the buyer and seller.', PillTone.bad),
          'DELIVERED' when sh['confirmedAt'] != null => ('Delivered, and the buyer confirmed they got it. Nothing to do.', PillTone.good),
          'DELIVERED' => ('Marked as delivered. Waiting for the buyer to confirm they got it.', PillTone.warn),
          _ when quiet => ('No update since ${when('$lastAt')}. Call the ${switch (sh['method']) { 'BUS' => 'bus park', 'RIDER' => 'rider', 'COURIER' => 'courier', _ => 'buyer and seller' }} to find out where the parcel is, then add a note.', PillTone.warn),
          _ => ('${_status(sh['status'])}. Last update ${when(lastAt == null ? null : '$lastAt')}. Nothing to do unless the customer asks.', PillTone.info),
        };

        Future<void> addNote() async {
          final n = await _text(context, 'Add a note', 'What did you find out? This is saved with the delivery’s history.');
          if (n != null && context.mounted && await runAdminAction(context, ref, 'delivery.note', {'shipmentId': id, 'note': n})) refresh();
        }

        Future<void> parkConfirm() async {
          final n = await _text(context, 'Confirm arrival at the bus park', 'Who at the park office told you the parcel arrived?');
          if (n != null && context.mounted && await runAdminAction(context, ref, 'delivery.parkConfirm', {'shipmentId': id, 'officeName': n})) refresh();
        }

        // A courier booking the seller could not cancel in the app, closed after staff have settled it with the courier.
        Future<void> closeBooking() async {
          final refunded = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
            title: const Text('Close the courier booking'),
            content: const Text('Do this after you have cancelled it with the courier. Did the courier give back the full price?\n\n'
                'Yes: the delivery money is held again for another way to deliver.\nNo: the courier cost stays paid by whoever paid it. Cleer pays nothing either way.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Not yet')),
              OutlinedButton(onPressed: () => Navigator.pop(c, false), child: const Text('No, cost stays paid')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes, refunded in full')),
            ],
          ));
          if (refunded == null || !context.mounted) return;
          if (await runAdminAction(context, ref, 'delivery.close', {'agreementId': sh['agreementId'], 'courierRefunded': refunded}, sensitive: true,
              confirmText: refunded ? 'Close the booking and hold the delivery money again?' : 'Close the booking? The courier cost stays paid.')) refresh();
        }

        Future<void> addCharge() async {
          final c = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _ChargeDialog());
          if (c == null || !context.mounted) return;
          final who = c['payer'] == 'SELLER' ? 'seller' : 'buyer';
          if (await runAdminAction(context, ref, 'delivery.charge', {'agreementId': sh['agreementId'], 'shipmentId': id, ...c}, sensitive: true, confirmText: 'Charge the $who ${_naira(c['amount'])}?')) refresh();
        }

        final ch = Map<String, dynamic>.from(d['charges'] as Map? ?? const {});
        final sellerCharges = List<Map>.from(ch['seller'] ?? const []);
        final buyerTotal = (ch['buyerTotal'] as num? ?? 0), buyerTaken = (ch['buyerTaken'] as num? ?? 0), buyerPaid = (ch['buyerPaidDelivery'] as num? ?? 0);
        final chargesTile = sh['method'] != 'COURIER' ? null : KitTile(
          icon: Icons.receipt_long_outlined,
          title: 'Courier charges',
          help: 'Extra bills from the courier after booking. Each one is put on the buyer or the seller.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            KitFacts([
              ('Delivery paid by the buyer', KitFacts.text(buyerPaid > 0 ? _naira(buyerPaid) : 'Nothing: the seller pays for delivery')),
              ('Charged to the buyer', KitFacts.text(buyerTotal > 0 ? '${_naira(buyerTotal)} (${_naira(buyerTaken)} collected so far)' : 'Nothing')),
            ]),
            const SizedBox(height: 10),
            KitTable(
              columns: const ['Charged to the seller', 'Amount', 'Status', 'Recorded'],
              flex: const [5, 2, 3, 3],
              empty: 'No charges have been put on the seller.',
              rows: [
                for (final c in sellerCharges)
                  KitTableRow([
                    KitTable.cell(_chargeKinds['${c['kind']}']?.$1 ?? codeWords(c['kind']), strong: true, lines: 2),
                    KitTable.cell(_naira(c['amount'])),
                    Pill(switch (c['status']) { 'RECOVERED' => 'Taken from a payout', 'WAIVED' => 'Cancelled', _ => 'Waiting for this deal’s payout' }, tone: c['status'] == 'RECOVERED' ? PillTone.good : c['status'] == 'WAIVED' ? PillTone.neutral : PillTone.warn),
                    KitTable.cell(when(c['at']), muted: true),
                  ]),
              ],
            ),
          ]),
        );

        final meetup = sh['meetupPlace'] as Map?;
        final facts = KitTile(
          icon: _methodIcon(sh['method']), tone: toneFor('${sh['status']}'),
          title: '${_sentBy(sh)}${carrier == null || '$carrier'.isEmpty ? '' : ' · $carrier'}',
          help: 'Who is carrying the parcel and where it is going.',
          trailing: Pill(_status(sh['status']), tone: toneFor('${sh['status']}')),
          child: KitFacts([
            if (sh['provider'] != null) ('Courier', KitFacts.text('${sh['courierName'] ?? sh['provider']}')),
            if (sh['providerRef'] != null) ('Courier tracking number', SelectableText('${sh['providerRef']}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: kitInk))),
            if (sh['riderName'] != null) ('Rider', KitFacts.text('${sh['riderName']}')),
            if (sh['riderPhone'] != null) ('Rider’s phone', KitFacts.text('${sh['riderPhone']}')),
            if (sh['riderRef'] != null) ('Rider’s reference', KitFacts.text('${sh['riderRef']}')),
            if (sh['busCompany'] != null) ('Bus company', KitFacts.text('${sh['busCompany']}')),
            if (sh['waybillNumber'] != null) ('Waybill number', SelectableText('${sh['waybillNumber']}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: kitInk))),
            if (sh['originPark'] != null || sh['destinationPark'] != null) ('Route', KitFacts.text('From ${sh['originPark'] ?? 'a park that was not given'} to ${sh['destinationPark'] ?? 'a park that was not given'}')),
            if (sh['method'] == 'BUS') ('Packing video', sh['packingVideoKey'] != null
                ? Align(alignment: Alignment.centerLeft, child: FileChip(k: sh['packingVideoKey'], label: 'Watch video'))
                : KitFacts.text('The seller did not add one')),
            if (sh['method'] != 'BUS' && sh['packingVideoKey'] != null) ('Packing video', Align(alignment: Alignment.centerLeft, child: FileChip(k: sh['packingVideoKey'], label: 'Watch video'))),
            if (meetup != null) ('Meeting place', KitFacts.text('${meetup['name']}')),
            if (meetup != null) ('Meeting time', KitFacts.text(when(sh['meetupAt']))),
            ('Delivered', KitFacts.text(sh['deliveredAt'] == null ? 'Not yet' : when(sh['deliveredAt']))),
            ('Buyer confirmed', KitFacts.text(sh['confirmedAt'] == null ? 'Not yet' : when(sh['confirmedAt']))),
          ]),
        );

        final actions = KitTile(
          icon: Icons.touch_app_outlined,
          title: 'What you can do',
          help: sh['method'] == 'COURIER' ? 'Only “Record a courier charge” and “Close the courier booking” affect money. To refund or release payment, open the deal.' : 'Nothing here moves money. To refund or release payment, open the deal.',
          child: Column(children: [
            KitAction(title: 'Add a note', text: 'Write down what you found out, for example after calling the rider. It is added to the history below and cannot be removed.', button: 'Add note', onPressed: addNote),
            // Only couriers Cleer booked bill Cleer; the seller's own courier bills the seller directly.
            if (sh['kind'] == 'COURIER_BOOKED' || sh['kind'] == 'COURIER_PRACTICE' || (sh['kind'] == null && sh['method'] == 'COURIER'))
              KitAction(title: 'Record a courier charge', text: 'When the courier bills extra (heavier parcel, wasted trip, second attempt, return). You choose whether the buyer or the seller pays it.', button: 'Record charge', onPressed: addCharge),
            // Only a bus parcel still on the road can reach the park (the server refuses anything else).
            if (sh['method'] == 'BUS' && sh['status'] == 'IN_TRANSIT')
              KitAction(title: 'Confirm it reached the bus park', text: 'Use this after the park office tells you the parcel has arrived. You will be asked who confirmed it.', button: 'Confirm arrival', onPressed: parkConfirm),
            if ((sh['kind'] == 'COURIER_BOOKED' || sh['kind'] == 'COURIER_PRACTICE') && !['CONFIRMED', 'CANCELLED', 'FAILED'].contains(sh['status']))
              KitAction(title: 'Close the courier booking', text: 'When the seller could not cancel it in the app, or it went wrong. Cancel it with the courier first; then say whether they refunded it.', button: 'Close booking', onPressed: closeBooking),
            KitAction(title: 'Open the deal', text: 'See the buyer, the seller, the payment and any dispute for this delivery.', button: 'Open deal', onPressed: () => context.go('/transactions/${sh['agreementId']}')),
          ]),
        );

        final history = KitTile(
          icon: Icons.history,
          title: 'What happened',
          help: 'Every step recorded for this delivery, oldest first, with any photos or videos. Steps are locked once saved so they can be used as proof in a dispute.',
          trailing: chain == null ? null : Pill(chain['ok'] == true ? 'Record is complete' : 'Record was changed', tone: chain['ok'] == true ? PillTone.good : PillTone.bad),
          child: KitTable(
            columns: const ['When', 'What happened', 'Recorded by', 'Note and files', 'Proof code'],
            flex: const [3, 4, 3, 6, 2],
            empty: 'Nothing has been recorded for this delivery yet.',
            rows: [
              for (final e in events)
                KitTableRow([
                  KitTable.cell(when(e['occurredAt']), muted: true),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(e['type'] == 'ISSUE' || e['type'] == 'NOT_ARRIVED' ? Icons.error_outline : e['lat'] != null ? Icons.place_outlined : Icons.circle_outlined, size: 16,
                        color: e['type'] == 'ISSUE' || e['type'] == 'NOT_ARRIVED' ? kitTone(PillTone.bad).$2 : kitMuted),
                    const SizedBox(width: 8),
                    Flexible(child: KitTable.cell(_event(e['type']), strong: true)),
                  ]),
                  KitTable.cell(_source(e['source'])),
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (e['note'] != null && '${e['note']}'.isNotEmpty) KitTable.cell('${e['note']}', lines: 6),
                    if (e['lat'] != null) KitTable.cell('Location saved: ${(e['lat'] as num).toStringAsFixed(5)}, ${(e['lng'] as num).toStringAsFixed(5)}', muted: true),
                    for (final k in (e['mediaKeys'] as List? ?? [])) FileChip(k: k as String, label: _fileLabel(k)),
                    if ((e['note'] == null || '${e['note']}'.isEmpty) && e['lat'] == null && (e['mediaKeys'] as List? ?? []).isEmpty) KitTable.cell('—', muted: true),
                  ]),
                  Text((e['hash'] as String? ?? '').padRight(8).substring(0, 8), style: const TextStyle(fontSize: 11.5, color: kitMuted)),
                ]),
            ],
          ),
        );

        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitBanner(text, tone: tone),
          if (chain != null && chain['ok'] != true) ...[
            const SizedBox(height: 8),
            const KitBanner('The saved history of this delivery does not add up: a step was changed or removed after it was recorded. Tell a supervisor before you rely on it.', tone: PillTone.bad),
          ],
          _gap,
          KitRow(flex: const [3, 2], children: [facts, actions]),
          if (chargesTile != null) ...[_gap, chargesTile],
          _gap,
          history,
        ]);
      }),
    );
  }
}

Future<String?> _text(BuildContext context, String title, String label) {
  final c = TextEditingController();
  return showDialog<String>(context: context, builder: (d) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 400, child: TextField(controller: c, autofocus: true, maxLines: 3, decoration: InputDecoration(labelText: label, alignLabelWithHint: true, border: const OutlineInputBorder()))),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim().isEmpty ? null : c.text.trim()), child: Text(tr.save))],
      ));
}
