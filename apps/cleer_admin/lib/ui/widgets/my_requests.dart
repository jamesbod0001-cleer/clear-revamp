import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/data/staff_rules.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Requests I sent to a second admin: carry out the approved ones (each works once), see the waiting, rejected and
/// expired ones. Shown where every staff member can reach it, because only the person who asked can carry one out.
class MyRequests extends ConsumerWidget {
  const MyRequests({super.key, this.onDone});
  final VoidCallback? onDone;
  @override
  Widget build(BuildContext context, WidgetRef ref) => AdminView(view: 'myApprovals', builder: (context, d, refresh) {
        final rows = List<Map>.from(d);
        if (rows.isEmpty) return const SizedBox.shrink();
        return Padding(padding: const EdgeInsets.only(bottom: 12), child: KitTile(
          icon: Icons.outbox_outlined, tone: PillTone.info,
          title: 'Your requests',
          help: 'Things you asked a second admin to approve. Once one is approved, press “Carry out” to make the change. It works once, and an approval lasts 24 hours from when you asked.',
          child: KitTable(
            columns: const ['Request', 'Why', 'Asked', 'Status'], flex: const [4, 5, 2, 3],
            rows: [
              for (final a in rows)
                KitTableRow([
                  KitTable.cell(actionName(a['action']), strong: true),
                  KitTable.cell('${a['reason'] ?? ''}'.isEmpty ? '—' : '${a['reason']}'),
                  KitTable.cell(when(a['createdAt']), muted: true),
                  canCarryOut(a)
                      ? FilledButton(onPressed: () async {
                          ActionResult? result;
                          final ok = await runAdminAction(context, ref, 'approval.execute', {'id': a['id']}, sensitive: true, confirmText: 'Carry out this approved request now?', onResult: (r) => result = r);
                          if (!ok) return;
                          refresh();
                          onDone?.call();
                          final data = result?.data;
                          if (context.mounted && data is Map && data['url'] is String) await showPreparedLink(context, '${data['url']}', data['email'] as String?);
                        }, child: const Text('Carry out'))
                      : Pill(a['status'] == 'EXPIRED' ? 'Expired' : statusWords(a['status']), tone: a['status'] == 'EXPIRED' ? PillTone.neutral : toneFor(a['status'])),
                ]),
            ],
          ),
        ));
      });
}

/// A prepared file (a customer's data export) is handed to staff as a link. The link is short-lived: it can stop
/// working within hours, so staff are told to send it now and how to get another.
Future<void> showPreparedLink(BuildContext context, String url, String? email) => showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('The file is ready'),
        content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(email == null || email.isEmpty
              ? 'Copy this link and send it to the customer’s confirmed email address now. It can stop working within hours, so ask them to download the file today.'
              : 'Copy this link and email it to $email, the address the customer confirmed, now. It can stop working within hours, so ask them to download the file today.'),
          const SizedBox(height: 10),
          SelectableText(url, maxLines: 3, style: const TextStyle(fontSize: 12.5, color: kitMuted)),
          const SizedBox(height: 6),
          const Text('This link is shown once. If you lose it, or it has stopped working, press “Prepare the export” again on the customer’s case under “Problems to fix” to get a new one.', style: TextStyle(fontSize: 12.5, color: kitMuted)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Close')),
          FilledButton.icon(icon: const Icon(Icons.copy, size: 16), label: const Text('Copy link'), onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (d.mounted) ScaffoldMessenger.of(d).showSnackBar(const SnackBar(content: Text('Link copied.')));
          }),
        ],
      ),
    );
