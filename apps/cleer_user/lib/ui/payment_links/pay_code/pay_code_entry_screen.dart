import 'package:cleer/domain/providers/payment_link/pay_code_provider.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_common.dart';
import 'package:cleer/ui/payment_links/pay_code/qr_camera.dart'
    deferred as qr_camera;
import 'package:cleer/ui/payment_links/pay_code/qr_scan_target.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Opens the checkout for a link, telling it where the buyer came from.
void openLinkCheckout(
  BuildContext context,
  PaymentLink link,
  LinkChannel channel,
) => PaymentLinkCheckoutRoute(
  handle: link.handle,
  slug: link.slug,
  c: channel.name,
).push(context);

/// PayBtn-5-Code: a buyer types the pay code from a video, picture or flyer. Public at /pay, no sign-up needed.
class PayCodeEntryScreen extends HookConsumerWidget {
  const PayCodeEntryScreen({super.key, this.initialCode});
  final String? initialCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = useTextEditingController(text: initialCode ?? '');
    useListenable(code);
    final found = useState<PaymentLink?>(null);
    final missing = useState(false);
    final busy = useState(false);
    final normal = normalizePayCode(code.text);

    Future<void> find() async {
      busy.value = true;
      missing.value = false;
      try {
        final l = await lookupPayCode(ref, normal);
        found.value = l;
        missing.value = l == null;
      } catch (e) {
        if (context.mounted)
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    useEffect(() {
      if (initialCode != null && validPayCode(normalizePayCode(initialCode!)))
        Future.microtask(find);
      return null;
    }, const []);

    final chat =
        ref.watch(paymentConfigurationProvider).value?['whatsAppChat']
            as String?;
    final l = found.value;
    final s = l?.seller;
    return FlowPage(
      title: tr.sellCodeTitle,
      listenText: tr.sellCodeSub,
      primaryKey: const Key('pay-code-primary'),
      primaryLabel: l != null ? tr.sellCodeContinue : tr.sellCodeFind,
      onPrimary: busy.value
          ? null
          : l != null
          ? () => openLinkCheckout(context, l, LinkChannel.code)
          : validPayCode(normal)
          ? find
          : null,
      children: [
        KitPill(
          tr.sellCodeNoSignUp,
          tone: KitTone.good,
          icon: PhosphorIconsBold.userCircleCheck,
        ),
        const Gap(10),
        FlowHeading(tr.sellCodeHeading, sub: tr.sellCodeSub),
        TextField(
          key: const Key('pay-code-field'),
          controller: code,
          textAlign: TextAlign.center,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9 -]')),
            LengthLimitingTextInputFormatter(12),
          ],
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 30,
            fontWeight: FontWeight.w700,
            letterSpacing: 8,
            color: AppColors.secondary,
          ),
          onChanged: (_) {
            if (found.value != null || missing.value) {
              found.value = null;
              missing.value = false;
            }
          },
          onSubmitted: (_) => validPayCode(normal) ? find() : null,
        ),
        const Gap(12),
        if (missing.value)
          KitBanner(
            key: const Key('pay-code-missing'),
            tone: KitTone.warn,
            text: tr.sellCodeNotFound,
          ),
        if (l != null) ...[
          KitBanner(tone: KitTone.good, text: tr.sellCodeFound),
          const Gap(10),
          PayCodeItemCard(title: l.title, amount: l.amount),
          const Gap(8),
          KitCard(
            key: const Key('pay-code-seller'),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.brandTint,
                  child: Text(
                    (s?.business ?? s?.name ?? '?').characters.first,
                    style: const TextStyle(color: AppColors.brandDeep),
                  ),
                ),
                const Gap(12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s?.business ?? s?.name ?? '',
                        style: context.typo.titleSmall,
                      ),
                      Text(
                        [
                          if (s?.trust != null)
                            tr.sellBuyerTrust(
                              '${s!.trust}',
                              trustWord(s.trust),
                            ),
                          tr.sellCodeCompleted('${s?.completed ?? 0}'),
                        ].join(' · '),
                        style: context.typo.bodySmall.copyWith(
                          color: AppColors.grey700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const Gap(14),
        KitCard(
          key: const Key('pay-code-scan'),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const QrScanScreen())),
          child: GuardCheckRow(
            title: tr.sellCodeScanTitle,
            subtitle: tr.sellCodeScanSub,
            tone: KitTone.info,
            icon: PhosphorIconsBold.qrCode,
          ),
        ),
        // PayBtn-5: send the code to Cleer on WhatsApp and get the same page back (only while Cleer answers there).
        if (chat != null) ...[
          const Gap(10),
          KitCard(
            key: const Key('pay-code-whatsapp'),
            onTap: () => launchUrl(
              Uri.https('wa.me', '/$chat', {
                'text': normal.isEmpty ? '' : normal,
              }),
              mode: LaunchMode.externalApplication,
            ),
            child: GuardCheckRow(
              title: tr.sellCodeWhatsAppTitle,
              subtitle: tr.sellCodeWhatsAppSub,
              tone: KitTone.info,
              icon: PhosphorIconsBold.whatsappLogo,
            ),
          ),
        ],
      ],
    );
  }
}

/// The hosts a Cleer QR may point at: the public site and the app's own address.
Set<String> cleerQrHosts() => {
  AppConfig.publicHost,
  Uri.parse(AppConfig.appBaseUrl).host,
};

/// Builds the live camera for [QrScanScreen]. Tests pass a fake; the app loads the real one on demand.
typedef QrCameraBuilder =
    Widget Function(
      ValueChanged<String> onScan,
      ValueChanged<QrCameraProblem> onProblem,
    );

/// QR-Scan: the in-app scanner. Opens only real Cleer codes (see [qrScanTarget]) and never another site. Pasting
/// a link stays as the fallback, and is all there is on the web or where the camera can't be used.
class QrScanScreen extends HookConsumerWidget {
  const QrScanScreen({super.key, this.camera, this.cameraSupported = !kIsWeb});

  /// The camera to show; null loads the real one.
  final QrCameraBuilder? camera;

  /// False on the web: scanning there would add the scanner to the web app's main script.
  final bool cameraSupported;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pasted = useTextEditingController();
    useListenable(pasted);
    final problem = useState<QrCameraProblem?>(
      cameraSupported ? null : QrCameraProblem.unavailable,
    );
    final pasting = useState(!cameraSupported);
    final away = useState(false);
    final notCleer = useState(false);
    final handling = useRef(false);
    final last = useRef<(String, DateTime)?>(null);
    final loaded = useFuture(
      useMemoized(() async {
        if (camera != null || !cameraSupported) return true;
        try {
          await qr_camera.loadLibrary();
          return true;
        } catch (_) {
          return false;
        }
      }),
    );
    useEffect(() {
      if (loaded.data == false) problem.value = QrCameraProblem.unavailable;
      return null;
    }, [loaded.data]);

    final target = qrScanTarget(pasted.text, hosts: cleerQrHosts());

    Future<void> open(String location) async {
      handling.value = true;
      away.value = true;
      notCleer.value = false;
      await context.push(location);
      if (!context.mounted) return;
      away.value = false;
      handling.value = false;
    }

    // One code opens once: nothing more is read while a scan is being opened, and the same code is not read again
    // for a few seconds after coming back (it may still be in front of the camera).
    void onScan(String raw) {
      if (handling.value || away.value || !context.mounted) return;
      final now = DateTime.now();
      final prev = last.value;
      if (prev != null &&
          prev.$1 == raw &&
          now.difference(prev.$2) < const Duration(seconds: 3))
        return;
      last.value = (raw, now);
      final location = qrScanTarget(raw, hosts: cleerQrHosts());
      if (location == null) {
        notCleer.value = true;
        return;
      }
      HapticFeedback.selectionClick();
      open(location);
    }

    void onProblem(QrCameraProblem p) {
      if (!context.mounted) return;
      problem.value = p;
      pasting.value = true;
    }

    final canScan = problem.value == null;
    final showCamera =
        canScan && !pasting.value && !away.value && loaded.data == true;
    final iosSettings = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

    return FlowPage(
      title: tr.sellQrTitle,
      listenText: tr.sellQrBody,
      primaryKey: const Key('qr-open'),
      primaryLabel: pasting.value ? tr.sellQrOpen : null,
      onPrimary: pasting.value && target != null ? () => open(target) : null,
      secondaryLabel: tr.sellQrTypeInstead,
      onSecondary: () => Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const PayCodeEntryScreen()),
      ),
      children: [
        FlowHeading(tr.sellQrHeading, sub: tr.sellQrBody),
        if (showCamera) ...[
          KeyedSubtree(
            key: const Key('qr-camera'),
            child:
                camera?.call(onScan, onProblem) ??
                qr_camera.QrCamera(onScan: onScan, onProblem: onProblem),
          ),
          const Gap(8),
          Text(
            tr.sellQrHint,
            textAlign: TextAlign.center,
            style: context.typo.bodySmall.copyWith(color: AppColors.grey700),
          ),
        ] else if (canScan && !pasting.value)
          const AspectRatio(
            aspectRatio: 1,
            child: Center(child: CircularProgressIndicator(color: AppColors.secondary)),
          ),
        if (notCleer.value && !pasting.value) ...[
          const Gap(10),
          KitBanner(
            key: const Key('qr-not-cleer'),
            tone: KitTone.bad,
            text: tr.sellQrNotCleer,
          ),
        ],
        if (problem.value == QrCameraProblem.denied)
          KitBanner(
            key: const Key('qr-denied'),
            tone: KitTone.warn,
            title: tr.sellQrDenied,
            text: tr.sellQrDeniedSub,
            action: iosSettings ? tr.sellQrOpenSettings : null,
            onAction: iosSettings
                ? () => launchUrl(Uri.parse('app-settings:'))
                : null,
          )
        else if (problem.value == QrCameraProblem.unavailable)
          KitBanner(
            key: const Key('qr-no-camera'),
            tone: KitTone.info,
            text: tr.sellQrNoCamera,
          ),
        const Gap(12),
        if (pasting.value) ...[
          TextField(
            key: const Key('qr-paste'),
            controller: pasted,
            decoration: InputDecoration(
              labelText: tr.sellQrPasteLabel,
              errorText: pasted.text.trim().isNotEmpty && target == null
                  ? tr.sellQrNotCleer
                  : null,
            ),
          ),
          if (canScan)
            TextButton.icon(
              key: const Key('qr-scan-instead'),
              onPressed: () => pasting.value = false,
              icon: const Icon(PhosphorIconsBold.qrCode),
              label: Text(tr.sellQrScanInstead),
            ),
        ] else if (canScan)
          TextButton.icon(
            key: const Key('qr-paste-instead'),
            onPressed: () {
              notCleer.value = false;
              pasting.value = true;
            },
            icon: const Icon(PhosphorIconsBold.clipboardText),
            label: Text(tr.sellQrPasteInstead),
          ),
        const Gap(12),
        KitNote(text: tr.sellQrWeCheck),
      ],
    );
  }
}
