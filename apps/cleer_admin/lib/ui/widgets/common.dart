import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

final _n = NumberFormat('#,##0');
String naira(num? v) => '₦${_n.format(v ?? 0)}';
String when(String? iso) => iso == null ? '—' : DateFormat('d MMM, HH:mm').format(DateTime.parse(iso).toLocal());

String staffErrorMessage(Object error) {
  if (error is AdminError && error.code == 'READ_FAILED') return error.message;
  final match = RegExp(r'\b[A-Z][A-Z_0-9]+\|([^\r\n]+)').firstMatch(error.toString());
  return match?.group(1) ?? 'Something went wrong. Try again, or contact the tech team if it keeps happening.';
}

class PageScaffold extends StatelessWidget {
  const PageScaffold({super.key, required this.title, required this.child, this.actions = const [], this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: AppColors.grayComponent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Title and a line saying what the page is for; controls sit on the right and wrap under on a phone.
            SizedBox(width: double.infinity, child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 16, runSpacing: 10, children: [
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.grey1000)),
                if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: const TextStyle(fontSize: 13.5, color: AppColors.grey600, height: 1.35))),
              ])),
              if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
            ])),
            const SizedBox(height: 14),
            Expanded(child: child),
          ]),
        ),
      );
}

/// Loads an adminQuery view and renders it; shows errors with retry.
class AdminView extends ConsumerWidget {
  const AdminView({super.key, required this.view, this.params = const {}, required this.builder});
  final String view;
  final Map<String, dynamic> params;
  final Widget Function(BuildContext, dynamic data, VoidCallback refresh) builder;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = vk(view, params);
    return ref.watch(viewProvider(key)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(staffErrorMessage(e)), TextButton(onPressed: () => ref.invalidate(viewProvider(key)), child: Text(tr.retry))])),
          data: (d) {
            final body = builder(context, d, () => ref.invalidate(viewProvider(key)));
            if (params['reveal'] != true) return body;
            return Column(children: [Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(tr.revealedDataRefreshNotice)), Expanded(child: body)]);
          },
        );
  }
}

class Kpi extends StatelessWidget {
  const Kpi({super.key, required this.label, required this.value, this.hint, this.onTap, this.alert = false});
  final String label, value;
  final String? hint;
  final VoidCallback? onTap;
  final bool alert;
  @override
  Widget build(BuildContext context) => Card(
        child: InkWell(
          onTap: onTap, borderRadius: BorderRadius.circular(14),
          child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 6),
            Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: alert ? AppColors.error : null)),
            if (hint != null) Text(hint!, style: Theme.of(context).textTheme.bodySmall),
          ])),
        ),
      );
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.tone = PillTone.neutral});
  final String text;
  final PillTone tone;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      PillTone.good => (AppColors.successLight, AppColors.success),
      PillTone.warn => (AppColors.amberTint, AppColors.amberText),
      PillTone.bad => (AppColors.errorLight, AppColors.error),
      PillTone.info => (AppColors.infoLight, AppColors.secondary),
      PillTone.neutral => (AppColors.surfaceSoft, AppColors.grey800),
    };
    return Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)), child: Text(text, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600)));
  }
}

enum PillTone { good, warn, bad, info, neutral }

PillTone toneFor(String? s) => switch (s) {
      'RELEASED' || 'RESOLVED' || 'VERIFIED' || 'APPROVED' || 'CONFIRMED' || 'DELIVERED' || 'ACTIVE' => PillTone.good,
      'DISPUTED' || 'ISSUE' || 'FAILED' || 'REJECTED' || 'HIGH' || 'FROZEN' || 'SUSPENDED' => PillTone.bad,
      'UNDER_REVIEW' || 'MANUAL_REVIEW' || 'AWAITING_RESPONSE' || 'AWAITING_INFO' || 'MEDIUM' || 'PENDING' || 'AT_PARK' => PillTone.warn,
      'FUNDED' || 'IN_PROGRESS' || 'IN_TRANSIT' || 'OUT_FOR_DELIVERY' || 'BOOKED' || 'PICKED_UP' || 'READY_FOR_RELEASE' => PillTone.info,
      _ => PillTone.neutral,
    };

/// Runs an adminAction. Sensitive actions ask for a reason. Shows "sent for approval" when four-eyes kicks in.
/// [onResult] receives what a completed action returned (for example a link to hand on).
Future<bool> runAdminAction(BuildContext context, WidgetRef ref, String action, Map<String, dynamic> payload, {bool sensitive = false, String? confirmText, void Function(ActionResult result)? onResult}) async {
  String? reason;
  if (sensitive || confirmText != null) {
    final c = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
          title: Text(confirmText ?? tr.confirm),
          content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (sensitive) TextField(controller: c, autofocus: true, maxLines: 3, decoration: InputDecoration(labelText: tr.reasonSavedToTheAuditLog, border: OutlineInputBorder())),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr.confirm))],
        ));
    if (ok != true) return false;
    reason = c.text.trim();
    if (sensitive && reason.isEmpty) { if (context.mounted) _snack(context, tr.aReasonIsRequired); return false; }
  }
  try {
    final r = await ref.read(adminApiProvider).action(action, payload, reason: reason);
    // A queued request is carried out by the person who asked, from a page every staff member can open.
    if (context.mounted) _snack(context, r.pendingApprovalId == null ? r.message : '${r.message} Once a second admin approves, carry it out under “My access & security”.');
    if (r.ok) {
      adminActionDone();
      onResult?.call(r);
    }
    return r.ok;
  } catch (e) {
    if (context.mounted) _snack(context, '$e');
    return false;
  }
}

void _snack(BuildContext c, String t) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));

Future<String?> requestDataRevealReason(BuildContext context) async {
  final controller = TextEditingController();
  try {
    return await showDialog<String>(context: context, builder: (dialog) => AlertDialog(
      title: Text(tr.revealDetailsAudited),
      content: TextField(controller: controller, autofocus: true, maxLines: 3, maxLength: 1000,
        decoration: InputDecoration(labelText: tr.reasonSavedToTheAuditLog)),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr.cancel)),
        FilledButton(onPressed: () { if (controller.text.trim().length >= 5) Navigator.pop(dialog, controller.text.trim()); }, child: Text(tr.continue2e026))],
    ));
  } finally { controller.dispose(); }
}

class FileChip extends ConsumerWidget {
  const FileChip({super.key, required this.k, this.label});
  final String k;
  final String? label;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ActionChip(
        avatar: Icon(RegExp(r'\.(mp4|mov|m4v)$').hasMatch(k) ? Icons.play_circle_outline : RegExp(r'\.pdf$').hasMatch(k) ? Icons.picture_as_pdf_outlined : Icons.image_outlined, size: 16),
        label: Text(label ?? k.split('/').last, overflow: TextOverflow.ellipsis),
        onPressed: () async {
          try {
            final identityDocument = k.startsWith('kyc/') || k.startsWith('kyb/');
            final reason = identityDocument ? await requestDataRevealReason(context) : null;
            if (identityDocument && reason == null) return;
            final uri = await ref.read(adminApiProvider).fileUrl(k, revealReason: reason);
            await launchUrl(uri);
          } catch (e) { if (context.mounted) _snack(context, '$e'); }
        },
      );
}

class Section extends StatelessWidget {
  const Section({super.key, required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600))), if (trailing != null) trailing!]),
        const SizedBox(height: 10),
        child,
      ])));
}

/// Hash-chained delivery proof (photos, GPS, codes, timestamps) + chain verification badge.
class ProofChain extends StatelessWidget {
  const ProofChain({super.key, required this.events, required this.chain});
  final List events;
  final Map? chain;
  @override
  Widget build(BuildContext context) => Section(
        title: tr.proofChain,
        trailing: chain == null ? null : Pill(chain!['ok'] == true ? tr.chainIntact : tr.chainBroken, tone: chain!['ok'] == true ? PillTone.good : PillTone.bad),
        child: events.isEmpty ? Text(tr.noDeliveryEvents) : Column(children: [
          for (final e in events)
            ListTile(
              dense: true, contentPadding: EdgeInsets.zero,
              leading: Icon(e['type'] == 'ISSUE' ? Icons.error_outline : e['lat'] != null ? Icons.place_outlined : Icons.circle_outlined, size: 18, color: e['type'] == 'ISSUE' ? AppColors.error : null),
              title: Text('${e['type']} · ${e['source']}'),
              subtitle: Wrap(spacing: 6, runSpacing: 4, children: [
                Text('${when(e['occurredAt'])}${e['lat'] != null ? ' · ${(e['lat'] as num).toStringAsFixed(5)}, ${(e['lng'] as num).toStringAsFixed(5)}' : ''}${e['note'] != null ? ' · ${e['note']}' : ''}'),
                for (final k in (e['mediaKeys'] as List? ?? [])) FileChip(k: k as String),
              ]),
              trailing: Text((e['hash'] as String? ?? '').padRight(8).substring(0, 8), style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
            ),
        ]),
      );
}
