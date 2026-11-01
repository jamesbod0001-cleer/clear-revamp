import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:async';

import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/ui/common/pickers.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/data/countries.dart';
import 'package:cleer_core/data/nigerian_banks.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// v6 · F4 sign-up from abroad. Flow (routes in HANDOFF v6):
///   AbroadDetailsScreen → CreatePassword (existing; signs up with abroadSignup.cognitoAttributes)
///   → VerifyPhoneNumber (existing; code arrives by WhatsApp or email) → VerifyIdentityScreen (NIN/BVN + selfie)
///   → BankCheckScreen → SecureDeviceScreen → RegistrationSuccess.
const _ink = AppColors.grey1000, _sub = AppColors.grey700, _muted = AppColors.grey600, _navy = AppColors.secondary, _mint = AppColors.primary;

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
          actions: [Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: Text(tr.stepOf6('$step'), style: const TextStyle(fontSize: 13, color: _muted))))],
          bottom: PreferredSize(preferredSize: const Size.fromHeight(8), child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
            child: Row(children: [for (var i = 1; i <= 6; i++) Expanded(child: Container(height: 4, margin: EdgeInsets.only(right: i < 6 ? 4 : 0), decoration: BoxDecoration(color: i <= step ? _navy : AppColors.outline, borderRadius: BorderRadius.circular(4))))]),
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
            style: FilledButton.styleFrom(backgroundColor: _mint, foregroundColor: AppColors.green1000, disabledBackgroundColor: AppColors.grey200, disabledForegroundColor: AppColors.grey500, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            child: Text(cta),
          )),
          if (below != null) Padding(padding: const EdgeInsets.only(top: 10), child: below),
        ]))),
      );
}

InputDecoration _field(String hint) => InputDecoration(
      hintText: hint, filled: true, fillColor: AppColors.grayComponent,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.outline)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.outline)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.blue400, width: 2)),
    );

Widget _label(String t) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey800)));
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
    final first = useTextEditingController(text: s.firstName), last = useTextEditingController(text: s.lastName);
    final busy = useState(false);
    final c = s.country;
    // Creates the Cognito account (codes go by WhatsApp or email through the custom sender) and opens the code screen.
    Future<void> signUp() async {
      busy.value = true;
      try {
        final r = await ref.read(authUseCaseProvider.notifier).signUp(SignUpParams(
              firstName: s.firstName.trim(), lastName: s.lastName.trim(), phoneNumber: s.e164, email: s.email.trim(), otpChannel: s.otpChannelValue,
            ));
        if (!context.mounted) return;
        r.fold(
          (ok) => ok.when(
            success: () => CreatePasswordRoute(phoneNumber: s.e164).push(context),
            confirmationRequired: (destination, medium) => VerifyPhoneRoute(
              $extra: VerificationDetails(username: s.e164, destination: s.channel == OtpChannel.email ? s.email.trim() : destination, deliveryMedium: medium),
            ).push(context),
          ),
          (f) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(getAuthErrorMessage(f, context)))),
        );
      } finally {
        busy.value = false;
      }
    }
    return _Shell(
      step: 1, title: tr.signingUpFromAbroad,
      subtitle: tr.noNigerianNumberNeededYourNin,
      cta: busy.value ? tr.sendingYourCode : tr.continueText, onCta: s.isValid && !busy.value ? signUp : null,
      below: TextButton(onPressed: () { n.cancel(); onUseNigerianNumber(); }, child: Text(tr.haveANigerianNumberUseIt)),
      children: [
        _label(tr.yourName),
        Row(children: [
          Expanded(child: TextField(controller: first, textCapitalization: TextCapitalization.words, decoration: _field(tr.firstNameHint), onChanged: (v) => n.update((x) => x.copyWith(firstName: v)))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: last, textCapitalization: TextCapitalization.words, decoration: _field(tr.lastNameHint), onChanged: (v) => n.update((x) => x.copyWith(lastName: v)))),
        ]),
        const SizedBox(height: 16),
        _label(tr.whereDoYouLiveNow),
        CountryField(iso: s.countryIso, onChanged: (iso) => n.update((x) => x.copyWith(countryIso: iso))),
        const SizedBox(height: 16),
        _label(tr.yourPhoneNumber),
        Row(children: [
          InkWell(
            onTap: () async { final p = await showCountryPicker(context); if (p != null) n.update((x) => x.copyWith(countryIso: p.iso)); },
            child: Container(height: 52, padding: const EdgeInsets.symmetric(horizontal: 12), decoration: BoxDecoration(border: Border.all(color: AppColors.outline), borderRadius: BorderRadius.circular(10)),
              child: Row(children: [Text(c.flag), const SizedBox(width: 6), Text(c.dial, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))])),
          ),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: phone, keyboardType: TextInputType.phone, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)], decoration: _field('7700 900123'), onChanged: (v) => n.update((x) => x.copyWith(phone: v)))),
        ]),
        _hint(tr.forWhatsappCodesAndAlertsWe),
        const SizedBox(height: 16),
        _label(tr.email),
        TextField(controller: email, keyboardType: TextInputType.emailAddress, autocorrect: false, decoration: _field('you@example.com'), onChanged: (v) => n.update((x) => x.copyWith(email: v))),
        _hint(tr.yourBackupForCodesPlusReceipts),
        const SizedBox(height: 16),
        _label(tr.whereShouldCodesGo),
        for (final ch in OtpChannel.values)
          RadioListTile<OtpChannel>(
            value: ch, groupValue: s.channel, onChanged: (v) => n.update((x) => x.copyWith(channel: v)), contentPadding: EdgeInsets.zero,
            title: Text(ch == OtpChannel.whatsapp ? tr.whatsapp : tr.email, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(ch == OtpChannel.whatsapp ? tr.toWorksOnWiFi(c.dial, s.phone.isEmpty ? '…' : s.phone) : tr.to5c4ce(s.email.isEmpty ? tr.yourEmail : s.email)),
            secondary: PhosphorIcon(ch == OtpChannel.whatsapp ? PhosphorIcons.whatsappLogo(PhosphorIconsStyle.fill) : PhosphorIcons.envelopeSimple(PhosphorIconsStyle.fill), color: ch == OtpChannel.whatsapp ? AppColors.success : AppColors.blue700),
          ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AppColors.infoLight, border: Border.all(color: AppColors.blue200), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.youLlNeed, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _navy)),
            SizedBox(height: 8),
            _Need(tr.yourNinOrBvn), _Need(tr.aNigerianBankAccountInYour), _Need(tr.aPhoneWithFaceIdOr),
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
        PhosphorIcon(PhosphorIcons.checkCircle(PhosphorIconsStyle.bold), size: 16, color: AppColors.blue800),
        const SizedBox(width: 8), Expanded(child: Text(t, style: const TextStyle(fontSize: 13, color: AppColors.blue800))),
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
          else if (tries >= 75) { t.cancel(); status.value = 'IDLE'; error.value = tr.weHavenTSeenYour50; }
        } catch (_) {}
      });
    }

    final s = started.value, st = status.value;
    final matched = st == 'MATCHED';
    return _Shell(
      step: 4, title: tr.proveYourNigerianBank,
      subtitle: tr.insteadOfAnSmsToA('${CleerRules.bankCheckAmount}'),
      cta: matched ? tr.continueText : st == 'WAITING' ? tr.checking : tr.iVeSent('${CleerRules.bankCheckAmount}'),
      onCta: matched ? onDone : (s != null && st == 'IDLE') ? poll : null,
      children: [
        _label(tr.whichBankWillYouSendFrom),
        BankField(bank: bank.value, onChanged: start),
        const SizedBox(height: 16),
        if (s != null)
          Container(
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              _xfer(context, tr.send, '₦${s.amount}', copy: false),
              _xfer(context, tr.toAccount, s.accountNumber, copy: true),
              _xfer(context, tr.bank, '${s.accountBank} · ${s.accountName}', copy: false),
              _xfer(context, tr.narration, s.reference, copy: true, last: true),
            ]),
          ),
        if (st == 'STARTING') const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        if (st == 'WAITING') _note(PhosphorIcons.circleNotch(PhosphorIconsStyle.bold), tr.lookingForYour('${CleerRules.bankCheckAmount}'), AppColors.grayComponent, AppColors.grey800),
        if (matched) _note(PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), tr.matchesYourVerifiedNameItS('${detail.value['senderAccountName'] ?? ''}', '${detail.value['bankName'] ?? bank.value?.name ?? ''}', '${detail.value['last4'] ?? ''}', '${CleerRules.bankCheckAmount}'), AppColors.successLight, AppColors.success),
        if (st == 'MISMATCH') ...[
          _note(PhosphorIcons.xCircle(PhosphorIconsStyle.fill), tr.isnTInYourNameSo('${detail.value['senderAccountName'] ?? tr.thatAccount}'), AppColors.errorLight, AppColors.error),
          TextButton(onPressed: () { if (bank.value != null) start(bank.value!); }, child: Text(tr.tryAgain)),
        ],
        if (st == 'EXPIRED') TextButton(onPressed: () { if (bank.value != null) start(bank.value!); }, child: Text(tr.thisCheckExpiredStartANew)),
        if (error.value != null) ...[
          _note(PhosphorIcons.warningCircle(PhosphorIconsStyle.fill), error.value!, AppColors.errorLight, AppColors.error),
          if (s == null) ...[
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr.weCouldntStartTheBankCheck, style: TextStyle(fontSize: 12, color: _muted))),
            Center(child: TextButton(onPressed: onDone, child: Text(tr.doThisLater))),
          ],
        ],
      ],
    );
  }

  Widget _xfer(BuildContext context, String l, String v, {required bool copy, bool last = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: AppColors.surfaceSoft))),
        child: Row(children: [
          SizedBox(width: 96, child: Text(l, style: const TextStyle(fontSize: 12, color: _muted))),
          Expanded(child: Text(v, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFamily: copy ? tr.jetbrainsMono : null))),
          if (copy) TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: v.replaceAll(' ', ''))); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$l copied'))); }, child: Text(tr.copy)),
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
    final available = useState<bool?>(null);
    useEffect(() {
      ref.read(biometricServiceProvider).isAvailable().then((v) => available.value = v).catchError((_) => available.value = false);
      return null;
    }, const []);
    final Country c = s.country;
    Future<void> enrol() async {
      busy.value = true;
      try {
        final svc = ref.read(biometricServiceProvider);
        final ok = await svc.isAvailable() && await svc.unlock(reason: tr.useFaceIdToLogIn);
        if (ok) { await svc.setEnabled(true); ref.invalidate(biometricEnabledProvider); }
        on.value = ok;
        if (!ok && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.faceIdOrFingerprintIsNeeded)));
      } finally { busy.value = false; }
    }
    final rules = [
      (PhosphorIcons.chatCircleText(PhosphorIconsStyle.bold), tr.codesBy(s.channel == OtpChannel.whatsapp ? tr.whatsapp : 'email'), tr.neverSmsFaceIdCoversLog),
      (PhosphorIcons.gauge(PhosphorIconsStyle.bold), tr.t1mAccountLimit, tr.addCacBusinessRegistrationToRaise),
      (PhosphorIcons.hourglassMedium(PhosphorIconsStyle.bold), tr.t24hHoldOnYourFirstPayout, tr.theUsualRuleForAnyNew),
      (PhosphorIcons.globeHemisphereWest(PhosphorIconsStyle.bold), tr.logInsFromAreNormalFor(c.name), tr.weWonTFlagThemAs),
      (PhosphorIcons.clock(PhosphorIconsStyle.bold), tr.deadlinesInYourTimeToo, tr.inspectionWindowsShowYourLocalTime),
      (PhosphorIcons.userFocus(PhosphorIconsStyle.bold), tr.trustedPersonOnTheGround, tr.letFamilyOrAFriendIn),
    ];
    return _Shell(
      step: 5, title: tr.lockItToThisPhone, subtitle: tr.faceIdReplacesSmsForLog,
      cta: tr.continueText, onCta: on.value || available.value == false ? onDone : null,
      children: [
        if (available.value == false)
          Container(
            margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.infoLight, borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PhosphorIcon(PhosphorIcons.info(PhosphorIconsStyle.fill), color: AppColors.blue800, size: 22),
              const SizedBox(width: 10),
              Expanded(child: Text(tr.biometricsNotAvailableHere, style: const TextStyle(fontSize: 13, color: AppColors.blue800))),
            ]),
          ),
        InkWell(
          onTap: on.value || busy.value ? null : enrol,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: on.value ? AppColors.successLight : Colors.white, border: Border.all(color: on.value ? AppColors.green200 : _navy, width: 1.5), borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              PhosphorIcon(PhosphorIcons.scanSmiley(PhosphorIconsStyle.duotone), size: 28, color: _navy),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(on.value ? tr.faceIdIsOn : tr.setUpFaceId, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                Text(tr.neededBeforeYourFirstRelease, style: TextStyle(fontSize: 12, color: _muted)),
              ])),
              busy.value ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : PhosphorIcon(on.value ? PhosphorIcons.checkCircle(PhosphorIconsStyle.fill) : PhosphorIcons.caretRight(PhosphorIconsStyle.bold), color: on.value ? AppColors.green700 : _navy),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        Text(tr.yourDiasporaAccount, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .7, color: AppColors.grey500)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(color: Colors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            for (var i = 0; i < rules.length; i++)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: AppColors.surfaceSoft))),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  PhosphorIcon(rules[i].$1, size: 20, color: AppColors.blue700),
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
