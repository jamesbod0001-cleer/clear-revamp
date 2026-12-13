import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'dart:async';
import 'dart:convert';

import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:gap/gap.dart';
import 'package:universal_html/html.dart' as html;
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

class AuthorizingWebView extends ConsumerStatefulWidget {
  const AuthorizingWebView({
    super.key,
    required this.agreementId,
    required this.url,
  });
  final String agreementId;
  final String url;

  @override
  ConsumerState<AuthorizingWebView> createState() => _AuthorizingWebViewState();
}

class _AuthorizingWebViewState extends ConsumerState<AuthorizingWebView> {
  late WebViewController webViewController;
  bool loading = true;
  StreamSubscription? _webMessageSubscription;

  @override
  void initState() {
    super.initState();

    if (kIsWeb) {
      _initWebPaymentFlow();
    } else {
      _initMobileWebView();
    }
  }

  void _initWebPaymentFlow() async {
    // Clear any lingering data from previous failed payments
    html.window.localStorage.remove('flutterwave_payment_status');

    // Listen to PostMessage (Standard)
    _webMessageSubscription = html.window.onMessage.listen((event) async {
      try {
        // Only our own close_payment page may tell us to start verifying.
        if (event.origin != html.window.location.origin) return;
        final data = event.data;
        if (data != null && data is Map && data['type'] == 'payment_status') {
          final String status = data['status']?.toString() ?? '';
          debugPrint('Web Payment status via Message: $status');
          await _handleStatus(status);
        }
      } catch (_) {
        /* Ignore JS parsing errors */
      }
    });

    // Listen to LocalStorage (Fallback)
    html.window.onStorage.listen((html.StorageEvent event) async {
      if (event.key == 'flutterwave_payment_status' && event.newValue != null) {
        // Immediately delete the key so it can never be read twice
        html.window.localStorage.remove('flutterwave_payment_status');

        try {
          final decoded = jsonDecode(event.newValue!);
          final String status = decoded['status']?.toString() ?? '';
          debugPrint('Web Payment status via Storage: $status');
          await _handleStatus(status);
        } catch (_) {}
      }
    });

    // Browsers may block a window that is not opened by a tap, so the page always offers a button too.
    _openPaymentPage();
  }

  void _openPaymentPage() {
    try {
      html.window.open(widget.url, tr.flutterwavecheckout);
    } catch (_) {
      /* Blocked pop-up: the button on the page opens it from a tap. */
    }
  }

  // Helper method so we don't duplicate logic
  Future<void> _handleStatus(String status) async {
    if (status == 'successful') {
      await _triggerVerification();
    } else if (status == 'failed' || status == 'cancelled') {
      await _handleCancellation();
    }
  }

  // --- MOBILE LOGIC ---
  void _initMobileWebView() {
    webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) async {
            final String url = request.url;

            await _handleUrlNavigation(url);

            // Silently prevent non-HTTP/HTTPS schemes (e.g. btravel://, opay://) so WebView doesn't crash
            // Banks' 3-D Secure pages vary, so hosts can't be listed, but plain http and app schemes never load here.
            if (!url.startsWith('https://')) return NavigationDecision.prevent;

            return NavigationDecision.navigate;
          },
          onUrlChange: (UrlChange change) async {
            final url = change.url ?? '';
            await _handleUrlNavigation(url);
          },
          onPageFinished: (String url) {
            setState(() {
              loading = false;
            });
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  Future<void> _handleUrlNavigation(String url) async {

    // 1. Check for explicit cancellation/failure in queryParameters response JSON
    try {
      final uri = Uri.parse(url);
      final responseParam = uri.queryParameters['response'];
      if (responseParam != null) {
        final Map<String, dynamic> responseJson = jsonDecode(responseParam);
        final status = responseJson['status']?.toString().toLowerCase();
        final message = responseJson['vbvrespmessage']?.toString().toLowerCase();

        if (status == 'failed' ||
            status == 'cancelled' ||
            (message != null && message.contains('cancelled'))) {
          debugPrint('Explicit cancellation detected in response JSON. Cancelling transaction...');
          await _handleCancellation();
          return;
        }
      }
    } catch (_) {
      /* Fallback to URL string checks */
    }

    // Fallback string checks for cancellation
    final lowerUrl = url.toLowerCase();
    if (lowerUrl.contains('status=failed') ||
        lowerUrl.contains('status=cancelled') ||
        lowerUrl.contains('payment+cancelled') ||
        lowerUrl.contains('cancelled+by+the+customer')) {
      debugPrint('Explicit cancellation detected in URL string. Cancelling transaction...');
      await _handleCancellation();
      return;
    }

    // 2. Otherwise, check for general completion/redirect
    if (url.contains('close_payment.html') ||
        url.contains('success') ||
        url.contains('failed') ||
        url.contains('cancelled')) {
      await _triggerVerification();
    }
  }

  Future<void> _handleCancellation() async {
    if (!mounted) return;
    final viewModel = ref.read(paymentOrchestratorViewModelProvider(widget.agreementId).notifier);
    final state = ref.read(paymentOrchestratorViewModelProvider(widget.agreementId)).value;
    final ongoingChargeId = state?.ongoingCharge?.id;

    if (ongoingChargeId != null) {
      try {
        await viewModel.cancelTransaction(ongoingChargeId);
      } catch (e) {
        debugPrint('Error cancelling transaction in DB: $e');
      }
    }

    viewModel.goTo(PaymentOrchestratorStep.paymentNotSecured);
  }

  Future<void> _triggerVerification() async {
    if (!mounted) return;
    await ref
        .read(paymentOrchestratorViewModelProvider(widget.agreementId).notifier)
        .verifyTransaction();
  }

  @override
  void dispose() {
    _webMessageSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Web Layout UI
    if (kIsWeb) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: Dimens.mobile.edgeInsetsScreenHorizontal,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                    Gap(Dimens.spacing.sp16),
                    Text(tr.payCardRunBy, key: const Key('card-run-by'), textAlign: TextAlign.center, style: context.typo.labelMedium.copyWith(color: AppColors.grey700)),
                    Gap(Dimens.spacing.sp8),
                    Text(
                      tr.payCardWebInstruction,
                      textAlign: TextAlign.center,
                    ),
                    Gap(Dimens.spacing.sp8),
                    Text(tr.payCardDetailsNote, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                    Gap(Dimens.spacing.sp24),
                    PrimaryButton(
                      onPressed: _openPaymentPage,
                      child: Text(tr.payOpenSecurePage),
                    ),
                    Gap(Dimens.spacing.sp12),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.color.grey800,
                        minimumSize: Size(double.infinity, Dimens.size.s48),
                      ),
                      onPressed: _triggerVerification,
                      child: Text(tr.payIvePaidCheckNow),
                    ),
                    Gap(Dimens.spacing.sp12),
                    TextButton(
                      onPressed: _handleCancellation,
                      child: Text(tr.payCancelGoBack),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Mobile Layout UI
    return PopScope(
      canPop: false,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                WebViewWidget(controller: webViewController),
                if (loading) const LinearProgressIndicator(),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                top: Dimens.spacing.sp12,
                bottom: Dimens.spacing.sp12,
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr.payCardDetailsNote, key: const Key('card-details-note'), textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                Gap(Dimens.spacing.sp8),
                OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.color.grey800,
                  minimumSize: Size(double.infinity, Dimens.size.s48),
                ),
                onPressed: () => _handleCancellation(),
                child: Text(tr.payCancelGoBack),
              ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
