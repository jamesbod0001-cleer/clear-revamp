import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Service notices: what the team tells every customer while something outside Cleer is slow (a bank's transfers,
/// the banks' payout network, SMS codes, couriers). In Nigeria these happen often, and a customer whose transfer has
/// not shown assumes the worst. One notice in the app answers them all at once.
///
/// All staff can see what customers are being told. Supervisors and super admins post and end notices (the server
/// checks this again). A notice always ends by itself, and can never carry a link, phone number or account number
/// (amplify/functions/shared/service-notice.ts).
String noticeKindName(Object? kind) => switch ('$kind') {
      'PAYMENTS' => tr.snKindPayments,
      'PAYOUTS' => tr.snKindPayouts,
      'CODES' => tr.snKindCodes,
      'DELIVERY' => tr.snKindDelivery,
      _ => tr.snKindGeneral,
    };

/// Ready-made notices for the common cases, in calm, plain words. Staff can edit them before posting.
List<({String kind, String title, String body})> noticePresets() => [
      (kind: 'PAYMENTS', title: tr.snPresetBanksTitle, body: tr.snPresetBanksBody),
      (kind: 'PAYOUTS', title: tr.snPresetPayoutsTitle, body: tr.snPresetPayoutsBody),
      (kind: 'CODES', title: tr.snPresetCodesTitle, body: tr.snPresetCodesBody),
      (kind: 'DELIVERY', title: tr.snPresetDeliveryTitle, body: tr.snPresetDeliveryBody),
    ];

/// The stays staff can choose, in hours, never beyond the server's limit.
List<int> noticeHourChoices(int maxHours) => [for (final h in const [1, 3, 6, 12, 24, 48, 72]) if (h <= maxHours) h];

class NoticesPage extends ConsumerWidget {
  const NoticesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canPost = ref.watch(sessionProvider).value?.can('team.manage') == true;
    return PageScaffold(
      title: tr.snTitle,
      subtitle: tr.snSubtitle,
      child: AdminView(view: 'serviceNotices', builder: (context, d, refresh) {
        final rows = List<Map>.from(d['rows'] ?? const []);
        final limits = Map<String, dynamic>.from(d['limits'] ?? const {});
        final live = rows.where((r) => r['live'] == true).toList();
        final earlier = rows.where((r) => r['live'] != true).toList();

        Future<void> post() async {
          final notice = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _PostNoticeDialog(limits: limits));
          if (notice == null || !context.mounted) return;
          if (await runAdminAction(context, ref, 'notice.post', notice, sensitive: true, confirmText: tr.snPostConfirm('${notice['title']}', notice['hours'] as int))) refresh();
        }

        return ListView(children: [
          KitTile(
            icon: Icons.campaign_outlined,
            title: tr.snShowing(live.length),
            help: tr.snShowingHelp,
            note: canPost ? null : tr.snOnlySupervisors,
            trailing: canPost ? FilledButton.icon(key: const Key('postNotice'), onPressed: post, icon: const Icon(Icons.add, size: 16), label: Text(tr.snPost)) : null,
            child: KitTable(
              columns: [tr.snColNotice, tr.snColAbout, tr.snColUntil, tr.snColBy, ''],
              flex: const [8, 2, 3, 3, 2],
              empty: tr.snNoneShowing,
              rows: [
                for (final n in live)
                  KitTableRow([
                    Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      KitTable.cell('${n['title']}', strong: true),
                      const SizedBox(height: 2),
                      KitTable.cell('${n['body']}', lines: 4),
                    ]),
                    Align(alignment: Alignment.centerLeft, child: Pill(noticeKindName(n['kind']), tone: PillTone.info)),
                    KitTable.cell(when('${n['endsAt']}')),
                    KitTable.cell('${n['postedBy'] ?? '—'}'),
                    Align(
                      alignment: Alignment.centerRight,
                      child: canPost
                          ? TextButton(
                              onPressed: () async {
                                if (await runAdminAction(context, ref, 'notice.end', {'id': n['id']}, sensitive: true, confirmText: tr.snEndConfirm('${n['title']}'))) refresh();
                              },
                              child: Text(tr.snEnd),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ]),
              ],
            ),
          ),
          const SizedBox(height: 16),
          KitTile(
            icon: Icons.history,
            title: tr.snEarlier,
            help: tr.snEarlierHelp,
            child: KitTable(
              columns: [tr.snColNotice, tr.snColAbout, tr.snColShown, tr.snColEnded, tr.snColBy],
              flex: const [8, 2, 3, 4, 3],
              empty: tr.snNoEarlier,
              rows: [
                for (final n in earlier)
                  KitTableRow([
                    Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      KitTable.cell('${n['title']}', strong: true),
                      const SizedBox(height: 2),
                      KitTable.cell('${n['body']}', muted: true, lines: 3),
                    ]),
                    Align(alignment: Alignment.centerLeft, child: Pill(noticeKindName(n['kind']))),
                    KitTable.cell(when('${n['startsAt']}')),
                    KitTable.cell(n['endedAt'] != null ? tr.snEndedEarlyBy(when('${n['endedAt']}'), '${n['endedBy'] ?? '—'}') : when('${n['endsAt']}'), lines: 2),
                    KitTable.cell('${n['postedBy'] ?? '—'}'),
                  ]),
              ],
            ),
          ),
        ]);
      }),
    );
  }
}

class _PostNoticeDialog extends HookWidget {
  const _PostNoticeDialog({required this.limits});
  final Map<String, dynamic> limits;
  @override
  Widget build(BuildContext context) {
    final titleMax = (limits['titleMax'] as num?)?.toInt() ?? 60, bodyMax = (limits['bodyMax'] as num?)?.toInt() ?? 240;
    final hoursChoices = noticeHourChoices((limits['maxHours'] as num?)?.toInt() ?? 72);
    final defaultHours = (limits['defaultHours'] as num?)?.toInt() ?? 6;
    final presets = noticePresets();
    final preset = useState<int?>(null);
    final kind = useState('PAYMENTS');
    final hours = useState(hoursChoices.contains(defaultHours) ? defaultHours : hoursChoices.first);
    final title = useTextEditingController();
    final body = useTextEditingController();
    useListenable(title);
    useListenable(body);
    final ready = title.text.trim().length >= 4 && body.text.trim().length >= 10;

    void use(int? i) {
      preset.value = i;
      if (i == null) return;
      kind.value = presets[i].kind;
      title.text = presets[i].title;
      body.text = presets[i].body;
    }

    return AlertDialog(
      title: Text(tr.snPost),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.snRules, style: TextStyle(fontSize: 13, color: kitMuted)),
            const SizedBox(height: 14),
            DropdownButtonFormField<int?>(
              initialValue: preset.value,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr.snStartFrom, border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem<int?>(value: null, child: Text(tr.snWriteOwn)),
                for (var i = 0; i < presets.length; i++) DropdownMenuItem<int?>(value: i, child: Text(presets[i].title, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: use,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('kind-${kind.value}'),
              initialValue: kind.value,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr.snAbout, border: const OutlineInputBorder()),
              items: [for (final k in const ['PAYMENTS', 'PAYOUTS', 'CODES', 'DELIVERY', 'GENERAL']) DropdownMenuItem(value: k, child: Text(noticeKindName(k)))],
              onChanged: (v) => kind.value = v ?? 'GENERAL',
            ),
            const SizedBox(height: 12),
            TextField(key: const Key('noticeTitle'), controller: title, maxLength: titleMax, decoration: InputDecoration(labelText: tr.snHeading, border: const OutlineInputBorder())),
            const SizedBox(height: 4),
            TextField(key: const Key('noticeBody'), controller: body, maxLength: bodyMax, minLines: 3, maxLines: 6, decoration: InputDecoration(labelText: tr.snMessage, border: const OutlineInputBorder())),
            const SizedBox(height: 4),
            DropdownButtonFormField<int>(
              initialValue: hours.value,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr.snHours, border: const OutlineInputBorder()),
              items: [for (final h in hoursChoices) DropdownMenuItem(value: h, child: Text(h == 1 ? tr.snOneHour : tr.snHoursOption(h)))],
              onChanged: (v) => hours.value = v ?? hours.value,
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr.cancel)),
        FilledButton(
          key: const Key('noticeContinue'),
          onPressed: ready ? () => Navigator.pop(context, {'kind': kind.value, 'title': title.text.trim(), 'body': body.text.trim(), 'hours': hours.value}) : null,
          child: Text(tr.continue2e026),
        ),
      ],
    );
  }
}
