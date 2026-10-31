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
const _ink = Color(0xFF1C211C), _muted = Color(0xFF6D716D), _navy = Color(0xFF030551), _mint = Color(0xFF60E491), _red = Color(0xFF9F1B1D);
const _rels = {'PARENT': 'Parent', 'SIBLING': 'Sibling', 'SPOUSE': 'Spouse', 'FRIEND': 'Friend', 'OTHER': 'Other'};

/// Shown on agreement details (buyer, physical goods, funded/pending delivery).
class TrustedPersonCard extends ConsumerWidget {
  const TrustedPersonCard({super.key, required this.agreement, required this.onSetup});
  final Agreement agreement;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tp = ref.watch(trustedPersonProvider(agreement.id!));
    return tp.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (t) {
        if (t == null) {
          return _Box(onTap: onSetup, child: Row(children: [
            _Ico(PhosphorIcons.userFocus(PhosphorIconsStyle.fill), const Color(0xFFEBF1FC), _navy),
            const SizedBox(width: 12),
            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Not in Nigeria right now?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text('Let someone you trust receive and check it for you', style: TextStyle(fontSize: 12, color: _muted)),
            ])),
            PhosphorIcon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), color: const Color(0xFF9B9E9B)),
          ]));
        }
        final status = switch (t.status) {
          'APPROVED' => (t.canRelease ? '${t.firstName} checked it and released the money' : '${t.firstName} checked it and says it’s fine · release when ready', false),
          'REPORTED' => ('${t.firstName} reported: ${t.reportReason ?? 'a problem'} · money stays locked', true),
          'OPENED' => ('${t.firstName} opened the link', false),
          _ => (null, false),
        };
        return _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(radius: 19, backgroundColor: const Color(0xFFEEFDF3), child: Text(t.name.split(' ').map((w) => w.isEmpty ? '' : w[0]).take(2).join().toUpperCase(), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF005833)))),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${t.firstName} (${(_rels[t.relationship] ?? 'Other').toLowerCase()}) receives & checks it', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Text('${t.canRelease ? '${t.firstName} can release the money for you' : 'You release after ${t.firstName} approves'} · SMS link sent to ••${t.phoneLast4}', style: const TextStyle(fontSize: 12, color: _muted)),
            ])),
          ]),
          if (status.$1 != null) Container(
            margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: status.$2 ? const Color(0xFFFBEEF2) : const Color(0xFFEEFDF3), borderRadius: BorderRadius.circular(10)),
            child: Text(status.$1!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: status.$2 ? _red : const Color(0xFF005833))),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: onSetup, child: const Text('Edit'))),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () async {
                try { await revokeTrustedPerson(ref, agreementId: agreement.id!, trustedPersonId: t.id); if (context.mounted) _snack(context, 'Trusted person removed · their link no longer works'); }
                catch (e) { if (context.mounted) _snack(context, failureText(e)); }
              },
              style: TextButton.styleFrom(foregroundColor: _red),
              child: const Text('Remove'),
            ),
          ]),
        ]));
      },
    );
  }
}

/// Route: TrustedPersonRoute (/agreements/:id/trusted)
class TrustedPersonSetupScreen extends HookConsumerWidget {
  const TrustedPersonSetupScreen({super.key, required this.agreement});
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
        if (context.mounted) { _snack(context, 'SMS link sent to ${name.text.trim().split(' ').first}'); Navigator.of(context).pop(); }
      } catch (e) { if (context.mounted) _snack(context, failureText(e)); }
      finally { busy.value = false; }
    }

    Widget perm(String t, String d, bool v, ValueChanged<bool>? on) => SwitchListTile.adaptive(
        value: v, onChanged: on, activeTrackColor: const Color(0xFF3B935C), contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        title: Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)), subtitle: Text(d, style: const TextStyle(fontSize: 12, color: _muted)));

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(backgroundColor: const Color(0xFFF6F7F9), title: const Text('Trusted person on the ground')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Text('They receive the ${agreement.description}, check it and give the handover code. You stay in control from wherever you are.', style: const TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF575C57))),
        const SizedBox(height: 16),
        _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Their full name', hintText: 'e.g. Folasade Bakare')),
          const SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(11)],
              decoration: InputDecoration(labelText: 'Their Nigerian number', prefixText: '🇳🇬 +234  ', hintText: '802 345 6789', helperText: existing != null ? 'Re-enter their number to update the link (currently ••${existing.phoneLast4})' : null)),
          const SizedBox(height: 12),
          const Text('They are your', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in _rels.entries)
              ChoiceChip(label: Text(e.value), selected: rel.value == e.key, onSelected: (_) => rel.value = e.key, showCheckmark: false, selectedColor: _navy,
                  labelStyle: TextStyle(color: rel.value == e.key ? Colors.white : _ink, fontWeight: FontWeight.w600)),
          ]),
        ])),
        const SizedBox(height: 16),
        const Text('WHAT THEY CAN DO', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: Color(0xFF848784))),
        const SizedBox(height: 8),
        _Box(pad: EdgeInsets.zero, child: Column(children: [
          perm('Receive it and give the handover code', 'Needed so the rider can hand it over', true, null),
          const Divider(height: 1),
          perm('Check it and report a problem', 'Their photos count as your evidence', canReport.value, (v) => canReport.value = v),
          const Divider(height: 1),
          perm('Release the money for me', 'Off: they approve, you release with one tap', canRelease.value, (v) => canRelease.value = v),
        ])),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFEBF1FC), borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhosphorIcon(PhosphorIcons.eyeSlash(PhosphorIconsStyle.fill), size: 18, color: const Color(0xFF1D3B75)), const SizedBox(width: 10),
            const Expanded(child: Text('No app needed: we send them an SMS link. They only see this one delivery, never your balance, bank or other transactions.', style: TextStyle(fontSize: 12, height: 1.45, color: Color(0xFF1D3B75)))),
          ]),
        ),
        const SizedBox(height: 20),
        SizedBox(height: 52, child: FilledButton(
          onPressed: ok && !busy.value ? save : null,
          style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: const Color(0xFF04190C), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          child: busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Send them the link', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        )),
      ]),
    );
  }
}

/// Public route /t/:token (no sign-in). Works on Flutter web for people without the app.
class TrustedLinkScreen extends HookWidget {
  const TrustedLinkScreen({super.key, required this.token});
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
      catch (_) { error.value = 'Something went wrong. Please try again.'; }
      finally { busy.value = false; }
    }

    useEffect(() { run('view'); return null; }, const []);

    Future<void> addPhoto() async {
      final f = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, imageQuality: 80);
      if (f == null) return;
      busy.value = true;
      try {
        final up = await TrustedLinkApi.call(token, 'uploadUrl');
        final r = await http.put(Uri.parse(up['url'] as String), headers: {'Content-Type': 'image/jpeg'}, body: await f.readAsBytes());
        if (r.statusCode >= 300) throw Exception('upload');
        photos.value = [...photos.value, up['key'] as String];
      } catch (_) { error.value = 'Couldn’t upload that photo. Try again.'; }
      finally { busy.value = false; }
    }

    final v = view.value;
    final checks = Set<String>.from((v?['checks'] as List?) ?? const []);
    final status = v?['status'] as String? ?? '';
    final done = status == 'APPROVED' || status == 'REPORTED';
    final owner = (v?['ownerFirstName'] as String?)?.isNotEmpty == true ? v!['ownerFirstName'] as String : 'The buyer';
    final amount = v == null ? '' : NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0).format(v['amount'] ?? 0);
    const items = {'match': 'It’s the item that was ordered', 'works': 'It powers on and works', 'damage': 'No damage, missing parts or swaps'};

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      body: SafeArea(child: v == null
          ? Center(child: error.value != null ? Padding(padding: const EdgeInsets.all(24), child: Text(error.value!, textAlign: TextAlign.center)) : const CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 28), children: [
              Row(children: [PhosphorIcon(PhosphorIcons.sealCheck(PhosphorIconsStyle.fill), size: 14, color: const Color(0xFF005833)), const SizedBox(width: 6), const Text('Cleer · protected delivery', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF005833)))]),
              const SizedBox(height: 6),
              Text('Hi ${v['firstName']}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text('$owner asked you to receive the ${v['item']} from ${v['sellerFirstName'] ?? 'the seller'} ($amount, held safely by Cleer). Check it, then give the rider the code.', style: const TextStyle(fontSize: 14, height: 1.5, color: Color(0xFF424742))),
              const SizedBox(height: 14),
              if (done) _Box(child: Column(children: [
                PhosphorIcon(status == 'REPORTED' ? PhosphorIcons.warningCircle(PhosphorIconsStyle.fill) : PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), size: 40, color: status == 'REPORTED' ? _red : const Color(0xFF3B935C)),
                const SizedBox(height: 8),
                Text(status == 'REPORTED' ? 'Report sent to $owner' : v['canRelease'] == true ? 'Done · $amount released' : 'Thanks, ${v['firstName']}!', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(status == 'REPORTED' ? 'The money stays locked. Keep the item safe until you hear from Cleer.' : v['canRelease'] == true ? 'The seller has been paid. $owner got a receipt.' : 'We’ve told $owner it arrived and looks right.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: Color(0xFF424742))),
              ]))
              else if (!reporting.value) ...[
                _Box(pad: EdgeInsets.zero, child: Column(children: [
                  Padding(padding: const EdgeInsets.fromLTRB(14, 12, 14, 6), child: Row(children: [
                    const Expanded(child: Text('1 · Check it before you give the code', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                    Text(checks.length == 3 ? 'All good ✓' : '${checks.length} of 3', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted)),
                  ])),
                  for (final e in items.entries)
                    CheckboxListTile(value: checks.contains(e.key), onChanged: busy.value ? null : (on) => run('check', {'key': e.key, 'on': on == true}), title: Text(e.value, style: const TextStyle(fontSize: 14)), controlAffinity: ListTileControlAffinity.leading, activeColor: const Color(0xFF3B935C)),
                ])),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(14)),
                  child: Column(children: [
                    const Text('2 · Handover code for the rider', style: TextStyle(fontSize: 13, color: Color(0xFFC2CBDE))),
                    const SizedBox(height: 6),
                    Text(v['handoverCode'] as String? ?? '••••••', style: const TextStyle(fontFamily: 'JetBrains Mono', fontSize: 32, fontWeight: FontWeight.w600, letterSpacing: 4, color: Colors.white)),
                    const SizedBox(height: 8),
                    if (v['handoverCode'] == null)
                      FilledButton(onPressed: busy.value ? null : () { if (checks.length < 3) { error.value = 'Tick all 3 checks before you show the code.'; } else { run('revealCode'); } }, style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: const Color(0xFF04190C)), child: const Text('Show code'))
                    else
                      const Text('Read it to the rider only once you have the item', style: TextStyle(fontSize: 12, color: Color(0xFFC2CBDE))),
                  ]),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: FilledButton(onPressed: busy.value ? null : () => run('approve'), style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: const Color(0xFF04190C), minimumSize: const Size(0, 48)), child: const Text('It’s all fine'))),
                  if (v['canReport'] == true) ...[
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () => reporting.value = true, style: OutlinedButton.styleFrom(foregroundColor: _red, side: const BorderSide(color: _red), minimumSize: const Size(0, 48)), child: const Text('Something’s wrong'))),
                  ],
                ]),
              ] else _Box(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('What’s wrong?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final r in const ['Wrong item', 'Damaged', 'Missing parts', 'Doesn’t work'])
                    ChoiceChip(label: Text(r), selected: reason.value == r, onSelected: (_) => reason.value = r, showCheckmark: false, selectedColor: _red, labelStyle: TextStyle(color: reason.value == r ? Colors.white : _ink)),
                ]),
                const SizedBox(height: 10),
                OutlinedButton.icon(onPressed: busy.value || photos.value.length >= 5 ? null : addPhoto, icon: PhosphorIcon(PhosphorIcons.camera(PhosphorIconsStyle.bold)), label: Text(photos.value.isEmpty ? 'Add photos' : '${photos.value.length} photo${photos.value.length == 1 ? '' : 's'} added ✓')),
                const SizedBox(height: 8),
                const Text('Don’t give the code. Keep the item or hand it back to the rider. The money stays locked.', style: TextStyle(fontSize: 12, color: _muted)),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: busy.value || reason.value == null || photos.value.isEmpty ? null : () => run('report', {'reason': reason.value, 'photoKeys': photos.value}),
                  style: FilledButton.styleFrom(backgroundColor: _red, minimumSize: const Size(0, 48)),
                  child: Text('Send report to $owner'),
                ),
                TextButton(onPressed: () => reporting.value = false, child: const Text('Back')),
              ])),
              if (error.value != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error.value!, style: const TextStyle(color: _red))),
              const SizedBox(height: 14),
              const Text('Only for this delivery · link expires after handover', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Color(0xFF848784))),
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
        color: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFE6E8EB))), clipBehavior: Clip.antiAlias,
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
