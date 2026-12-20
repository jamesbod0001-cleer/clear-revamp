import 'dart:convert';
import 'dart:typed_data';

import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyc/widgets/selfie_camera.dart' deferred as capture;
import 'package:cleer/ui/whatsapp/whatsapp_pin_screen.dart' show WhatsAppPinError;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:url_launcher/url_launcher.dart';

/// The server's limit for one selfie (amplify/functions/shared/wa-bot/id-page.ts, ID_SELFIE_MAX_BYTES).
const waIdSelfieMaxBytes = 600 * 1024;

enum _Stage { form, selfie, checking }

/// The ID page for people who use Cleer only in WhatsApp, opened by a one-time link from the chat. The NIN or BVN and
/// the selfie are entered here and never in the chat; nothing about the person is shown until the face matches.
/// Server: amplify/functions/shared/wa-bot/id-page.ts (actions idView and idVerify on whatsAppPinAction).
class WhatsAppIdView extends HookWidget {
  const WhatsAppIdView({super.key, required this.token, required this.api, required this.first, this.camera});
  final String token;
  final Future<Map<String, dynamic>> Function(String token, String action, [Map<String, dynamic> payload]) api;

  /// What the server said when the link was opened.
  final Map<String, dynamic> first;

  /// Tests pass a stand-in for the camera: it is given what to call with the photo.
  final Widget Function(Future<void> Function(Uint8List jpeg) onCaptured, VoidCallback onUnavailable)? camera;

  @override
  Widget build(BuildContext context) {
    final view = useState<Map<String, dynamic>>(first);
    final stage = useState(_Stage.form);
    final bvn = useState(false);
    final consent = useState(false);
    final number = useTextEditingController();
    final error = useState<String?>(null);
    final cameraReady = useState(camera != null);
    useListenable(number);

    final digits = number.text.replaceAll(RegExp(r'\D'), '');
    final step = view.value['step'] as String? ?? 'enter';
    final chatLink = view.value['chatLink'] as String?;
    final problem = error.value ?? view.value['problem'] as String?;
    final attempts = view.value['attemptsLeft'];

    Future<void> openCamera() async {
      error.value = null;
      FocusScope.of(context).unfocus();
      stage.value = _Stage.selfie;
      if (camera == null && !cameraReady.value) {
        try {
          await capture.loadLibrary();
          cameraReady.value = true;
        } catch (_) {
          stage.value = _Stage.form;
          error.value = tr.somethingWentWrongPleaseTryAgain;
        }
      }
    }

    Future<void> send(Uint8List jpeg) async {
      if (jpeg.lengthInBytes > waIdSelfieMaxBytes) {
        stage.value = _Stage.form;
        error.value = tr.waIdTooLarge;
        return;
      }
      stage.value = _Stage.checking;
      error.value = null;
      try {
        view.value = await api(token, 'idVerify', {'idType': bvn.value ? 'BVN' : 'NIN', 'number': digits, 'consent': true, 'selfie': base64Encode(jpeg)});
      } on WhatsAppPinError catch (e) {
        error.value = e.message;
      } catch (_) {
        error.value = tr.somethingWentWrongPleaseTryAgain;
      } finally {
        if (context.mounted) stage.value = _Stage.form;
      }
    }

    Widget backToChat() => FilledButton.icon(
          key: const ValueKey('wa-id-back'),
          onPressed: () => launchUrl(Uri.parse(chatLink!), mode: LaunchMode.externalApplication),
          icon: const PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 20),
          label: Text(tr.waPinBackToWhatsApp),
          style: FilledButton.styleFrom(backgroundColor: AppColors.whatsapp, foregroundColor: AppColors.white, minimumSize: const Size(0, 52)),
        );

    final at = step == 'done' || step == 'review' ? 2 : stage.value == _Stage.form ? 0 : 1;
    final List<Widget> body;
    if (step == 'done') {
      final name = [view.value['firstName'], view.value['lastName']].whereType<String>().where((s) => s.isNotEmpty).join(' ');
      body = [
        const SizedBox(height: 12),
        const Center(child: PhosphorIcon(PhosphorIconsFill.sealCheck, size: 64, color: AppColors.green700)),
        const SizedBox(height: 14),
        Text(tr.waIdDoneTitle('${view.value['firstName'] ?? ''}'.trim()), key: const ValueKey('wa-id-done'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr.waIdLegalName.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: 1, color: AppColors.onHeroSoft)),
            const SizedBox(height: 4),
            Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.onHero)),
            if (view.value['dailyLimit'] is num) ...[
              const SizedBox(height: 10),
              Text(tr.waIdLimit(naira(view.value['dailyLimit'] as num)), style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.onHeroSoft)),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        Text(tr.waIdDoneBody, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey700)),
        const SizedBox(height: 24),
        if (chatLink != null) backToChat() else Text(tr.waPinCloseHint, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.grey600)),
      ];
    } else if (step == 'review') {
      body = [
        const SizedBox(height: 12),
        const Center(child: PhosphorIcon(PhosphorIconsFill.hourglassMedium, size: 56, color: AppColors.secondary)),
        const SizedBox(height: 14),
        Text(tr.waIdReviewTitle, key: const ValueKey('wa-id-review'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const SizedBox(height: 8),
        Text(tr.waIdReviewBody, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey700)),
        const SizedBox(height: 24),
        if (chatLink != null) backToChat(),
      ];
    } else if (stage.value == _Stage.checking) {
      body = [
        const SizedBox(height: 56),
        const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        const SizedBox(height: 20),
        Text(tr.waIdChecking, key: const ValueKey('wa-id-checking'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const SizedBox(height: 6),
        Text(tr.waIdCheckingSub, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: AppColors.grey700)),
      ];
    } else if (stage.value == _Stage.selfie) {
      void unavailable() {
        stage.value = _Stage.form;
        error.value = tr.waIdNoCamera;
      }

      body = [
        Text(tr.waIdSelfieTitle, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const SizedBox(height: 6),
        Text(tr.waIdSelfieSub, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey700)),
        const SizedBox(height: 16),
        if (camera != null)
          camera!(send, unavailable)
        else if (cameraReady.value)
          capture.SelfieCamera(onCaptured: send, onUnavailable: unavailable)
        else
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep))),
        const SizedBox(height: 8),
        TextButton(
          key: const ValueKey('wa-id-change'),
          onPressed: () => stage.value = _Stage.form,
          style: TextButton.styleFrom(foregroundColor: AppColors.brandDeep, minimumSize: const Size(48, 48)),
          child: Text(tr.waIdChange),
        ),
      ];
    } else {
      body = [
        Text(tr.waIdTitle, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const SizedBox(height: 6),
        Text(tr.waIdSub, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey700)),
        const SizedBox(height: 16),
        if (problem != null) ...[
          Container(
            key: const ValueKey('wa-id-problem'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const PhosphorIcon(PhosphorIconsFill.warningCircle, size: 18, color: AppColors.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(problem, style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.grey1000)),
                  if (attempts is num) Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr.waIdAttempts('$attempts'), style: const TextStyle(fontSize: 12, color: AppColors.grey700))),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
        ],
        SegmentedButton<bool>(
          key: const ValueKey('wa-id-type'),
          segments: [ButtonSegment(value: false, label: Text(tr.waIdNin)), ButtonSegment(value: true, label: Text(tr.waIdBvn))],
          selected: {bvn.value},
          showSelectedIcon: false,
          onSelectionChanged: (s) {
            bvn.value = s.first;
            consent.value = false;
          },
        ),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey('wa-id-number'),
          controller: number,
          keyboardType: TextInputType.number,
          enableSuggestions: false,
          autocorrect: false,
          maxLength: 11,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(fontSize: 22, letterSpacing: 4, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            labelText: bvn.value ? tr.waIdBvnLabel : tr.waIdNinLabel,
            helperText: bvn.value ? tr.waIdBvnHelp : tr.waIdNinHelp,
            helperMaxLines: 2,
            counterText: '',
            filled: true,
            fillColor: AppColors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        CheckboxListTile(
          key: const ValueKey('wa-id-consent'),
          value: consent.value,
          onChanged: (v) => consent.value = v ?? false,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          activeColor: AppColors.secondary,
          title: Text(bvn.value ? tr.waIdConsentBvn : tr.waIdConsentNin, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey800)),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          key: const ValueKey('wa-id-selfie'),
          onPressed: digits.length == 11 && consent.value ? openCamera : null,
          icon: const PhosphorIcon(PhosphorIconsBold.camera, size: 20),
          label: Text(tr.waIdTakeSelfie),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
        ),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 14, color: AppColors.green700),
          const SizedBox(width: 6),
          Expanded(child: Text(tr.waIdNeverAsk, style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey600))),
        ]),
      ];
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(children: [
              // Cleer's own header on every step: the mark, "Secure Cleer page", and where the person is in the three steps.
              Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(18)),
                child: Column(children: [
                  Row(children: [
                    Assets.icons.cleerPrimaryLogo.svg(height: 24, semanticsLabel: tr.cleer, colorFilter: const ColorFilter.mode(AppColors.onHero, BlendMode.srcIn)),
                    const Spacer(),
                    const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 14, color: AppColors.primary),
                    const SizedBox(width: 6),
                    Text(tr.waPinSecurePage, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.onHero)),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    for (final (i, label) in [tr.waIdStep1, tr.waIdStep2, tr.waIdStep3].indexed) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(height: 3, decoration: BoxDecoration(color: i <= at ? AppColors.primary : AppColors.onHeroFaint, borderRadius: BorderRadius.circular(3))),
                          const SizedBox(height: 5),
                          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: i <= at ? AppColors.onHero : AppColors.onHeroSoft)),
                        ]),
                      ),
                    ],
                  ]),
                ]),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 28), children: body),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
