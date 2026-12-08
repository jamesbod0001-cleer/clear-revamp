import 'package:cleer/ui/auth/widgets/signup_delivery_selector.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer/ui/auth/widgets/sms_consent_dialog.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:async';

import 'package:cleer/domain/providers/v5/v5_providers.dart'
    show failureText, paymentConfigurationProvider;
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
import 'package:cleer_ui/icons/cleer_icons.dart';

/// v6 · F4 sign-up from abroad. Flow (routes in HANDOFF v6):
///   AbroadDetailsScreen → CreatePassword (existing; signs up with abroadSignup.cognitoAttributes)
///   → VerifyPhoneNumber (existing; code arrives by SMS) → VerifyIdentityScreen (NIN/BVN + selfie)
///   → BankCheckScreen → SecureDeviceScreen → RegistrationSuccess.
const _ink = AppColors.grey1000,
    _sub = AppColors.grey700,
    _muted = AppColors.grey600,
    _navy = AppColors.secondary,
    _mint = AppColors.primary;

class _Shell extends StatelessWidget {
  const _Shell({
    required this.step,
    required this.title,
    required this.subtitle,
    required this.children,
    required this.cta,
    this.onCta,
    this.below,
    this.detailsLayout = false,
  });
  final int step;
  final String title, subtitle, cta;
  final List<Widget> children;
  final VoidCallback? onCta;
  final Widget? below;
  final bool detailsLayout;

  @override
  Widget build(BuildContext context) => detailsLayout
      ? _DetailsLayout(
          title: title,
          subtitle: subtitle,
          cta: cta,
          onCta: onCta,
          below: below,
          children: children,
        )
      : Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            scrolledUnderElevation: 0,
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(
                  child: Text(
                    tr.stepOf6('$step'),
                    style: const TextStyle(fontSize: 13, color: _muted),
                  ),
                ),
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
                child: Row(
                  children: [
                    for (var i = 1; i <= 6; i++)
                      Expanded(
                        child: Container(
                          height: 4,
                          margin: EdgeInsets.only(right: i < 6 ? 4 : 0),
                          decoration: BoxDecoration(
                            color: i <= step ? _navy : AppColors.outline,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 22, 18, 24),
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -.5,
                        height: 1.15,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: _sub,
                      ),
                    ),
                    const SizedBox(height: 16),
                    ...children,
                  ],
                ),
              ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          onPressed: onCta,
                          style: FilledButton.styleFrom(
                            backgroundColor: _mint,
                            foregroundColor: AppColors.green1000,
                            disabledBackgroundColor: AppColors.cFFE4E7EC,
                            disabledForegroundColor: AppColors.grey500,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          child: Text(cta),
                        ),
                      ),
                      if (below != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: below,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
}

/// Keep the contact step together instead of stretching fields across a desktop.
class _DetailsLayout extends StatelessWidget {
  const _DetailsLayout({
    required this.title,
    required this.subtitle,
    required this.children,
    required this.cta,
    this.onCta,
    this.below,
  });
  final String title, subtitle, cta;
  final List<Widget> children;
  final VoidCallback? onCta;
  final Widget? below;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 720;
      return Scaffold(
        backgroundColor: desktop ? AppColors.surfaceMuted : Colors.white,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: ListView(
                padding: EdgeInsets.symmetric(
                  horizontal: desktop ? 24 : 20,
                  vertical: desktop ? 32 : 12,
                ),
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: _navy,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        tr.stepOf('1', '4'),
                        style: const TextStyle(color: _muted, fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (var i = 0; i < 6; i++)
                        Expanded(
                          child: Container(
                            height: 4,
                            margin: EdgeInsets.only(right: i < 5 ? 5 : 0),
                            decoration: BoxDecoration(
                              color: i == 0
                                  ? AppColors.primary
                                  : AppColors.outline,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Container(
                    padding: EdgeInsets.all(desktop ? 24 : 0),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: desktop
                          ? Border.all(color: AppColors.border)
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.successLight,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.public_rounded,
                              color: AppColors.success,
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -.5,
                            color: _navy,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: _sub,
                          ),
                        ),
                        const SizedBox(height: 24),
                        ...children,
                        const SizedBox(height: 24),
                        SizedBox(
                          height: 52,
                          child: FilledButton(
                            onPressed: onCta,
                            style: FilledButton.styleFrom(
                              backgroundColor: _mint,
                              foregroundColor: AppColors.green1000,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              textStyle: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            child: Text(cta),
                          ),
                        ),
                        if (below != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: below,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

InputDecoration _field(String hint) => InputDecoration(
  hintText: hint,
  filled: true,
  fillColor: AppColors.grayComponent,
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: AppColors.outline),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: AppColors.outline),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: AppColors.blue400, width: 2),
  ),
);

Widget _label(String t) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Text(
    t,
    style: const TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppColors.grey800,
    ),
  ),
);
Widget _error(String t) => Padding(
  padding: const EdgeInsets.only(top: 6),
  child: Text(t, style: const TextStyle(fontSize: 12, color: AppColors.error)),
);
Widget _hint(String t) => Padding(
  padding: const EdgeInsets.only(top: 6),
  child: Text(t, style: const TextStyle(fontSize: 12, color: _muted)),
);

/// Step 1 · country, foreign number, email, code channel.
class AbroadDetailsScreen extends HookConsumerWidget {
  const AbroadDetailsScreen({
    super.key,
    required this.onContinue,
    required this.onUseNigerianNumber,
  });
  final VoidCallback onContinue, onUseNigerianNumber;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(abroadSignupProvider) ?? const AbroadSignup();
    final n = ref.read(abroadSignupProvider.notifier);
    useEffect(() {
      if (ref.read(abroadSignupProvider) == null) Future.microtask(n.start);
      return null;
    }, const []);
    final phone = useTextEditingController(text: s.phone),
        email = useTextEditingController(text: s.email);
    final busy = useState(false);
    final c = s.country;
    final needsNanpReady = s.e164.startsWith('+1') || c.dial == '+1';
    final readiness = ref.watch(paymentConfigurationProvider);
    final settled = !readiness.isLoading && !readiness.hasError;
    final emailReady =
        settled && readiness.value?['emailSignupEnabled'] == true;
    final whatsappReady =
        settled && readiness.value?['whatsappOtpEnabled'] == true;
    final smsReady =
        !needsNanpReady || settled && readiness.value?['nanpSmsReady'] == true;
    final canSend = switch (s.channel) {
      OtpChannel.email => emailReady,
      OtpChannel.whatsapp => whatsappReady,
      OtpChannel.sms => smsReady,
    };
    Future<void> signUp() async {
      if (busy.value || !canSend) return;
      busy.value = true;
      try {
        final r = await ref
            .read(authUseCaseProvider.notifier)
            .signUp(
              SignUpParams(
                firstName: 'Pending',
                lastName: 'Verification',
                phoneNumber: s.e164,
                email: s.email.trim().toLowerCase(),
                otpChannel: s.otpChannelValue,
              ),
            );
        if (!context.mounted) return;
        r.fold(
          (ok) => ok.when(
            success: () async {
              final started = await ref
                  .read(authUseCaseProvider.notifier)
                  .beginVerifiedRegistration(s.e164);
              if (!context.mounted) return;
              if (started.isError()) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr.signupSessionRecovery)),
                );
                return;
              }
              CreatePasswordRoute(phoneNumber: s.e164).go(context);
            },
            confirmationRequired: (destination, medium) => VerifyPhoneRoute(
              $extra: VerificationDetails(
                username: s.e164,
                destination: destination,
                deliveryMedium: medium,
              ),
            ).push(context),
          ),
          (f) => ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(getAuthErrorMessage(f, context))),
          ),
        );
      } catch (error) {
        if (context.mounted)
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(userErrorText(error))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return _Shell(
      detailsLayout: true,
      step: 1,
      title: tr.signingUpFromAbroad,
      subtitle: tr.abroadSignupIntro,
      cta: !canSend
          ? (readiness.isLoading == true
                ? tr.signupCheckingAvailability
                : tr.signupCheckAvailability)
          : busy.value
          ? tr.sendingYourCode
          : tr.continueText,
      onCta: !canSend
          ? (readiness.isLoading == true
                ? null
                : () => ref.invalidate(paymentConfigurationProvider))
          : s.isValid && !busy.value
          ? () => s.channel == OtpChannel.sms
                ? withSmsConsent(context, signUp)
                : signUp()
          : null,
      below: Column(
        children: [
          TextButton(
            onPressed: () {
              n.cancel();
              onUseNigerianNumber();
            },
            child: Text(
              tr.haveANigerianNumberUseIt,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.outline),
          const SizedBox(height: 6),
          const SmsProgramLinks(compact: true),
        ],
      ),
      children: [
        if (!canSend) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.brandTint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.outline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      color: _navy,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        readiness.isLoading
                            ? tr.signupCheckingAvailability
                            : s.channel == OtpChannel.sms
                            ? tr.signupSmsUnavailableTitle
                            : tr.signupDeliveryUnavailable,
                        style: const TextStyle(
                          color: _navy,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  readiness.hasError == true
                      ? tr.signupConfigUnavailable
                      : readiness.isLoading == true
                      ? tr.signupCheckingMethods
                      : s.channel == OtpChannel.sms
                      ? tr.signupUsSmsPending
                      : tr.signupChooseAvailableDelivery,
                  style: const TextStyle(
                    color: _sub,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => LoginRoute().push(context),
                      child: Text(tr.logIn),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => launchUrl(
                        Uri(
                          scheme: 'mailto',
                          path: 'admin@cleerpayments.com',
                          queryParameters: {
                            'subject': 'International signup assistance',
                          },
                        ),
                      ),
                      child: Text(tr.signupContactSupport),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        _label(tr.yourPhoneNumber),
        Row(
          children: [
            Tooltip(
              message: c.name,
              child: Semantics(
                label: '${tr.abroadPhoneCountry}: ${c.name} ${c.dial}',
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final p = await showCountryPicker(context);
                    if (p != null)
                      n.update((x) => x.copyWith(countryIso: p.iso));
                  },
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.outline),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Text(
                          c.iso,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _navy,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          c.dial,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(15 - c.dial.length + 1),
                ],
                autofillHints: const [AutofillHints.telephoneNumberNational],
                decoration: _field(tr.internationalPhonePlaceholder),
                onChanged: (v) => n.update((x) => x.copyWith(phone: v)),
              ),
            ),
          ],
        ),
        if (s.phone.trim().isNotEmpty && s.e164.isEmpty)
          _error('That doesn’t look like a ${c.name} number. Enter it without the country code.')
        else
          _hint(tr.signupCountryPhoneHint(c.name)),
        const SizedBox(height: 16),
        _label(tr.email),
        TextField(
          controller: email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.done,
          decoration: _field('you@example.com'),
          onChanged: (v) => n.update((x) => x.copyWith(email: v)),
        ),
        if (s.email.trim().isNotEmpty && !RegExp(r'^\S+@\S+\.\S+$').hasMatch(s.email.trim()))
          _error('Enter a full email address, like you@example.com.')
        else
          _hint(tr.signupEmailPurpose),
        const SizedBox(height: 16),
        SignupDeliverySelector(
          value: s.channel,
          emailReady: emailReady,
          whatsappReady: whatsappReady,
          smsReady: smsReady,
          onChanged: (channel) => n.update((x) => x.copyWith(channel: channel)),
        ),
        if (s.channel == OtpChannel.email) ...[
          const SizedBox(height: 4),
          _hint(tr.signupEmailNotPhone),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            border: Border.all(color: AppColors.outline),
            borderRadius: BorderRadius.circular(12),
          ),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(
              Icons.verified_user_outlined,
              color: AppColors.secondary,
              size: 22,
            ),
            title: Text(
              tr.youLlNeed,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _navy,
              ),
            ),
            children: [
              _Need(tr.yourNinOrBvn),
              _Need(tr.aNigerianBankAccountInYour),
              _Need(tr.aPhoneWithFaceIdOr),
            ],
          ),
        ),
      ],
    );
  }
}

class _Need extends StatelessWidget {
  const _Need(this.t);
  final String t;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        PhosphorIcon(
          PhosphorIconsBold.checkCircle,
          size: 16,
          color: AppColors.blue800,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            t,
            style: const TextStyle(fontSize: 13, color: AppColors.blue800),
          ),
        ),
      ],
    ),
  );
}

/// Step 4 · ₦50 bank check. Polls status every 4s after "I've sent ₦50" (webhook updates the BankCheck).
class BankCheckScreen extends HookConsumerWidget {
  const BankCheckScreen({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bank = useState<NgBank?>(null);
    final started = useState<BankCheckStart?>(null);
    final status = useState(
      'IDLE',
    ); // IDLE | STARTING | WAITING | MATCHED | MISMATCH | EXPIRED
    final detail = useState<Map<String, dynamic>>({});
    final error = useState<String?>(null);
    final timer = useRef<Timer?>(null);
    useEffect(
      () =>
          () => timer.value?.cancel(),
      const [],
    );

    Future<void> start(NgBank b) async {
      bank.value = b;
      status.value = 'STARTING';
      error.value = null;
      try {
        started.value = await startBankCheck(ref, bank: b);
        status.value = 'IDLE';
      } catch (e) {
        error.value = failureText(e);
        status.value = 'IDLE';
      }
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
          if (st != 'PENDING') {
            t.cancel();
            detail.value = r;
            status.value = st;
          } else if (tries >= 75) {
            t.cancel();
            status.value = 'IDLE';
            error.value = tr.weHavenTSeenYour50;
          }
        } catch (_) {}
      });
    }

    final s = started.value, st = status.value;
    final matched = st == 'MATCHED';
    return _Shell(
      step: 4,
      title: tr.proveYourNigerianBank,
      subtitle: tr.insteadOfAnSmsToA('${CleerRules.bankCheckAmount}'),
      cta: matched
          ? tr.continueText
          : st == 'WAITING'
          ? tr.checking
          : tr.iVeSent('${CleerRules.bankCheckAmount}'),
      onCta: matched
          ? onDone
          : (s != null && st == 'IDLE')
          ? poll
          : null,
      children: [
        _label(tr.whichBankWillYouSendFrom),
        BankField(bank: bank.value, onChanged: start),
        const SizedBox(height: 16),
        if (s != null)
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                _xfer(context, tr.send, '₦${s.amount}', copy: false),
                _xfer(context, tr.toAccount, s.accountNumber, copy: true),
                _xfer(
                  context,
                  tr.bank,
                  '${s.accountBank} · ${s.accountName}',
                  copy: false,
                ),
                _xfer(
                  context,
                  tr.narration,
                  s.reference,
                  copy: true,
                  last: true,
                ),
              ],
            ),
          ),
        if (st == 'STARTING')
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
          ),
        if (st == 'WAITING')
          _note(
            PhosphorIconsBold.circleNotch,
            tr.lookingForYour('${CleerRules.bankCheckAmount}'),
            AppColors.grayComponent,
            AppColors.grey800,
          ),
        if (matched)
          _note(
            PhosphorIconsFill.checkCircle,
            tr.matchesYourVerifiedNameItS(
              '${detail.value['senderAccountName'] ?? ''}',
              '${detail.value['bankName'] ?? bank.value?.name ?? ''}',
              '${detail.value['last4'] ?? ''}',
              '${CleerRules.bankCheckAmount}',
            ),
            AppColors.successLight,
            AppColors.success,
          ),
        if (st == 'MISMATCH') ...[
          _note(
            PhosphorIconsFill.xCircle,
            detail.value['reason'] == 'ACCOUNT_IN_USE'
                ? tr.bankCheckAccountInUse(
                    '${detail.value['senderAccountName'] ?? tr.thatAccount}',
                    '${CleerRules.bankCheckAmount}',
                  )
                : tr.isnTInYourNameSo(
                    '${detail.value['senderAccountName'] ?? tr.thatAccount}',
                  ),
            AppColors.errorLight,
            AppColors.error,
          ),
          TextButton(
            onPressed: () {
              if (bank.value != null) start(bank.value!);
            },
            child: Text(tr.tryAgain),
          ),
        ],
        if (st == 'EXPIRED')
          TextButton(
            onPressed: () {
              if (bank.value != null) start(bank.value!);
            },
            child: Text(tr.thisCheckExpiredStartANew),
          ),
        if (error.value != null) ...[
          _note(
            PhosphorIconsFill.warningCircle,
            error.value!,
            AppColors.errorLight,
            AppColors.error,
          ),
          if (s == null) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr.weCouldntStartTheBankCheck,
                style: TextStyle(fontSize: 12, color: _muted),
              ),
            ),
            Center(
              child: TextButton(onPressed: onDone, child: Text(tr.doThisLater)),
            ),
          ],
        ],
      ],
    );
  }

  Widget _xfer(
    BuildContext context,
    String l,
    String v, {
    required bool copy,
    bool last = false,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      border: last
          ? null
          : const Border(bottom: BorderSide(color: AppColors.surfaceSoft)),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 96,
          child: Text(l, style: const TextStyle(fontSize: 12, color: _muted)),
        ),
        Expanded(
          child: Text(
            v,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFamily: copy ? tr.jetbrainsMono : null,
            ),
          ),
        ),
        if (copy)
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: v.replaceAll(' ', '')));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text('$l copied')));
            },
            child: Text(tr.copy),
          ),
      ],
    ),
  );

  Widget _note(PhosphorIconData icon, String text, Color bg, Color fg) =>
      Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PhosphorIcon(icon, color: fg, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 13, height: 1.45, color: fg),
              ),
            ),
          ],
        ),
      );
}

/// Step 5 · Face ID / fingerprint preference with server-side authentication still required, plus account rules.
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
      ref
          .read(biometricServiceProvider)
          .isAvailable()
          .then((v) => available.value = v)
          .catchError((_) => available.value = false);
      return null;
    }, const []);
    final Country c = s.country;
    Future<void> enrol() async {
      busy.value = true;
      try {
        final svc = ref.read(biometricServiceProvider);
        final ok =
            await svc.isAvailable() &&
            await svc.unlock(reason: tr.useFaceIdToLogIn);
        if (ok) {
          await svc.setEnabled(true);
          ref.invalidate(biometricEnabledProvider);
        }
        on.value = ok;
        if (!ok && context.mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr.faceIdOrFingerprintIsNeeded)),
          );
      } finally {
        busy.value = false;
      }
    }

    final rules = [
      (
        PhosphorIconsBold.chatCircleText,
        tr.codesBy(tr.sms),
        tr.signupSmsDescription,
      ),
      (
        PhosphorIconsBold.gauge,
        tr.t1mAccountLimit,
        tr.addCacBusinessRegistrationToRaise,
      ),
      (
        PhosphorIconsBold.hourglassMedium,
        tr.t24hHoldOnYourFirstPayout,
        tr.theUsualRuleForAnyNew,
      ),
      (
        PhosphorIconsBold.globeHemisphereWest,
        tr.logInsFromAreNormalFor(c.name),
        tr.weWonTFlagThemAs,
      ),
      (
        PhosphorIconsBold.clock,
        tr.deadlinesInYourTimeToo,
        tr.inspectionWindowsShowYourLocalTime,
      ),
      (
        PhosphorIconsBold.userFocus,
        tr.trustedPersonOnTheGround,
        tr.letFamilyOrAFriendIn,
      ),
    ];
    return _Shell(
      step: 5,
      title: tr.lockItToThisPhone,
      subtitle: tr.faceIdReplacesSmsForLog,
      cta: tr.continueText,
      onCta: on.value || available.value == false ? onDone : null,
      children: [
        if (available.value == false)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.brandTint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PhosphorIcon(
                  PhosphorIconsFill.info,
                  color: AppColors.blue800,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr.biometricsNotAvailableHere,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.blue800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        InkWell(
          onTap: on.value || busy.value ? null : enrol,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: on.value ? AppColors.successLight : Colors.white,
              border: Border.all(
                color: on.value ? AppColors.green200 : _navy,
                width: 1.5,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                PhosphorIcon(
                  PhosphorIconsDuotone.scanSmiley,
                  size: 28,
                  color: _navy,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        on.value ? tr.faceIdIsOn : tr.setUpFaceId,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        tr.neededBeforeYourFirstRelease,
                        style: TextStyle(fontSize: 12, color: _muted),
                      ),
                    ],
                  ),
                ),
                busy.value
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2),
                      )
                    : PhosphorIcon(
                        on.value
                            ? PhosphorIconsFill.checkCircle
                            : PhosphorIconsBold.caretRight,
                        color: on.value ? AppColors.green700 : _navy,
                      ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          tr.yourDiasporaAccount,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: .7,
            color: AppColors.grey500,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              for (var i = 0; i < rules.length; i++)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    border: i == 0
                        ? null
                        : const Border(
                            top: BorderSide(color: AppColors.surfaceSoft),
                          ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PhosphorIcon(
                        rules[i].$1,
                        size: 20,
                        color: AppColors.brandDeep,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rules[i].$2,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              rules[i].$3,
                              style: const TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: _muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
