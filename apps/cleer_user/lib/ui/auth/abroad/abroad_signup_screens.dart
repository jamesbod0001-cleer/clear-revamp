import 'dart:async';

import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/ui/common/pickers.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/data/countries.dart';
import 'package:cleer_core/data/nigerian_banks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// v6 · F4 sign-up from abroad. Flow (routes in HANDOFF v6):
///   AbroadDetailsScreen → CreatePassword (existing; signs up with abroadSignup.cognitoAttributes)
///   → VerifyPhoneNumber (existing; code arrives by WhatsApp or email) → VerifyIdentityScreen (NIN/BVN + selfie)
///   → BankCheckScreen → SecureDeviceScreen → RegistrationSuccess.
const _ink = Color(0xFF1C211C), _sub = Color(0xFF575C57), _muted = Color(0xFF6D716D), _navy = Color(0xFF030551), _mint = Color(0xFF60E491);

class _Shell extends StatelessWidget {
  const _Shell({required this.step, required this.title, required this.subtitle, required this.children, required this.cta, this.onCta, this.below});
  final int step;
  final String title, subtitle, cta;
  final List<Widget> children;
  final VoidCallback? onCta;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white, elevation: 0, scrolledUnderElevation: 0,
          actions: [Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: Text('Step $step of 6', style: const TextStyle(fontSize: 13, color: _muted))))],
          bottom: PreferredSize(preferredSize: const Size.fromHeight(8), child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
            child: Row(children: [for (var i = 1; i <= 6; i++) Expanded(child: Container(height: 4, margin: EdgeInsets.only(right: i < 6 ? 4 : 0), decoration: BoxDecoration(color: i <= step ? _navy : const Color(0xFFE2E3E4), borderRadius: BorderRadius.circular(4))))]),
          )),
        ),
        body: SafeArea(child: ListView(padding: const EdgeInsets.fromLTRB(18, 22, 18, 24), children: [
          Text(title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600, letterSpacing: -.5, height: 1.15, color: _ink)),
          const SizedBox(height: 8),
          Text(subtitle, style: const TextStyle(fontSize: 14, height: 1.5, color: _sub)),
          const SizedBox(height: 16),
          ...children,
        ])),
        bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 12), child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: double.infinity, height: 52, child: FilledButton(
            onPressed: onCta,
            style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: const Color(0xFF04190C), disabledBackgroundColor: const Color(0xFFCCCDCC), disabledForegroundColor: const Color(0xFF848784), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            child: Text(cta),
          )),
          if (below != null) Padding(padding: const EdgeInsets.only(top: 10), child: below),
        ]))),
      );
}

InputDecoration _field(String hint) => InputDecoration(
      hintText: hint, filled: true, fillColor: const Color(0xFFF2F3F2),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E3E4))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E3E4))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF8799BB), width: 2)),
    );

Widget _label(String t) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF424742))));
Widget _hint(String t) => Padding(padding: const EdgeInsets.only(top: 6), child: Text(t, style: const TextStyle(fontSize: 12, color: _muted)));

/// Step 1 · country, foreign number, email, code channel.
class AbroadDetailsScreen extends HookConsumerWidget {
  const AbroadDetailsScreen({super.key, required this.onContinue, required this.onUseNigerianNumber});
  final VoidCallback onContinue, onUseNigerianNumber;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(abroadSignupProvider) ?? const AbroadSignup();
    final n = ref.read(abroadSignupProvider.notifier);
    useEffect(() { if (ref.read(abroadSignupProvider) == null) Future.microtask(n.start); return null; }, const []);
    final phone = useTextEditingController(text: s.phone), email = useTextEditingController(text: s.email);
    final c = s.country;
    return _Shell(
      step: 1, title: 'Signing up from abroad',
      subtitle: 'No Nigerian number needed. Your NIN or BVN and a Nigerian bank account in your name prove it’s you.',
      cta: 'Continue', onCta: s.isValid ? onContinue : null,
      below: TextButton(onPressed: () { n.cancel(); onUseNigerianNumber(); }, child: const Text('Have a Nigerian number? Use it instead')),
      children: [
        _label('Where do you live now?'),
        CountryField(iso: s.countryIso, onChanged: (iso) => n.update((x) => x.copyWith(countryIso: iso))),
        const SizedBox(height: 16),
        _label('Your phone number'),
        Row(children: [
          InkWell(
            onTap: () async { final p = await showCountryPicker(context); if (p != null) n.update((x) => x.copyWith(countryIso: p.iso)); },
            child: Container(height: 52, padding: const EdgeInsets.symmetric(horizontal: 12), decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE2E3E4)), borderRadius: BorderRadius.circular(10)),
              child: Row(children: [Text(c.flag), const SizedBox(width: 6), Text(c.dial, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))])),
          ),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: phone, keyboardType: TextInputType.phone, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)], decoration: _field('7700 900123'), onChanged: (v) => n.update((x) => x.copyWith(phone: v)))),
        ]),
        _hint('For WhatsApp codes and alerts. We never send SMS abroad.'),
        const SizedBox(height: 16),
        _label('Email'),
        TextField(controller: email, keyboardType: TextInputType.emailAddress, autocorrect: false, decoration: _field('you@example.com'), onChanged: (v) => n.update((x) => x.copyWith(email: v))),
        _hint('Your backup for codes, plus receipts and statements.'),
        const SizedBox(height: 16),
        _label('Where should codes go?'),
        for (final ch in OtpChannel.values)
          RadioListTile<OtpChannel>(
            value: ch, groupValue: s.channel, onChanged: (v) => n.update((x) => x.copyWith(channel: v)), contentPadding: EdgeInsets.zero,
            title: Text(ch == OtpChannel.whatsapp ? 'WhatsApp' : 'Email', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(ch == OtpChannel.whatsapp ? 'To ${c.dial} ${s.phone.isEmpty ? '…' : s.phone} · works on Wi-Fi' : 'To ${s.email.isEmpty ? 'your email' : s.email}'),
            secondary: PhosphorIcon(ch == OtpChannel.whatsapp ? PhosphorIcons.whatsappLogo(PhosphorIconsStyle.fill) : PhosphorIcons.envelopeSimple(PhosphorIconsStyle.fill), color: ch == OtpChannel.whatsapp ? const Color(0xFF005833) : const Color(0xFF365287)),
          ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFEBF1FC), border: Border.all(color: const Color(0xFFC2CBDE)), borderRadius: BorderRadius.circular(12)),
          child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('You’ll need', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _navy)),
            SizedBox(height: 8),
            _Need('Your NIN or BVN'), _Need('A Nigerian bank account in your name'), _Need('A phone with Face ID or fingerprint'),
          ]),
        ),
      ],
    );
  }
}

class _Need extends StatelessWidget {
  const _Need(this.t);
  final String t;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [
        PhosphorIcon(PhosphorIcons.checkCircle(PhosphorIconsStyle.bold), size: 16, color: const Color(0xFF1D3B75)),
        const SizedBox(width: 8), Expanded(child: Text(t, style: const TextStyle(fontSize: 13, color: Color(0xFF1D3B75)))),
      ]));
}

/// Step 4 · ₦50 bank check. Polls status every 4s after "I've sent ₦50" (webhook updates the BankCheck).
class BankCheckScreen extends HookConsumerWidget {
  const BankCheckScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bank = useState<NgBank?>(null);
    final started = useState<BankCheckStart?>(null);
    final status = useState('IDLE'); // IDLE | STARTING | WAITING | MATCHED | MISMATCH | EXPIRED
    final detail = useState<Map<String, dynamic>>({});
    final error = useState<String?>(null);
    final timer = useRef<Timer?>(null);
    useEffect(() => () => timer.value?.cancel(), const []);

    Future<void> start(NgBank b) async {
      bank.value = b; status.value = 'STARTING'; error.value = null;
      try { started.value = await startBankCheck(ref, bank: b); status.value = 'IDLE'; }
      catch (e) { error.value = failureText(e); status.value = 'IDLE'; }
    }

    void poll() {
      timer.value?.cancel();
      status.value = 'WAITING';
      var tries = 0;
      timer.value = Timer.periodic(const Duration(seconds: 4), (t) async {
        tries++;
        try {
          final r = await bankCheckStatus(ref, started.value!.id);
          final st = r['status'] as String? ?? 'PENDING';
          if (st != 'PENDING') { t.cancel(); detail.value = r; status.value = st; }
          else if (tries >= 75) { t.cancel(); status.value = 'IDLE'; error.value = 'We haven’t seen your ₦50 yet. Transfers can take a few minutes; tap “I’ve sent ₦50” again to keep checking.'; }
        } catch (_) {}
      });
    }

    final s = started.value, st = status.value;
    final matched = st == 'MATCHED';
    return _Shell(
      step: 4, title: 'Prove your Nigerian bank',
      subtitle: 'Instead of an SMS to a Nigerian number, send ₦${CleerRules.bankCheckAmount} from an account in your name. We match it to your verified name and refund it straight away.',
      cta: matched ? 'Continue' : st == 'WAITING' ? 'Checking…' : 'I’ve sent ₦${CleerRules.bankCheckAmount}',
      onCta: matched ? onDone : (s != null && st == 'IDLE') ? poll : null,
      children: [
        _label('Which bank will you send from?'),
        BankField(bank: bank.value, onChanged: start),
        const SizedBox(height: 16),
        if (s != null)
          Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFE6E8EB)), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              _xfer(context, 'Send', '₦${s.amount}', copy: false),
              _xfer(context, 'To account', s.accountNumber, copy: true),
              _xfer(context, 'Bank', '${s.accountBank} · ${s.accountName}', copy: false),
              _xfer(context, 'Narration', s.reference, copy: true, last: true),
            ]),
          ),
        if (st == 'STARTING') const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        if (st == 'WAITING') _note(PhosphorIcons.circleNotch(PhosphorIconsStyle.bold), 'Looking for your ₦${CleerRules.bankCheckAmount}…', const Color(0xFFF2F3F2), const Color(0xFF424742)),
        if (matched) _note(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), '${detail.value['senderAccountName'] ?? ''}\n${detail.value['bankName'] ?? bank.value?.name ?? ''} ••${detail.value['last4'] ?? ''} matches your verified name. It’s now your payout bank, and the ₦${CleerRules.bankCheckAmount} is on its way back.', const Color(0xFFEEFDF3), const Color(0xFF005833)),
        if (st == 'MISMATCH') ...[
          _note(PhosphorIcons.xCircle(PhosphorIconsStyle.fill), '${detail.value['senderAccountName'] ?? 'That account'} isn’t in your name, so we’ve refunded it. Send from an account in your own name.', const Color(0xFFFBEEF2), const Color(0xFF9F1B1D)),
          TextButton(onPressed: () { if (bank.value != null) start(bank.value!); }, child: const Text('Try again')),
        ],
        if (st == 'EXPIRED') TextButton(onPressed: () { if (bank.value != null) start(bank.value!); }, child: const Text('This check expired · start a new one')),
        if (error.value != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error.value!, style: const TextStyle(fontSize: 13, color: Color(0xFF9F1B1D)))),
      ],
    );
  }

  Widget _xfer(BuildContext context, String l, String v, {required bool copy, bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: Color(0xFFF0F1F3)))),
        child: Row(children: [
          SizedBox(width: 96, child: Text(l, style: const TextStyle(fontSize: 12, color: _muted))),
          Expanded(child: Text(v, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFamily: copy ? 'JetBrains Mono' : null))),
          if (copy) TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: v.replaceAll(' ', ''))); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$l copied'))); }, child: const Text('Copy')),
        ]),
      );

  Widget _note(PhosphorIconData icon, String text, Color bg, Color fg) => Container(
        margin: const EdgeInsets.only(top: 14), padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [PhosphorIcon(icon, color: fg, size: 22), const SizedBox(width: 10), Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.45, color: fg)))]),
      );
}

/// Step 5 · Face ID / fingerprint required (replaces SMS for log-in + releases), plus account rules.
class SecureDeviceScreen extends HookConsumerWidget {
  const SecureDeviceScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(abroadSignupProvider) ?? const AbroadSignup();
    final on = useState(false);
    final busy = useState(false);
    final Country c = s.country;
    Future<void> enrol() async {
      busy.value = true;
      try {
        final svc = ref.read(biometricServiceProvider);
        final ok = await svc.isAvailable() && await svc.unlock(reason: 'Use Face ID to log in and release money');
        if (ok) { await svc.setEnabled(true); ref.invalidate(biometricEnabledProvider); }
        on.value = ok;
        if (!ok && context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Face ID or fingerprint is needed to continue')));
      } finally { busy.value = false; }
    }
    final rules = [
      (PhosphorIcons.chatCircleText(PhosphorIconsStyle.bold), 'Codes by ${s.channel == OtpChannel.whatsapp ? 'WhatsApp' : 'email'}', 'Never SMS. Face ID covers log-in and releases.'),
      (PhosphorIcons.gauge(PhosphorIconsStyle.bold), '₦1m account limit', 'Add CAC business registration to raise it to ₦20m.'),
      (PhosphorIcons.hourglassMedium(PhosphorIconsStyle.bold), '24h hold on your first payout', 'The usual rule for any new payout bank, so a takeover can’t drain it.'),
      (PhosphorIcons.globeHemisphereWest(PhosphorIconsStyle.bold), 'Log-ins from ${c.name} are normal for you', 'We won’t flag them as suspicious.'),
      (PhosphorIcons.clock(PhosphorIconsStyle.bold), 'Deadlines in your time too', 'Inspection windows show your local time next to Lagos time.'),
      (PhosphorIcons.userFocus(PhosphorIconsStyle.bold), 'Trusted person on the ground', 'Let family or a friend in Nigeria receive and check deliveries.'),
    ];
    return _Shell(
      step: 5, title: 'Lock it to this phone', subtitle: 'Face ID replaces SMS for log-in and releases, so it works anywhere in the world.',
      cta: 'Continue', onCta: on.value ? onDone : null,
      children: [
        InkWell(
          onTap: on.value || busy.value ? null : enrol,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: on.value ? const Color(0xFFEEFDF3) : Colors.white, border: Border.all(color: on.value ? const Color(0xFFBFF5D3) : _navy, width: 1.5), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              PhosphorIcon(PhosphorIcons.scanSmiley(PhosphorIconsStyle.duotone), size: 28, color: _navy),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(on.value ? 'Face ID is on' : 'Set up Face ID', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const Text('Needed before your first release', style: TextStyle(fontSize: 12, color: _muted)),
              ])),
              busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : PhosphorIcon(on.value ? PhosphorIcons.checkCircle(PhosphorIconsStyle.fill) : PhosphorIcons.caretRight(PhosphorIconsStyle.bold), color: on.value ? const Color(0xFF3B935C) : _navy),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        const Text('YOUR DIASPORA ACCOUNT', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: Color(0xFF848784))),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFE6E8EB)), borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            for (var i = 0; i < rules.length; i++)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: Color(0xFFF0F1F3)))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  PhosphorIcon(rules[i].$1, size: 20, color: const Color(0xFF365287)),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(rules[i].$2, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    Text(rules[i].$3, style: const TextStyle(fontSize: 12, height: 1.4, color: _muted)),
                  ])),
                ]),
              ),
          ]),
        ),
      ],
    );
  }
}
