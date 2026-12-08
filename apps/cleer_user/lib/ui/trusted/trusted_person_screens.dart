import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart' show webSafeMaxWidth, webSafeQuality;
import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart' show nigerianLocalDigits, isNigerianMobileLocal, nigerianMobileTypedWrong;
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/on_mint.dart';

/// v6 · F6 trusted person on the ground.
final _ink = AppColors.grey1000, _muted = AppColors.grey600, _navy = AppColors.secondary, _mint = AppColors.primary, _red = AppColors.error;
Map<String, String> get _rels => {'PARENT': tr.parent, 'SIBLING': tr.sibling, 'SPOUSE': tr.spouse, 'FRIEND': tr.friend, 'OTHER': tr.issueReasonOther};

/// What the buyer is told once their trusted person approved. "Released" only when the money really left escrow:
/// a payment on hold for a review stays put even if the trusted person was allowed to release.
String trustedApprovedText(String firstName, {required bool canRelease, required AgreementStatus agreementStatus}) => !canRelease
    ? tr.checkedItAndSaysItS(firstName)
    : agreementStatus == AgreementStatus.released || agreementStatus == AgreementStatus.processingRelease
        ? tr.checkedItAndReleasedTheMoney(firstName)
        : tr.checkedItNotReleasedYet(firstName);

/// Heading and message on the trusted person's page after they approved, from the server's own release state.
(String, String) trustedApprovedPage({required String? release, required bool canRelease, required String firstName, required String owner, required String amount}) => switch (release) {
      'PAID' => (tr.doneReleased(amount), tr.theSellerHasBeenPaidGot(owner)),
      'STARTED' => (tr.doneReleased(amount), tr.trustedReleaseStartedBody(owner)),
      _ => (tr.thanks(firstName), canRelease ? tr.trustedNotReleasedYetBody(owner) : tr.weVeToldItArrivedAnd(owner)),
    };

/// Goods have an item to receive and a handover code. On any other agreement the trusted person checks work on site.
bool _isJob(Agreement a) => a.category != AgreementCategory.physicalGoods;

/// Shown on agreement details (buyer, physical goods or on-site service, funded/pending delivery).
class TrustedPersonCard extends ConsumerWidget {
  TrustedPersonCard({super.key, required this.agreement, required this.onSetup});
  final Agreement agreement;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tp = ref.watch(trustedPersonProvider(agreement.id!));
    final job = _isJob(agreement);
    return tp.when(
      loading: () => SizedBox.shrink(),
      error: (_, __) => SizedBox.shrink(),
      data: (t) {
        if (t == null) {
          return _Box(onTap: onSetup, child: Row(children: [
            _Ico(PhosphorIconsFill.userFocus, AppColors.infoLight, _navy),
            SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.notInNigeriaRightNow, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(job ? tr.tpJobPrompt : tr.letSomeoneYouTrustReceiveAnd, style: TextStyle(fontSize: 12, color: _muted)),
            ])),
            PhosphorIcon(PhosphorIconsBold.caretRight, color: AppColors.grey400),
          ]));
        }
        final status = switch (t.status) {
          'APPROVED' => (job ? tr.tpJobCheckedLooksRight(t.firstName) : trustedApprovedText(t.firstName, canRelease: t.canRelease, agreementStatus: agreement.status), false),
          'REPORTED' => (tr.reportedMoneyStaysLocked('${t.firstName}', '${t.reportReason ?? tr.aProblem}'), true),
          'OPENED' => (tr.openedTheLink('${t.firstName}'), false),
          _ => (null, false),
        };
        return _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(radius: 19, backgroundColor: AppColors.successLight, child: Text(t.name.split(' ').map((w) => w.isEmpty ? '' : w[0]).take(2).join().toUpperCase(), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.success))),
            SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(job ? tr.tpJobChecksOnSite('${t.firstName}', '${(_rels[t.relationship] ?? tr.issueReasonOther).toLowerCase()}') : tr.receivesChecksIt('${t.firstName}', '${(_rels[t.relationship] ?? tr.issueReasonOther).toLowerCase()}'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(tr.smsLinkSentToa7220('${job ? tr.tpJobYouApprove : t.canRelease ? tr.canReleaseTheMoneyForYou('${t.firstName}') : tr.youReleaseAfterApproves('${t.firstName}')}', '${t.phoneLast4}'), style: TextStyle(fontSize: 12, color: _muted)),
            ])),
          ]),
          if (status.$1 != null) Container(
            margin: EdgeInsets.only(top: 10), padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: status.$2 ? AppColors.errorLight : AppColors.successLight, borderRadius: BorderRadius.circular(10)),
            child: Text(status.$1!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: status.$2 ? _red : AppColors.success)),
          ),
          SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: onSetup, child: Text(tr.edit))),
            SizedBox(width: 8),
            TextButton(
              onPressed: () async {
                try { await revokeTrustedPerson(ref, agreementId: agreement.id!, trustedPersonId: t.id); if (context.mounted) _snack(context, tr.trustedPersonRemovedTheirLinkNo); }
                catch (e) { if (context.mounted) _snack(context, failureText(e)); }
              },
              style: TextButton.styleFrom(foregroundColor: _red),
              child: Text(tr.remove),
            ),
          ]),
        ]));
      },
    );
  }
}

/// Route: TrustedPersonRoute (/agreements/:id/trusted)
class TrustedPersonSetupScreen extends HookConsumerWidget {
  TrustedPersonSetupScreen({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final existing = ref.watch(trustedPersonProvider(agreement.id!)).value;
    final name = useTextEditingController(text: existing?.name ?? '');
    final phone = useTextEditingController();
    final rel = useState(existing?.relationship ?? 'PARENT');
    final canReport = useState(existing?.canReport ?? true);
    final canRelease = useState(existing?.canRelease ?? false);
    final job = _isJob(agreement);
    final busy = useState(false);
    useListenable(name); useListenable(phone);
    final digits = nigerianLocalDigits(phone.text);
    final phoneOk = isNigerianMobileLocal(digits);
    final ok = name.text.trim().length > 1 && phoneOk;
    // Say what is wrong only once the number cannot be a Nigerian mobile, never while a valid one is still being typed.
    final phoneError = !phoneOk && nigerianMobileTypedWrong(phone.text) ? tr.splitPayoutInvalidPhone : null;

    Future<void> save() async {
      busy.value = true;
      try {
        await saveTrustedPerson(ref, agreementId: agreement.id!, name: name.text.trim(), phone10: digits, relationship: rel.value, canReport: canReport.value, canRelease: !job && canRelease.value, update: existing != null);
        if (context.mounted) { _snack(context, tr.smsLinkSentTo('${name.text.trim().split(' ').first}')); Navigator.of(context).pop(); }
      } catch (e) { if (context.mounted) _snack(context, failureText(e)); }
      finally { busy.value = false; }
    }

    Widget perm(String t, String d, bool v, ValueChanged<bool>? on) => SwitchListTile.adaptive(
        value: v, onChanged: on, activeTrackColor: AppColors.brandDeep, contentPadding: EdgeInsets.symmetric(horizontal: 14),
        title: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)), subtitle: Text(d, style: TextStyle(fontSize: 12, color: _muted)));

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.trustedPersonOnTheGround)),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Text(job ? tr.tpJobSetupIntro('${agreement.description}') : tr.theyReceiveTheCheckItAnd('${agreement.description}'), style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.grey700)),
        SizedBox(height: 16),
        _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.theirFullName, hintText: tr.eGFolasadeBakare)),
          SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(13)],
              decoration: InputDecoration(labelText: tr.theirNigerianNumber, prefixText: '🇳🇬 +234  ', hintText: '802 345 6789', errorText: phoneError, helperText: existing != null ? tr.reEnterTheirNumberToUpdate('${existing.phoneLast4}') : null)),
          SizedBox(height: 12),
          Text(tr.theyAreYour, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in _rels.entries)
              ChoiceChip(label: Text(e.value), selected: rel.value == e.key, onSelected: (_) => rel.value = e.key, showCheckmark: false, selectedColor: AppColors.brandTint, side: BorderSide(color: rel.value == e.key ? AppColors.brandDeep : AppColors.outline),
                  labelStyle: TextStyle(color: rel.value == e.key ? AppColors.brandDeep : _ink, fontWeight: FontWeight.w600)),
          ]),
        ])),
        SizedBox(height: 16),
        Text(tr.whatTheyCanDo, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: AppColors.grey500)),
        SizedBox(height: 8),
        _Box(pad: EdgeInsets.zero, child: Column(children: [
          if (!job) ...[
            perm(tr.receiveItAndGiveTheHandover, tr.neededSoTheRiderCanHand, true, null),
            Divider(height: 1),
          ],
          perm(tr.checkItAndReportAProblem, tr.theirPhotosCountAsYourEvidence, canReport.value, (v) => canReport.value = v),
          if (!job) ...[
            Divider(height: 1),
            perm(tr.releaseTheMoneyForMe, tr.offTheyApproveYouReleaseWith, canRelease.value, (v) => canRelease.value = v),
          ],
        ])),
        SizedBox(height: 16),
        Container(
          padding: EdgeInsets.all(12), decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhosphorIcon(PhosphorIconsFill.eyeSlash, size: 18, color: AppColors.blue800), SizedBox(width: 10),
            Expanded(child: Text(job ? tr.tpJobNoAppNeeded : tr.noAppNeededWeSendThem, style: TextStyle(fontSize: 12, height: 1.45, color: AppColors.blue800))),
          ]),
        ),
        SizedBox(height: 20),
        SizedBox(height: 52, child: FilledButton(
          onPressed: ok && !busy.value ? save : null,
          style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: AppColors.green1000, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          child: busy.value ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2)) : Text(tr.sendThemTheLink, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        )),
      ]),
    );
  }
}

/// Public route /t/:token (no sign-in). Works on Flutter web for people without the app.
class TrustedLinkScreen extends HookWidget {
  TrustedLinkScreen({super.key, required this.token});
  final String token;

  @override
  Widget build(BuildContext context) {
    final view = useState<Map<String, dynamic>?>(null);
    final error = useState<String?>(null);
    final busy = useState(false);
    final deadLink = useState(false); // the link itself is invalid or expired, as opposed to a failed load
    final reporting = useState(false);
    final reason = useState<String?>(null);
    final photos = useState<List<String>>([]);

    Future<void> run(String action, [Map<String, dynamic> p = const {}]) async {
      busy.value = true; error.value = null; deadLink.value = false;
      try { view.value = await TrustedLinkApi.call(token, action, p); }
      on TrustedLinkError catch (e) { error.value = e.message; deadLink.value = const {'NOT_FOUND', 'EXPIRED'}.contains(e.code); }
      catch (_) { error.value = tr.somethingWentWrongPleaseTryAgain; }
      finally { busy.value = false; }
    }

    useEffect(() { run('view'); return null; }, []);

    Future<void> addPhoto() async {
      final f = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: webSafeMaxWidth, imageQuality: webSafeQuality);
      if (f == null) return;
      busy.value = true;
      try {
        final up = await TrustedLinkApi.call(token, 'uploadUrl');
        final r = await http.put(Uri.parse(up['url'] as String), headers: {'Content-Type': 'image/jpeg'}, body: await f.readAsBytes());
        if (r.statusCode >= 300) throw Exception('upload');
        photos.value = [...photos.value, up['key'] as String];
      } catch (_) { error.value = tr.couldnTUploadThatPhotoTry; }
      finally { busy.value = false; }
    }

    final v = view.value;
    final checks = Set<String>.from((v?['checks'] as List?) ?? []);
    final status = v?['status'] as String? ?? '';
    final done = status == 'APPROVED' || status == 'REPORTED';
    final owner = (v?['ownerFirstName'] as String?)?.isNotEmpty == true ? v!['ownerFirstName'] as String : tr.theBuyer59ef8;
    final amount = v == null ? '' : NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0).format(v['amount'] ?? 0);
    final items = {'match': tr.itSTheItemThatWas, 'works': tr.itPowersOnAndWorks, 'damage': tr.noDamageMissingPartsOrSwaps};
    final job = v?['kind'] == 'SERVICE';
    final stage = v?['stage'] as Map?;
    final stageAmount = stage == null ? '' : NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0).format(stage['amount'] ?? 0);
    final approved = trustedApprovedPage(release: v?['release'] as String?, canRelease: v?['canRelease'] == true, firstName: '${v?['firstName'] ?? ''}', owner: owner, amount: amount);

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(child: v == null
          ? Center(child: error.value != null ? Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(error.value!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  // A dead link can't be fixed here; a failed load can simply be tried again.
                  Text(deadLink.value ? tr.trustedLinkDead : tr.trustedLinkLoadFailed, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.45, color: _muted)),
                  const SizedBox(height: 16),
                  if (!deadLink.value) ...[DeadEndAction(label: tr.tryAgain, filled: true, onPressed: () => run('view')), const SizedBox(height: 6)],
                  const GoToCleerButton(),
                ])) : const CircularProgressIndicator(color: AppColors.brandDeep))
          : ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 28), children: [
              Row(children: [PhosphorIcon(PhosphorIconsFill.sealCheck, size: 14, color: AppColors.success), const SizedBox(width: 6), Text(job ? tr.tpJobHeader : tr.cleerProtectedDelivery, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.success))]),
              const SizedBox(height: 6),
              Text(tr.hi('${v['firstName']}'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              // A parcel sent abroad: the receiver sees the parcel and its tracking, never the price or who sold it.
              if (v['abroad'] == true) ...[
                Text(tr.abroadReceiverIntro('${owner}', '${v['item']}'), style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.grey800)),
                if (v['trackingUrl'] is String) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.parse(v['trackingUrl'] as String), mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(tr.abroadTrackParcel('${v['waybillNumber'] ?? ''}')),
                  ),
                ],
                const SizedBox(height: 8),
                Text(tr.abroadReceiverDuties, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
              ] else
                Text(job ? tr.tpJobAsked('${owner}', '${v['item']}', '${(v['sellerFirstName'] as String?)?.isNotEmpty == true ? v['sellerFirstName'] : tr.theSeller}', '${amount}') : tr.askedYouToReceiveTheFrom('${owner}', '${v['item']}', '${v['sellerFirstName'] ?? tr.theSeller}', '${amount}'), style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.grey800)),
              const SizedBox(height: 14),
              if (done) _Box(child: Column(children: [
                PhosphorIcon(status == 'REPORTED' ? PhosphorIconsFill.warningCircle : PhosphorIconsFill.checkCircle, size: 40, color: status == 'REPORTED' ? _red : AppColors.green700),
                const SizedBox(height: 8),
                Text(status == 'REPORTED' ? tr.reportSentTo('${owner}') : approved.$1, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(status == 'REPORTED' ? (job ? tr.tpJobReported('${owner}') : tr.theMoneyStaysLockedKeepThe) : job ? tr.tpJobWorkConfirmed('${owner}') : approved.$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: AppColors.grey800)),
              ]))
              else if (job && !reporting.value) ...[
                if (stage != null) ...[
                  _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(tr.tpJobStageToCheck, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted)),
                    const SizedBox(height: 4),
                    Row(children: [
                      Expanded(child: Text('${stage['name']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                      Text(stageAmount, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ]),
                    if (stage['confirmed'] == true) ...[
                      const SizedBox(height: 8),
                      Text(tr.tpJobStageConfirmed('${owner}'), style: TextStyle(fontSize: 13, height: 1.45, color: AppColors.success)),
                    ],
                  ])),
                  const SizedBox(height: 12),
                ],
                Row(children: [
                  if (stage == null || stage['confirmed'] != true)
                    Expanded(child: FilledButton(onPressed: busy.value ? null : () => run('approve'), style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: AppColors.green1000, minimumSize: const Size(0, 48)), child: Text(stage == null ? tr.tpJobWorkLooksRight : tr.tpJobStageLooksRight))),
                  if (v['canReport'] == true) ...[
                    if (stage == null || stage['confirmed'] != true) const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () => reporting.value = true, style: OutlinedButton.styleFrom(foregroundColor: _red, side: BorderSide(color: _red), minimumSize: const Size(0, 48)), child: Text(tr.somethingSWrong))),
                  ],
                ]),
              ]
              else if (!reporting.value) ...[
                _Box(pad: EdgeInsets.zero, child: Column(children: [
                  Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 6), child: Row(children: [
                    Expanded(child: Text(tr.t1CheckItBeforeYouGive, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                    Text(checks.length == 3 ? tr.allGood : tr.of3('${checks.length}'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted)),
                  ])),
                  for (final e in items.entries)
                    CheckboxListTile(value: checks.contains(e.key), onChanged: busy.value ? null : (on) => run('check', {'key': e.key, 'on': on == true}), title: Text(e.value, style: const TextStyle(fontSize: 14)), controlAffinity: ListTileControlAffinity.leading, activeColor: AppColors.brandDeep),
                ])),
                const SizedBox(height: 12),
                // Only where a rider or the seller takes a code at the handover. A courier booked in Cleer, a bus or the
                // seller's own courier has none: the three checks, then "It's all fine", are enough.
                if (v['needsCode'] != false) Container(
                  padding: const EdgeInsets.all(16), decoration: HeroCard.decoration(radius: 14),
                  child: OnMint(child: Column(children: [
                    Text(tr.t2HandoverCodeForTheRider, style: TextStyle(fontSize: 13, color: AppColors.onHeroSoft)),
                    const SizedBox(height: 6),
                    Text(v['handoverCode'] as String? ?? '••••••', style: TextStyle(fontFamily: tr.jetbrainsMono, fontSize: 32, fontWeight: FontWeight.w600, letterSpacing: 4, color: AppColors.onHero)),
                    const SizedBox(height: 8),
                    if (v['handoverCode'] == null)
                      FilledButton(onPressed: busy.value ? null : () { if (checks.length < 3) { error.value = tr.tickAll3ChecksBeforeYou; } else { run('revealCode'); } }, style: FilledButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white), child: Text(tr.showCode))
                    else
                      Text(tr.readItToTheRiderOnly, style: TextStyle(fontSize: 12, color: AppColors.onHeroSoft)),
                  ])),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: FilledButton(onPressed: busy.value ? null : () => run('approve'), style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: AppColors.green1000, minimumSize: const Size(0, 48)), child: Text(tr.itSAllFine))),
                  if (v['canReport'] == true) ...[
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () => reporting.value = true, style: OutlinedButton.styleFrom(foregroundColor: _red, side: BorderSide(color: _red), minimumSize: const Size(0, 48)), child: Text(tr.somethingSWrong))),
                  ],
                ]),
              ] else _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr.whatSWrong, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final r in job ? [tr.tpJobNotDone, tr.tpJobPoorQuality, tr.tpJobNotAsAgreed, tr.tpJobWrongMaterials] : [tr.wrongItem, tr.damaged, tr.missingParts, tr.doesnTWork])
                    ChoiceChip(label: Text(r), selected: reason.value == r, onSelected: (_) => reason.value = r, showCheckmark: false, selectedColor: _red, labelStyle: TextStyle(color: reason.value == r ? Colors.white : _ink)),
                ]),
                const SizedBox(height: 10),
                OutlinedButton.icon(onPressed: busy.value || photos.value.length >= 5 ? null : addPhoto, icon: PhosphorIcon(PhosphorIconsBold.camera), label: Text(photos.value.isEmpty ? tr.addPhotos : tr.photoAdded('${photos.value.length}', '${photos.value.length == 1 ? '' : 's'}'))),
                const SizedBox(height: 8),
                Text(job ? tr.tpJobReportHint('${owner}') : tr.donTGiveTheCodeKeep, style: TextStyle(fontSize: 12, color: _muted)),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: busy.value || reason.value == null || photos.value.isEmpty ? null : () => run('report', {'reason': reason.value, 'photoKeys': photos.value}),
                  style: FilledButton.styleFrom(backgroundColor: _red, foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
                  child: Text(tr.sendReportTo('${owner}')),
                ),
                TextButton(onPressed: () => reporting.value = false, child: Text(tr.back)),
              ])),
              if (error.value != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error.value!, style: TextStyle(color: _red))),
              const SizedBox(height: 14),
              Text(job ? tr.tpJobFooter : tr.onlyForThisDeliveryLinkExpires, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.grey500)),
            ])),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.child, this.onTap, this.pad = const EdgeInsets.all(14)});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets pad;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: AppColors.border)), clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: pad, child: child)),
      );
}

class _Ico extends StatelessWidget {
  const _Ico(this.icon, this.bg, this.fg);
  final PhosphorIconData icon;
  final Color bg, fg;
  @override
  Widget build(BuildContext context) => Container(width: 38, height: 38, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)), child: PhosphorIcon(icon, size: 20, color: fg));
}

void _snack(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
