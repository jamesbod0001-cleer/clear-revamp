import 'dart:convert';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/ui/chat/widgets/chat_link_guard.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:cleer/ui/whatsapp/whatsapp_id_view.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:url_launcher/url_launcher.dart';

/// The PIN page's one call: whatsAppPinAction (API key, no sign-in). The server checks the one-time link and passes
/// the PIN to the app's own release action as that customer (amplify/functions/shared/wa-bot/pin-page.ts).
class WhatsAppPinApi {
  static const _doc =
      r'mutation P($token: String!, $action: String!, $payload: AWSJSON) { whatsAppPinAction(token: $token, action: $action, payload: $payload) }';

  static Future<Map<String, dynamic>> call(String token, String action, [Map<String, dynamic> payload = const {}]) async {
    final res = await Amplify.API
        .mutate(
          request: GraphQLRequest<String>(
            document: _doc,
            variables: {'token': token, 'action': action, 'payload': jsonEncode(payload)},
            authorizationMode: APIAuthorizationType.apiKey,
          ),
        )
        .response;
    if (res.hasErrors) {
      final msg = res.errors.first.message;
      throw WhatsAppPinError(msg.contains('|') ? msg.split('|').last : tr.somethingWentWrongPleaseTryAgain, msg.contains('|') ? msg.split('|').first : 'ERROR');
    }
    final raw = (jsonDecode(res.data!) as Map<String, dynamic>)['whatsAppPinAction'];
    return Map<String, dynamic>.from((raw is String ? jsonDecode(raw) : raw) as Map);
  }
}

class WhatsAppPinError implements Exception {
  WhatsAppPinError(this.message, this.code);
  final String message, code;
  @override
  String toString() => message;
}

/// Public route /w/pin/:token. Opened from WhatsApp by customers who use Cleer only in chat: the PIN is typed here,
/// never in the chat. Works in WhatsApp's own browser, signed in or not.
class WhatsAppPinScreen extends HookWidget {
  const WhatsAppPinScreen({super.key, required this.token, this.api = WhatsAppPinApi.call});
  final String token;
  /// The server call; tests pass a fake.
  final Future<Map<String, dynamic>> Function(String token, String action, [Map<String, dynamic> payload]) api;

  @override
  Widget build(BuildContext context) {
    final view = useState<Map<String, dynamic>?>(null);
    final error = useState<String?>(null);
    final deadLink = useState(false);
    final busy = useState(false);
    final pin = useTextEditingController();
    final confirm = useTextEditingController();
    final password = useTextEditingController();
    final code = useTextEditingController();
    useListenable(code);
    useListenable(pin);
    useListenable(confirm);
    useListenable(password);

    Future<void> run(String action, [Map<String, dynamic> p = const {}]) async {
      busy.value = true;
      error.value = null;
      try {
        view.value = await api(token, action, p);
      } on WhatsAppPinError catch (e) {
        error.value = e.message;
        deadLink.value = const {'EXPIRED', 'NOT_AVAILABLE'}.contains(e.code);
        if (e.code == 'PIN_WRONG' || e.code == 'PIN_MISMATCH' || e.code == 'REAUTH_FAILED') { pin.clear(); confirm.clear(); password.clear(); }
        if (e.code == 'CODE_WRONG') code.clear();
      } catch (_) {
        error.value = tr.somethingWentWrongPleaseTryAgain;
      } finally {
        busy.value = false;
      }
    }

    useEffect(() { run('view'); return null; }, const []);

    final v = view.value;
    final step = v?['step'] as String?;
    final chatLink = v?['chatLink'] as String?;
    // Kept once a code is sent, so a later refusal (which leaves the view as it was) still shows "Send a new code".
    final codeSent = useState(false);
    final haveItem = useState(false);
    // Adding another bank account from the chat (bank-page.ts): the same PIN steps, nothing about a deal.
    final bank = v?['action'] == 'bank';
    if (v?['codeSent'] == true) codeSent.value = true;

    // A PIN is hidden and never autofilled; the texted code is shown and may be filled from the SMS.
    Widget digits(TextEditingController c, String? label, {bool autofocus = false, bool enabled = true, Key? key, bool oneTimeCode = false}) => Semantics(
        // Screen readers name the field even where the heading above it stands in for a label.
        label: label ?? tr.waPinEnter,
        textField: true,
        child: TextField(
          key: key,
          controller: c,
          enabled: enabled,
          autofocus: autofocus,
          obscureText: !oneTimeCode,
          enableSuggestions: false,
          autocorrect: false,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          autofillHints: oneTimeCode ? const [AutofillHints.oneTimeCode] : const [],
          style: const TextStyle(fontSize: 26, letterSpacing: 14, fontWeight: FontWeight.w600),
          decoration: InputDecoration(labelText: label, counterText: '', filled: true, fillColor: Colors.white,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
        ));

    // "Back to WhatsApp" sits in the page's top bar on every step, as in the design, when the chat number is known.
    Widget backToChat({bool filled = false}) => filled
        ? FilledButton.icon(
            key: const ValueKey('wa-pin-back'),
            onPressed: () => launchUrl(Uri.parse(chatLink!), mode: LaunchMode.externalApplication),
            icon: const PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 20),
            label: Text(tr.waPinBackToWhatsApp),
            style: FilledButton.styleFrom(backgroundColor: AppColors.whatsapp, foregroundColor: Colors.white, minimumSize: const Size(0, 52)),
          )
        : TextButton.icon(
            key: const ValueKey('wa-pin-back-top'),
            onPressed: () => launchUrl(Uri.parse(chatLink!), mode: LaunchMode.externalApplication),
            icon: const PhosphorIcon(PhosphorIconsBold.arrowLeft, size: 16),
            label: Text(tr.waPinBackToWhatsApp),
            style: TextButton.styleFrom(foregroundColor: AppColors.green700, minimumSize: const Size(48, 48)),
          );

    // An ID link from the chat opens the ID page instead (same one-time-link route, different step).
    if (v?['action'] == 'identity') return WhatsAppIdView(token: token, api: api, first: v!);

    Widget body;
    if (v == null) {
      body = Center(
        child: error.value == null
            ? const CircularProgressIndicator(color: AppColors.brandDeep)
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(error.value!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  if (deadLink.value) Text(tr.waPinLinkDead, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey600)),
                  const SizedBox(height: 16),
                  if (!deadLink.value) ...[DeadEndAction(label: tr.tryAgain, filled: true, onPressed: () => run('view')), const SizedBox(height: 6)],
                  const GoToCleerButton(),
                ]),
              ),
      );
    } else if (step == 'done') {
      body = ListView(padding: const EdgeInsets.fromLTRB(20, 48, 20, 28), children: [
        const Center(child: PhosphorIcon(PhosphorIconsFill.checkCircle, size: 64, color: AppColors.green700)),
        const SizedBox(height: 16),
        Text(bank ? tr.waBankDoneTitle : tr.waPinDoneTitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(bank ? '${v['bankName']} · ${v['accountNumber']}' : '${v['shortCode']} · ${v['amount']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: AppColors.grey700)),
        const SizedBox(height: 8),
        Text(bank ? tr.waBankDoneBody : tr.waPinDoneBody, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.grey800)),
        const SizedBox(height: 24),
        if (chatLink != null)
          backToChat(filled: true)
        else
          Text(tr.waPinCloseHint, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: AppColors.grey600)),
      ]);
    } else {
      final locked = v['locked'] == true && step == 'enter';
      final ready = (bank || haveItem.value) && switch (step) {
        'create' => pin.text.length == 6 && confirm.text.length == 6 && code.text.length == 6,
        'password' => password.text.isNotEmpty,
        _ => pin.text.length == 6,
      };
      void submit() {
        if (!ready || busy.value || locked) return;
        run(bank ? 'bankSave' : 'release', {
          if (!bank) 'haveItem': true,
          if (step == 'password') 'password': password.text else ...{'pin': pin.text, if (step == 'create') ...{'confirm': confirm.text, 'code': code.text}},
        });
      }

      body = ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 28), children: [
        Row(children: [
          const PhosphorIcon(PhosphorIconsFill.lockKey, size: 14, color: AppColors.success),
          const SizedBox(width: 6),
          Expanded(child: Semantics(header: true, child: Text(tr.waPinSecurePage, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.success)))),
          if (chatLink != null) backToChat(),
        ]),
        const SizedBox(height: 6),
        Text(bank ? tr.waBankTitle : tr.waPinTitle, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        if (bank)
          _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${v['bankName']}', key: const ValueKey('wa-bank-name'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            // Every digit, so the owner can check it is the account they typed in the chat.
            Text('${v['accountNumber']}', key: const ValueKey('wa-bank-number'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: 2, color: AppColors.secondary)),
            const SizedBox(height: 4),
            Text('${v['accountName']}', style: const TextStyle(fontSize: 14, color: AppColors.grey700)),
            const SizedBox(height: 10),
            Text(tr.waBankOnlyIf, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
          ]))
        else
        _Card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${v['item']}'.isEmpty ? tr.waPinDeal('${v['shortCode']}') : '${v['item']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(tr.waPinDeal('${v['shortCode']}'), style: const TextStyle(fontSize: 13, color: AppColors.grey600)),
          const SizedBox(height: 12),
          // The seller's name, so a buyer sent a look-alike deal can see the money isn't going to the person they dealt with.
          Text(v['seller'] is String ? tr.waPinReleaseToSeller('${v['amount']}', v['seller'] as String) : tr.waPinReleaseTo('${v['amount']}'),
              key: const ValueKey('wa-pin-release-to'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.secondary)),
          const SizedBox(height: 6),
          Text(tr.waPinOnlyIf, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
        ])),
        const SizedBox(height: 16),
        // The buyer confirms they have the item first, then types the PIN (WA-Pin).
        if (!bank) _Card(child: CheckboxListTile(
          key: const ValueKey('wa-pin-have-item'),
          value: haveItem.value,
          onChanged: busy.value ? null : (x) => haveItem.value = x ?? false,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeColor: AppColors.secondary,
          title: Text(v['service'] == true ? tr.waPinWorkDone : tr.waPinHaveItem, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        )),
        const SizedBox(height: 16),
        if (step == 'create') ...[
          Text(tr.waPinCreate, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(tr.waPinCreateHelp, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
          const SizedBox(height: 12),
          digits(pin, tr.waPinCreate, autofocus: true, key: const ValueKey('wa-pin-new')),
          const SizedBox(height: 10),
          digits(confirm, tr.waPinConfirm, key: const ValueKey('wa-pin-confirm')),
          const SizedBox(height: 20),
          Text(tr.waPinCodeTitle, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(v['codeTo'] is String ? tr.waPinCodeHelp(v['codeTo'] as String) : tr.waPinCodeHelpNoPhone,
              style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('wa-pin-send-code'),
            onPressed: busy.value ? null : () => run('sendCode'),
            icon: const PhosphorIcon(PhosphorIconsBold.chatText, size: 18),
            label: Text(codeSent.value ? tr.waPinResendCode : tr.waPinSendCode),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          ),
          if (codeSent.value) ...[
            const SizedBox(height: 6),
            Text(tr.waPinCodeSent, style: const TextStyle(fontSize: 12, color: AppColors.success)),
            const SizedBox(height: 10),
            digits(code, tr.waPinCodeLabel, key: const ValueKey('wa-pin-code'), oneTimeCode: true),
          ],
        ] else if (step == 'password') ...[
          Text(tr.waPinPassword, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(tr.waPinPasswordHelp, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('wa-pin-password'),
            controller: password, obscureText: true, autofocus: true, autocorrect: false, enableSuggestions: false,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => submit(),
            decoration: InputDecoration(labelText: tr.waPinPassword, filled: true, fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
          ),
        ] else ...[
          Text(tr.waPinEnter, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          digits(pin, null, autofocus: !locked, enabled: !locked, key: const ValueKey('wa-pin-enter')),
          if (locked) Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr.waPinLocked, style: const TextStyle(color: AppColors.error))),
        ],
        const SizedBox(height: 16),
        Semantics(container: true, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PhosphorIcon(PhosphorIconsFill.warning, size: 16, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(child: Text(bank ? tr.waBankWarning : tr.waPinScamWarning, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey800))),
        ])),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const PhosphorIcon(PhosphorIconsBold.shieldCheck, size: 16, color: AppColors.grey600),
          const SizedBox(width: 8),
          Expanded(child: Text(tr.waPinNeverAsk, style: const TextStyle(fontSize: 12, height: 1.4, color: AppColors.grey600))),
        ]),
        if (error.value != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error.value!, style: const TextStyle(color: AppColors.error))),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('wa-pin-release'),
          onPressed: ready && !busy.value && !locked ? submit : null,
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.secondary, minimumSize: const Size(0, 52)),
          child: busy.value
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.secondary))
              : Text(bank ? tr.waBankButton : tr.waPinReleaseButton('${v['amount']}')),
        ),
        if (v['appLink'] is String && _ownSite(v['appLink'] as String))
          TextButton(
            key: const ValueKey('wa-pin-use-app'),
            onPressed: () => launchUrl(Uri.parse(v['appLink'] as String), webOnlyWindowName: '_self'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: Text(tr.waPinUseApp),
          ),
      ]);
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: body))),
    );
  }
}

/// The app link is only followed when it is https on a Cleer site, so a changed server reply can't send the buyer elsewhere.
bool _ownSite(String link) => link.startsWith('https://') && isCleerLink(link);

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
        child: child,
      );
}
