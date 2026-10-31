import 'package:cleer_admin/data/admin_api.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

final _n = NumberFormat('#,##0');
String naira(num? v) => '₦${_n.format(v ?? 0)}';
String when(String? iso) => iso == null ? '—' : DateFormat('d MMM, HH:mm').format(DateTime.parse(iso).toLocal());

class PageScaffold extends StatelessWidget {
  const PageScaffold({super.key, required this.title, required this.child, this.actions = const [], this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
              if (subtitle != null) Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
            ])),
            ...actions,
          ]),
          const SizedBox(height: 16),
          Expanded(child: child),
        ]),
      );
}

/// Loads an adminQuery view and renders it; shows errors with retry.
class ViewBuilder extends ConsumerWidget {
  const ViewBuilder({super.key, required this.view, this.params = const {}, required this.builder});
  final String view;
  final Map<String, dynamic> params;
  final Widget Function(BuildContext, dynamic data, VoidCallback refresh) builder;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = vk(view, params);
    return ref.watch(viewProvider(key)).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text('$e'), TextButton(onPressed: () => ref.invalidate(viewProvider(key)), child: const Text('Retry'))])),
          data: (d) => builder(context, d, () => ref.invalidate(viewProvider(key))),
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
            Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: alert ? const Color(0xFF9F1B1D) : null)),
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
      PillTone.good => (const Color(0xFFEEFDF3), const Color(0xFF005833)),
      PillTone.warn => (const Color(0xFFFDF0E1), const Color(0xFF7A5320)),
      PillTone.bad => (const Color(0xFFFBEEF2), const Color(0xFF9F1B1D)),
      PillTone.info => (const Color(0xFFEBF1FC), const Color(0xFF030551)),
      PillTone.neutral => (const Color(0xFFF0F1F3), const Color(0xFF424742)),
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
Future<bool> runAdminAction(BuildContext context, WidgetRef ref, String action, Map<String, dynamic> payload, {bool sensitive = false, String? confirmText}) async {
  String? reason;
  if (sensitive || confirmText != null) {
    final c = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
          title: Text(confirmText ?? 'Confirm'),
          content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (sensitive) TextField(controller: c, autofocus: true, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason (saved to the audit log)', border: OutlineInputBorder())),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Confirm'))],
        ));
    if (ok != true) return false;
    reason = c.text.trim();
    if (sensitive && reason.isEmpty) { if (context.mounted) _snack(context, 'A reason is required.'); return false; }
  }
  try {
    final r = await ref.read(adminApiProvider).action(action, payload, reason: reason);
    if (context.mounted) _snack(context, r.message);
    return r.ok;
  } catch (e) {
    if (context.mounted) _snack(context, '$e');
    return false;
  }
}

void _snack(BuildContext c, String t) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));

class FileChip extends ConsumerWidget {
  const FileChip({super.key, required this.k, this.label});
  final String k;
  final String? label;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ActionChip(
        avatar: Icon(RegExp(r'\.(mp4|mov|m4v)$').hasMatch(k) ? Icons.play_circle_outline : RegExp(r'\.pdf$').hasMatch(k) ? Icons.picture_as_pdf_outlined : Icons.image_outlined, size: 16),
        label: Text(label ?? k.split('/').last, overflow: TextOverflow.ellipsis),
        onPressed: () async => launchUrl(await ref.read(adminApiProvider).fileUrl(k)),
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
        title: 'Proof chain',
        trailing: chain == null ? null : Pill(chain!['ok'] == true ? 'Chain intact' : 'Chain broken', tone: chain!['ok'] == true ? PillTone.good : PillTone.bad),
        child: events.isEmpty ? const Text('No delivery events.') : Column(children: [
          for (final e in events)
            ListTile(
              dense: true, contentPadding: EdgeInsets.zero,
              leading: Icon(e['type'] == 'ISSUE' ? Icons.error_outline : e['lat'] != null ? Icons.place_outlined : Icons.circle_outlined, size: 18, color: e['type'] == 'ISSUE' ? const Color(0xFF9F1B1D) : null),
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
