import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show naira;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';

enum ShipMode { courier, rider, bus, meetup }

/// Seller's "Mark as shipped": pick how the item travels, fill in that method's details,
/// add a packing photo, and confirm. One screen, laid out like the prototype's ship sheet.
class MarkAsShippedView extends HookConsumerWidget {
  const MarkAsShippedView({super.key, required this.agreementId, required this.amount, this.buyerName, this.itemName});
  final String agreementId;
  final double amount;
  final String? buyerName, itemName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = useState(ShipMode.courier);
    final packing = useState<List<String>>([]);
    final uploading = useState(false);
    final ctl = ref.read(agreementDeliveryProvider(agreementId).notifier);
    final buyer = (buyerName ?? '').trim().isEmpty ? tr.shipTheBuyer : buyerName!.trim();

    /// Returns null on success, or the message to show under the button.
    Future<String?> run(String action, Map<String, dynamic> payload) async {
      final root = Navigator.of(context, rootNavigator: true).context;
      try {
        final r = await ctl.run(action, {...payload, if (packing.value.isNotEmpty) 'packingPhotoKeys': packing.value, ...await currentPosition()});
        final link = r['riderLink'];
        if (action == 'assignRider' && r['notificationSent'] == false && link is String && root.mounted) {
          await showRiderLinkDialog(root, link, smsFailed: true);
        }
        return null;
      } catch (e) {
        return failureText(e);
      }
    }

    Future<void> addPacking() async {
      uploading.value = true;
      try {
        final keys = await pickAndUploadPhotos(context, ref, scope: 'packing');
        if (keys != null) packing.value = [...packing.value, ...keys];
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) uploading.value = false;
      }
    }

    final tiles = [
      (ShipMode.courier, PhosphorIconsBold.truck, tr.courier, tr.courierExamples),
      (ShipMode.rider, PhosphorIconsBold.moped, tr.myRider, tr.anyPhoneNoApp),
      (ShipMode.bus, PhosphorIconsBold.bus, tr.busPark, tr.busExamples),
      (ShipMode.meetup, PhosphorIconsBold.handshake, tr.inPerson, tr.meetAndHandOver),
    ];

    final packingTile = KitProofTile(
      icon: PhosphorIconsBold.cameraPlus,
      title: packing.value.isEmpty ? tr.shipAddPackingPhoto : tr.shipPackingPhotoAdded(packing.value.length),
      subtitle: tr.shipPackingPhotoHelp,
      done: packing.value.isNotEmpty,
      busy: uploading.value,
      onTap: addPacking,
    );

    // Prototype inputs: 50px, grey fill, hairline border, placeholder instead of a floating label.
    OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c));
    final inputs = Theme.of(context).copyWith(
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF2F3F2),
        isDense: true,
        floatingLabelBehavior: FloatingLabelBehavior.never,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        labelStyle: const TextStyle(fontSize: 14, color: Color(0xFF848784)),
        hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF848784)),
        helperStyle: const TextStyle(fontSize: 12, color: Color(0xFF6D716D)),
        border: border(const Color(0xFFE2E3E4)),
        enabledBorder: border(const Color(0xFFE2E3E4)),
        disabledBorder: border(const Color(0xFFE2E3E4)),
        focusedBorder: border(const Color(0xFF030551)),
      ),
      textTheme: Theme.of(context).textTheme.copyWith(bodyLarge: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 14)),
    );
    return Theme(
      data: inputs,
      child: ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 36),
      children: [
        Text(tr.markAsShipped, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
        const Gap(4),
        Text(
          itemName == null || itemName!.trim().isEmpty ? tr.howAreYouSendingIt : tr.shipHowAreYouSending(buyer, itemName!.trim()),
          style: const TextStyle(fontSize: 14, height: 1.3, color: Color(0xFF575C57)),
        ),
        const Gap(4),
        Text(tr.theBuyerSIsSafeIn(naira(amount)), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        const Gap(16),
        for (var row = 0; row < 2; row++) ...[
          Row(children: [
            for (final (i, t) in tiles.sublist(row * 2, row * 2 + 2).indexed) ...[
              if (i > 0) const Gap(8),
              Expanded(child: _ModeTile(icon: t.$2, title: t.$3, subtitle: t.$4, selected: mode.value == t.$1, onTap: () => mode.value = t.$1)),
            ],
          ]),
          const Gap(8),
        ],
        const Gap(8),
        switch (mode.value) {
          ShipMode.courier => _CourierForm(key: const ValueKey('courier'), agreementId: agreementId, packing: packing.value, packingTile: packingTile, run: run),
          ShipMode.rider => AssignRiderSheet(
              key: const ValueKey('rider'),
              embedded: true,
              buyerName: buyer,
              requirePackingPhoto: true,
              hasPackingPhoto: packing.value.isNotEmpty,
              packingTile: packingTile,
              onAssign: (p) => run('assignRider', p),
            ),
          ShipMode.bus => _BusForm(key: const ValueKey('bus'), amount: amount, buyerName: buyer, packing: packing.value, packingTile: packingTile, run: run),
          ShipMode.meetup => _SellerMeetupInfo(key: const ValueKey('meetup'), agreementId: agreementId, buyerName: buyer),
        },
      ],
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({required this.icon, required this.title, required this.subtitle, required this.selected, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: selected ? const Color(0xFF030551) : const Color(0xFFE6E8EB), width: 2),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              child: Column(children: [
                PhosphorIcon(icon, size: 24, color: const Color(0xFF030551)),
                const Gap(6),
                Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
                const Gap(6),
                Text(subtitle, textAlign: TextAlign.center, maxLines: 2, style: const TextStyle(fontSize: 10, height: 1.3, color: Color(0xFF6D716D))),
              ]),
            ),
          ),
        ),
      );
}

/// Shown under a form's button: the server's error in red, or what is still missing in grey.
class ShipFormNote extends StatelessWidget {
  const ShipFormNote({super.key, this.error, this.missing});
  final String? error, missing;
  @override
  Widget build(BuildContext context) {
    final text = error ?? missing;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(text, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: error != null ? AppColors.error : AppColors.grey800)),
    );
  }
}

// ---------------------------------------------------------------- Courier

const _sizes = <(String, double, List<double>)>[
  ('S', 1, [20, 15, 10]),
  ('M', 3.5, [35, 25, 20]),
  ('L', 8, [50, 40, 30]),
];

class _CourierForm extends HookConsumerWidget {
  const _CourierForm({super.key, required this.agreementId, required this.packing, required this.packingTile, required this.run});
  final String agreementId;
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = useState(true);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitSegments<bool>(
        items: [(true, tr.shipBookInCleer, null), (false, tr.shipBookedAlready, null)],
        value: book.value,
        onChanged: (v) => book.value = v,
      ),
      const Gap(14),
      if (book.value)
        _CourierBooking(agreementId: agreementId, packing: packing, packingTile: packingTile, run: run)
      else
        _CourierWaybill(packing: packing, packingTile: packingTile, run: run),
    ]);
  }
}

class _CourierBooking extends HookConsumerWidget {
  const _CourierBooking({required this.agreementId, required this.packing, required this.packingTile, required this.run});
  final String agreementId;
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pickup = useTextEditingController();
    final dropoff = useTextEditingController();
    final buyerPhone = useTextEditingController();
    final size = useState('S');
    final weight = useTextEditingController();
    final dims = [useTextEditingController(), useTextEditingController(), useTextEditingController()];
    final quotes = useState<List<CourierQuote>?>(null);
    final picked = useState<CourierQuote?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    for (final c in [pickup, dropoff, weight, ...dims]) {
      useListenable(c);
    }
    void reset() {
      if (quotes.value != null) {
        quotes.value = null;
        picked.value = null;
      }
    }

    useEffect(() {
      final all = [pickup, dropoff, buyerPhone, weight, ...dims];
      for (final c in all) {
        c.addListener(reset);
      }
      return () {
        for (final c in all) {
          c.removeListener(reset);
        }
      };
    }, const []);

    final custom = size.value == 'X';
    final preset = _sizes.where((s) => s.$1 == size.value).firstOrNull;
    final kg = custom ? double.tryParse(weight.text) : preset?.$2;
    final lwh = custom ? dims.map((c) => double.tryParse(c.text)).toList() : preset?.$3.map<double?>((v) => v).toList();
    final sizeOk = kg != null && kg >= 0.1 && kg <= 50 && lwh != null && lwh.every((v) => v != null && v >= 1 && v <= 200);
    final missing = pickup.text.trim().isEmpty
        ? tr.shipNeedsPickup
        : dropoff.text.trim().isEmpty
            ? tr.shipNeedsDropoff
            : !sizeOk
                ? tr.shipNeedsSize
                : quotes.value != null && picked.value == null
                    ? tr.shipPickACourier
                    : picked.value != null && packing.isEmpty
                        ? tr.shipNeedsPackingPhoto
                        : null;

    Map<String, dynamic> place(TextEditingController c, [String? phone]) =>
        {'name': c.text.trim(), 'address': c.text.trim(), if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim()};

    Future<void> getQuotes() async {
      busy.value = true;
      error.value = null;
      final r = await ref.read(deliveryRepositoryProvider).action(agreementId, 'quotes', {
        'pickup': place(pickup),
        'dropoff': place(dropoff, buyerPhone.text),
        'weightKg': kg,
        'dimensions': {'length': lwh![0], 'width': lwh[1], 'height': lwh[2]},
      });
      if (!context.mounted) return;
      busy.value = false;
      r.fold((m) {
        final list = ((m['quotes'] as List?) ?? []).map((q) => CourierQuote.fromJson(Map<String, dynamic>.from(q))).toList()
          ..sort((a, b) => a.price.compareTo(b.price));
        quotes.value = list;
        picked.value = list.isEmpty ? null : list.first;
        if (list.isEmpty) error.value = tr.noCourierCoversThisRouteRight;
      }, (f) => error.value = failureText(f));
    }

    final list = quotes.value ?? const <CourierQuote>[];
    final cheapest = list.isEmpty ? null : list.first;
    final timed = list.where((q) => q.etaHours != null).toList()..sort((a, b) => a.etaHours!.compareTo(b.etaHours!));
    final fastest = timed.length > 1 && timed.first != cheapest ? timed.first : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: pickup, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.pickupAddress)),
      const Gap(8),
      TextField(controller: dropoff, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.buyerSDeliveryAddress)),
      const Gap(8),
      TextField(controller: buyerPhone, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.buyerSPhoneForTheCourier)),
      const Gap(14),
      KitLabel(tr.shipSize),
      KitChips(children: [
        for (final (k, label) in [('S', tr.shipSizeSmall), ('M', tr.shipSizeMedium), ('L', tr.shipSizeLarge), ('X', tr.shipSizeExact)])
          KitChip(label: label, selected: size.value == k, onTap: busy.value ? null : () { reset(); size.value = k; }),
      ]),
      if (custom) ...[
        const Gap(10),
        Row(children: [
          for (final (i, label) in [tr.shipWeightKg, tr.courierParcelLength, tr.courierParcelWidth, tr.courierParcelHeight].indexed) ...[
            if (i > 0) const Gap(6),
            Expanded(
              child: TextField(
                controller: i == 0 ? weight : dims[i - 1],
                enabled: !busy.value,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: InputDecoration(labelText: label),
              ),
            ),
          ],
        ]),
      ],
      if (list.isNotEmpty) ...[
        const Gap(14),
        KitLabel(tr.shipChooseCourier),
        for (final q in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _QuoteTile(
              quote: q,
              tag: q == cheapest ? tr.shipCheapest : q == fastest ? tr.shipFastest : null,
              selected: picked.value == q,
              onTap: busy.value ? null : () => picked.value = q,
            ),
          ),
        KitBanner(text: tr.shipCourierFeeNote, tone: KitTone.info),
      ],
      if (picked.value != null) ...[const Gap(12), packingTile],
      const Gap(14),
      if (picked.value == null)
        KitPrimaryButton(label: tr.getPrices, busy: busy.value, navy: true, onPressed: missing == null ? getQuotes : null)
      else
        KitPrimaryButton(
          label: tr.shipBookPickup(picked.value!.provider, naira(picked.value!.price)),
          busy: busy.value,
          onPressed: missing == null
              ? () async {
                  busy.value = true;
                  error.value = null;
                  final failure = await run('bookCourier', {'quoteToken': picked.value!.quoteToken});
                  if (!context.mounted) return;
                  busy.value = false;
                  error.value = failure;
                }
              : null,
        ),
      ShipFormNote(error: error.value, missing: busy.value ? null : missing),
    ]);
  }
}

class _QuoteTile extends StatelessWidget {
  const _QuoteTile({required this.quote, required this.selected, required this.onTap, this.tag});
  final CourierQuote quote;
  final bool selected;
  final VoidCallback? onTap;
  final String? tag;
  @override
  Widget build(BuildContext context) {
    final words = quote.provider.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty ? '?' : words.length == 1 ? words.first.substring(0, words.first.length.clamp(1, 2)).toUpperCase() : (words[0][0] + words[1][0]).toUpperCase();
    final eta = quote.etaHours == null
        ? null
        : quote.etaHours! <= 12
            ? tr.shipEtaSameDay
            : tr.shipEtaDays((quote.etaHours! / 24).ceil());
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: selected ? AppColors.secondary : AppColors.outline, width: selected ? 2 : 1)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(11)),
                child: Text(initials, style: context.typo.labelMedium.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w700)),
              ),
              const Gap(10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(quote.provider, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
                    if (tag != null) ...[const Gap(6), KitPill(tag!, tone: KitTone.good)],
                  ]),
                  Text([quote.serviceName, if (eta != null) eta].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                ]),
              ),
              const Gap(8),
              Text(naira(quote.price), style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
            ]),
          ),
        ),
      ),
    );
  }
}

const _carriers = ['GIG', 'Kwik', 'Sendbox', 'DHL', 'Red Star'];

class _CourierWaybill extends HookWidget {
  const _CourierWaybill({required this.packing, required this.packingTile, required this.run});
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;

  @override
  Widget build(BuildContext context) {
    final carrier = useState<String?>('GIG');
    final other = useTextEditingController();
    final waybill = useTextEditingController();
    final busy = useState(false);
    final error = useState<String?>(null);
    useListenable(other);
    useListenable(waybill);
    final name = carrier.value ?? other.text.trim();
    final number = waybill.text.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final missing = name.length < 2
        ? tr.shipNeedsCourierName
        : !RegExp(r'^[A-Z0-9][A-Z0-9-]{3,39}$').hasMatch(number)
            ? tr.shipNeedsWaybill
            : packing.isEmpty
                ? tr.shipNeedsPackingPhoto
                : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.courier),
      KitChips(children: [
        for (final c in _carriers) KitChip(label: c, selected: carrier.value == c, onTap: busy.value ? null : () => carrier.value = c),
        KitChip(label: tr.shipOtherCourier, selected: carrier.value == null, onTap: busy.value ? null : () => carrier.value = null),
      ]),
      if (carrier.value == null) ...[
        const Gap(10),
        TextField(controller: other, enabled: !busy.value, maxLength: 50, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipCourierName, counterText: '')),
      ],
      const Gap(10),
      TextField(
        controller: waybill,
        enabled: !busy.value,
        autocorrect: false,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(labelText: tr.waybillNumber, helperText: tr.shipWaybillHelp(name.isEmpty ? tr.courier : name)),
      ),
      const Gap(12),
      packingTile,
      const Gap(14),
      KitPrimaryButton(
        label: tr.markAsShipped,
        busy: busy.value,
        onPressed: missing == null
            ? () async {
                busy.value = true;
                error.value = null;
                final failure = await run('attachDomesticTracking', {'carrier': name, 'trackingNumber': number});
                if (!context.mounted) return;
                busy.value = false;
                error.value = failure;
              }
            : null,
      ),
      ShipFormNote(error: error.value, missing: busy.value ? null : missing),
      const Gap(4),
      Center(
        child: TextButton.icon(
          icon: PhosphorIcon(PhosphorIconsBold.airplaneTilt, size: 16),
          label: Text(tr.addOverseasTracking),
          onPressed: busy.value
              ? null
              : () => showDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => OverseasTrackingDialog(onSave: (payload) async {
                      final failure = await run('attachInternationalTracking', payload);
                      if (failure != null) throw failure;
                    }),
                  ),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- Bus

const _busCompanies = ['GUO', 'ABC', 'Chisco', 'Peace Mass', 'God is Good', 'Young Shall Grow', 'Libra', 'Efex', 'Ifesinachi', 'Cross Country', 'Okeyson'];

class _BusForm extends HookConsumerWidget {
  const _BusForm({super.key, required this.amount, required this.buyerName, required this.packing, required this.packingTile, required this.run});
  final double amount;
  final String buyerName;
  final List<String> packing;
  final Widget packingTile;
  final Future<String?> Function(String, Map<String, dynamic>) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final company = useState<String?>('GUO');
    final other = useTextEditingController();
    final driver = useTextEditingController();
    final origin = useTextEditingController();
    final dest = useTextEditingController();
    final plate = useTextEditingController();
    final agent = useTextEditingController();
    final waybill = useTextEditingController();
    final slip = useState<String?>(null);
    final video = useState<String?>(null);
    final uploading = useState<String?>(null);
    final busy = useState(false);
    final error = useState<String?>(null);
    for (final c in [other, dest, plate, waybill]) {
      useListenable(c);
    }
    final private = company.value == null;
    final name = private ? other.text.trim() : company.value!;

    Future<void> upload(String what, Future<void> Function() f) async {
      uploading.value = what;
      error.value = null;
      try {
        await f();
      } catch (e) {
        if (context.mounted) error.value = failureText(e);
      } finally {
        if (context.mounted) uploading.value = null;
      }
    }

    final missing = name.isEmpty
        ? tr.shipNeedsBusCompany
        : dest.text.trim().isEmpty
            ? tr.shipNeedsDestinationPark
            : waybill.text.trim().isEmpty
                ? tr.shipNeedsWaybill
                : slip.value == null
                    ? tr.shipNeedsWaybillSlip
                    : packing.isEmpty
                        ? tr.shipNeedsPackingPhoto
                        : null;
    final destName = dest.text.trim().isEmpty ? tr.shipThePark : dest.text.trim();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.busCompany),
      KitChips(children: [
        for (final c in _busCompanies) KitChip(label: c, selected: company.value == c, onTap: busy.value ? null : () => company.value = c),
        KitChip(label: tr.shipOtherBus, icon: PhosphorIconsBold.plus, selected: private, onTap: busy.value ? null : () => company.value = null),
      ]),
      const Gap(4),
      Text(tr.shipBusAnySize, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      if (private) ...[
        const Gap(10),
        TextField(controller: other, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipBusName)),
        const Gap(8),
        TextField(controller: driver, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.shipDriverPhone, prefixText: '+234 ')),
      ],
      const Gap(10),
      Row(children: [
        Expanded(child: TextField(controller: origin, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipFromPark))),
        const Gap(8),
        Expanded(child: TextField(controller: dest, enabled: !busy.value, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.shipToPark))),
      ]),
      const Gap(8),
      Row(children: [
        Expanded(child: TextField(controller: plate, enabled: !busy.value, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: tr.shipBusPlate, hintText: 'LSR-482-XA'))),
        const Gap(8),
        Expanded(child: TextField(controller: agent, enabled: !busy.value, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.shipAgentPhone))),
      ]),
      const Gap(8),
      TextField(controller: waybill, enabled: !busy.value, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: tr.waybillNumber)),
      const Gap(12),
      KitProofTile(
        icon: PhosphorIconsBold.receipt,
        title: slip.value == null ? tr.shipWaybillSlipPhoto : tr.shipWaybillSlipAdded,
        subtitle: tr.shipWaybillSlipHelp,
        done: slip.value != null,
        busy: uploading.value == 'slip',
        onTap: uploading.value != null
            ? null
            : () => upload('slip', () async {
                  final k = await pickAndUploadPhotos(context, ref, scope: 'waybill', max: 1);
                  if (k != null && k.isNotEmpty) slip.value = k.first;
                }),
      ),
      const Gap(8),
      packingTile,
      const Gap(8),
      KitProofTile(
        icon: PhosphorIconsBold.videoCamera,
        title: video.value == null ? tr.shipPackingVideoRecommended : tr.shipPackingVideoAdded,
        subtitle: tr.oneTakeShowTheItemWorking,
        done: video.value != null,
        busy: uploading.value == 'video',
        onTap: uploading.value != null
            ? null
            : () => upload('video', () async {
                  final v = await ImagePicker().pickVideo(source: ImageSource.camera, maxDuration: const Duration(minutes: 2));
                  if (v != null) video.value = await ref.uploadProof(v, folder: 'deliveries', scope: 'packing-video');
                }),
      ),
      const Gap(12),
      KitBanner(text: tr.shipBusHowItWorks(buyerName, destName), tone: KitTone.info, icon: PhosphorIconsFill.bus),
      if (amount > 300000) ...[
        const Gap(8),
        KitBanner(text: tr.shipBusHighValue(buyerName), tone: KitTone.bad),
      ],
      const Gap(14),
      KitPrimaryButton(
        label: tr.shipConfirmBusDropOff,
        busy: busy.value,
        onPressed: missing == null && uploading.value == null
            ? () async {
                busy.value = true;
                error.value = null;
                final failure = await run('registerBus', {
                  'busCompany': name,
                  'originPark': origin.text.trim(),
                  'destinationPark': dest.text.trim(),
                  'waybillNumber': waybill.text.trim(),
                  'waybillPhotoKey': slip.value,
                  if (video.value != null) 'packingVideoKey': video.value,
                  if (plate.text.trim().isNotEmpty) 'busPlate': plate.text.trim(),
                  if (driver.text.trim().isNotEmpty) 'driverPhone': driver.text.trim(),
                  if (agent.text.trim().isNotEmpty) 'agentPhone': agent.text.trim(),
                });
                if (!context.mounted) return;
                busy.value = false;
                error.value = failure;
              }
            : null,
      ),
      ShipFormNote(error: error.value, missing: busy.value ? null : missing),
    ]);
  }
}

// ---------------------------------------------------------------- Meetup (seller)

/// At a meetup the handover code releases the money at once, so only the buyer may set one up.
class _SellerMeetupInfo extends StatelessWidget {
  const _SellerMeetupInfo({super.key, required this.agreementId, required this.buyerName});
  final String agreementId, buyerName;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const KitIconBox(PhosphorIconsFill.handshake),
              const Gap(12),
              Expanded(child: Text(tr.shipMeetupBuyerSets(buyerName), style: context.typo.titleSmall.copyWith(color: AppColors.grey1000))),
            ]),
            const Gap(10),
            Text(tr.shipMeetupBuyerSetsWhy, style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.45)),
            KitRule(tr.shipMeetupStep1(buyerName), tone: KitTone.info),
            KitRule(tr.shipMeetupStep2, tone: KitTone.good),
            KitRule(tr.shipMeetupStep3, tone: KitTone.warn),
          ]),
        ),
        const Gap(14),
        KitPrimaryButton(
          label: tr.shipMessageBuyer(buyerName),
          icon: PhosphorIconsBold.chatText,
          navy: true,
          onPressed: () => AgreementChatRoute(id: agreementId).push(context),
        ),
      ]);
}
