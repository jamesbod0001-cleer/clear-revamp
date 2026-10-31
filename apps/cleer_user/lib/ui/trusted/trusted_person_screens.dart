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
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// v6 · F6 trusted person on the ground.
final _ink = AppColors.grey1000, _muted = AppColors.grey600, _navy = AppColors.secondary, _mint = AppColors.primary, _red = AppColors.error;
final _rels = {'PARENT': tr.parent, 'SIBLING': tr.sibling, 'SPOUSE': tr.spouse, 'FRIEND': tr.friend, 'OTHER': tr.issueReasonOther};

/// Shown on agreement details (buyer, physical goods, funded/pending delivery).
class TrustedPersonCard extends ConsumerWidget {
  TrustedPersonCard({super.key, required this.agreement, required this.onSetup});
  final Agreement agreement;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tp = ref.watch(trustedPersonProvider(agreement.id!));
    return tp.when(
      loading: () => SizedBox.shrink(),
      error: (_, __) => SizedBox.shrink(),
      data: (t) {
        if (t == null) {
          return _Box(onTap: onSetup, child: Row(children: [
            _Ico(PhosphorIcons.userFocus(PhosphorIconsStyle.fill), AppColors.infoLight, _navy),
            SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.notInNigeriaRightNow, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(tr.letSomeoneYouTrustReceiveAnd, style: TextStyle(fontSize: 12, color: _muted)),
            ])),
            PhosphorIcon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), color: AppColors.grey400),
          ]));
        }
        final status = switch (t.status) {
          'APPROVED' => (t.canRelease ? tr.checkedItAndReleasedTheMoney('${t.firstName}') : tr.checkedItAndSaysItS('${t.firstName}'), false),
          'REPORTED' => (tr.reportedMoneyStaysLocked('${t.firstName}', '${t.reportReason ?? tr.aProblem}'), true),
          'OPENED' => (tr.openedTheLink('${t.firstName}'), false),
          _ => (null, false),
        };
        return _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(radius: 19, backgroundColor: AppColors.successLight, child: Text(t.name.split(' ').map((w) => w.isEmpty ? '' : w[0]).take(2).join().toUpperCase(), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.success))),
            SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.receivesChecksIt('${t.firstName}', '${(_rels[t.relationship] ?? tr.issueReasonOther).toLowerCase()}'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text(tr.smsLinkSentToa7220('${t.canRelease ? tr.canReleaseTheMoneyForYou('${t.firstName}') : tr.youReleaseAfterApproves('${t.firstName}')}', '${t.phoneLast4}'), style: TextStyle(fontSize: 12, color: _muted)),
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
    final busy = useState(false);
    useListenable(name); useListenable(phone);
    final digits = phone.text.replaceAll(RegExp(r'\D'), '');
    final ok = name.text.trim().length > 1 && digits.length == 10 && RegExp(r'^[789]').hasMatch(digits);

    Future<void> save() async {
      busy.value = true;
      try {
        await saveTrustedPerson(ref, agreementId: agreement.id!, name: name.text.trim(), phone10: digits, relationship: rel.value, canReport: canReport.value, canRelease: canRelease.value, update: existing != null);
        if (context.mounted) { _snack(context, tr.smsLinkSentTo('${name.text.trim().split(' ').first}')); Navigator.of(context).pop(); }
      } catch (e) { if (context.mounted) _snack(context, failureText(e)); }
      finally { busy.value = false; }
    }

    Widget perm(String t, String d, bool v, ValueChanged<bool>? on) => SwitchListTile.adaptive(
        value: v, onChanged: on, activeTrackColor: AppColors.green700, contentPadding: EdgeInsets.symmetric(horizontal: 14),
        title: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)), subtitle: Text(d, style: TextStyle(fontSize: 12, color: _muted)));

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.trustedPersonOnTheGround)),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Text(tr.theyReceiveTheCheckItAnd('${agreement.description}'), style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.grey700)),
        SizedBox(height: 16),
        _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.theirFullName, hintText: tr.eGFolasadeBakare)),
          SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(11)],
              decoration: InputDecoration(labelText: tr.theirNigerianNumber, prefixText: '🇳🇬 +234  ', hintText: '802 345 6789', helperText: existing != null ? tr.reEnterTheirNumberToUpdate('${existing.phoneLast4}') : null)),
          SizedBox(height: 12),
          Text(tr.theyAreYour, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in _rels.entries)
              ChoiceChip(label: Text(e.value), selected: rel.value == e.key, onSelected: (_) => rel.value = e.key, showCheckmark: false, selectedColor: _navy,
                  labelStyle: TextStyle(color: rel.value == e.key ? Colors.white : _ink, fontWeight: FontWeight.w600)),
          ]),
        ])),
        SizedBox(height: 16),
        Text(tr.whatTheyCanDo, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: AppColors.grey500)),
        SizedBox(height: 8),
        _Box(pad: EdgeInsets.zero, child: Column(children: [
          perm(tr.receiveItAndGiveTheHandover, tr.neededSoTheRiderCanHand, true, null),
          Divider(height: 1),
          perm(tr.checkItAndReportAProblem, tr.theirPhotosCountAsYourEvidence, canReport.value, (v) => canReport.value = v),
          Divider(height: 1),
          perm(tr.releaseTheMoneyForMe, tr.offTheyApproveYouReleaseWith, canRelease.value, (v) => canRelease.value = v),
        ])),
        SizedBox(height: 16),
        Container(
          padding: EdgeInsets.all(12), decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhosphorIcon(PhosphorIcons.eyeSlash(PhosphorIconsStyle.fill), size: 18, color: AppColors.blue800), SizedBox(width: 10),
            Expanded(child: Text(tr.noAppNeededWeSendThem, style: TextStyle(fontSize: 12, height: 1.45, color: AppColors.blue800))),
          ]),
        ),
        SizedBox(height: 20),
        SizedBox(height: 52, child: FilledButton(
          onPressed: ok && !busy.value ? save : null,
          style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: AppColors.green1000, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          child: busy.value ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(tr.sendThemTheLink, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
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
    final reporting = useState(false);
    final reason = useState<String?>(null);
    final photos = useState<List<String>>([]);

    Future<void> run(String action, [Map<String, dynamic> p = const {}]) async {
      busy.value = true; error.value = null;
      try { view.value = await TrustedLinkApi.call(token, action, p); }
      on TrustedLinkError catch (e) { error.value = e.message; }
      catch (_) { error.value = tr.somethingWentWrongPleaseTryAgain; }
      finally { busy.value = false; }
    }

    useEffect(() { run('view'); return null; }, []);

    Future<void> addPhoto() async {
      final f = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 80);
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

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(child: v == null
          ? Center(child: error.value != null ? Padding(padding: const EdgeInsets.all(24), child: Text(error.value!, textAlign: TextAlign.center)) : const CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 28), children: [
              Row(children: [PhosphorIcon(PhosphorIcons.sealCheck(PhosphorIconsStyle.fill), size: 14, color: AppColors.success), const SizedBox(width: 6), Text(tr.cleerProtectedDelivery, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.success))]),
              const SizedBox(height: 6),
              Text(tr.hi('${v['firstName']}'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(tr.askedYouToReceiveTheFrom('${owner}', '${v['item']}', '${v['sellerFirstName'] ?? tr.theSeller}', '${amount}'), style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.grey800)),
              const SizedBox(height: 14),
              if (done) _Box(child: Column(children: [
                PhosphorIcon(status == 'REPORTED' ? PhosphorIcons.warningCircle(PhosphorIconsStyle.fill) : PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), size: 40, color: status == 'REPORTED' ? _red : AppColors.green700),
                const SizedBox(height: 8),
                Text(status == 'REPORTED' ? tr.reportSentTo('${owner}') : v['canRelease'] == true ? tr.doneReleased('${amount}') : tr.thanks('${v['firstName']}'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(status == 'REPORTED' ? tr.theMoneyStaysLockedKeepThe : v['canRelease'] == true ? tr.theSellerHasBeenPaidGot('${owner}') : tr.weVeToldItArrivedAnd('${owner}'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: AppColors.grey800)),
              ]))
              else if (!reporting.value) ...[
                _Box(pad: EdgeInsets.zero, child: Column(children: [
                  Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 6), child: Row(children: [
                    Expanded(child: Text(tr.t1CheckItBeforeYouGive, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                    Text(checks.length == 3 ? tr.allGood : tr.of3('${checks.length}'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted)),
                  ])),
                  for (final e in items.entries)
                    CheckboxListTile(value: checks.contains(e.key), onChanged: busy.value ? null : (on) => run('check', {'key': e.key, 'on': on == true}), title: Text(e.value, style: const TextStyle(fontSize: 14)), controlAffinity: ListTileControlAffinity.leading, activeColor: AppColors.green700),
                ])),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(14)),
                  child: Column(children: [
                    Text(tr.t2HandoverCodeForTheRider, style: TextStyle(fontSize: 13, color: AppColors.blue200)),
                    const SizedBox(height: 6),
                    Text(v['handoverCode'] as String? ?? '••••••', style: TextStyle(fontFamily: tr.jetbrainsMono, fontSize: 32, fontWeight: FontWeight.w600, letterSpacing: 4, color: Colors.white)),
                    const SizedBox(height: 8),
                    if (v['handoverCode'] == null)
                      FilledButton(onPressed: busy.value ? null : () { if (checks.length < 3) { error.value = tr.tickAll3ChecksBeforeYou; } else { run('revealCode'); } }, style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: AppColors.green1000), child: Text(tr.showCode))
                    else
                      Text(tr.readItToTheRiderOnly, style: TextStyle(fontSize: 12, color: AppColors.blue200)),
                  ]),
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
                  for (final r in [tr.wrongItem, tr.damaged, tr.missingParts, tr.doesnTWork])
                    ChoiceChip(label: Text(r), selected: reason.value == r, onSelected: (_) => reason.value = r, showCheckmark: false, selectedColor: _red, labelStyle: TextStyle(color: reason.value == r ? Colors.white : _ink)),
                ]),
                const SizedBox(height: 10),
                OutlinedButton.icon(onPressed: busy.value || photos.value.length >= 5 ? null : addPhoto, icon: PhosphorIcon(PhosphorIcons.camera(PhosphorIconsStyle.bold)), label: Text(photos.value.isEmpty ? tr.addPhotos : tr.photoAdded('${photos.value.length}', '${photos.value.length == 1 ? '' : 's'}'))),
                const SizedBox(height: 8),
                Text(tr.donTGiveTheCodeKeep, style: TextStyle(fontSize: 12, color: _muted)),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: busy.value || reason.value == null || photos.value.isEmpty ? null : () => run('report', {'reason': reason.value, 'photoKeys': photos.value}),
                  style: FilledButton.styleFrom(backgroundColor: _red, minimumSize: const Size(0, 48)),
                  child: Text(tr.sendReportTo('${owner}')),
                ),
                TextButton(onPressed: () => reporting.value = false, child: Text(tr.back)),
              ])),
              if (error.value != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error.value!, style: TextStyle(color: _red))),
              const SizedBox(height: 14),
              Text(tr.onlyForThisDeliveryLinkExpires, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.grey500)),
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
