import 'package:cleer_admin/ui/pages/suspend_account_dialog.dart';
import 'package:cleer_admin/ui/pages/customer_support_panel.dart';
import 'dart:math';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:go_router/go_router.dart';

const registrationStages = {
  'CONTACT_PENDING': 'Contact verification pending',
  'PROFILE_PENDING': 'Profile setup pending',
  'PROFILE_CREATED': 'Profile created',
  'PASSWORD_ACTION_REQUIRED': 'Password action required',
  'ACCOUNT_RESTRICTED': 'Account restricted',
  'ACCOUNT_REVIEW': 'Account record needs review',
};

/// Short names for the sign-up stages, for the filter and the table.
const _stageWords = {
  'CONTACT_PENDING': 'Contact not confirmed',
  'PROFILE_PENDING': 'Profile not set up',
  'PROFILE_CREATED': 'Signed up',
  'PASSWORD_ACTION_REQUIRED': 'Password needs action',
  'ACCOUNT_RESTRICTED': 'Restricted',
  'ACCOUNT_REVIEW': 'Needs review',
};
const _accountWords = {'ACTIVE': 'Active', 'FROZEN': 'Frozen', 'SUSPENDED': 'Suspended', 'CLOSED': 'Closed'};

/// Everyone who has signed up, with search and a filter for how far they got. Tap a row to open the customer.
class CustomersPage extends HookConsumerWidget {
  const CustomersPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final search = useTextEditingController();
    final query = useState('');
    final stage = useState<String?>(null);
    final cursors = useState<List<String>>([]);
    void reset() => cursors.value = [];
    void pickStage(String? v) {
      stage.value = v;
      reset();
    }

    return PageScaffold(
      title: 'Customers',
      subtitle: 'Find a customer and open their page. This lists everyone who has signed up, including people who did not finish.',
      actions: [
        SizedBox(
          width: 340,
          child: TextField(
            controller: search,
            onSubmitted: (v) {
              query.value = v.trim();
              reset();
            },
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Colors.white,
              border: const OutlineInputBorder(),
              hintText: 'Search name, email, phone or ID',
              suffixIcon: IconButton(
                tooltip: 'Search customers',
                icon: const Icon(Icons.search),
                onPressed: () {
                  query.value = search.text.trim();
                  reset();
                },
              ),
            ),
          ),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              KitSwitch<String>(
                options: {'': 'All customers', ..._stageWords},
                value: stage.value ?? '',
                onChanged: (v) => pickStage(v == '' ? null : v),
              ),
              if (query.value.isNotEmpty || stage.value != null)
                TextButton(
                  onPressed: () {
                    search.clear();
                    query.value = '';
                    stage.value = null;
                    reset();
                  },
                  child: const Text('Clear search and filter'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: AdminView(
              view: 'customers',
              params: {
                'q': query.value,
                if (stage.value != null) 'stage': stage.value,
                if (cursors.value.isNotEmpty) 'after': cursors.value.last,
              },
              builder: (context, data, refresh) {
                final rows = List<Map>.from(data['customers']);
                final summary = data['summary'] as Map;
                return ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    KitRow(perRow: 4, children: [
                      KitStat(label: 'Everyone signed up', value: '${summary['total'] ?? 0}', hint: 'All customer accounts', icon: Icons.people_outline, tone: PillTone.info,
                          selected: stage.value == null, onTap: () => pickStage(null)),
                      KitStat(label: 'Finished sign-up', value: '${summary['profiles'] ?? 0}', hint: 'Have a profile', icon: Icons.check_circle_outline, tone: PillTone.good),
                      KitStat(label: 'Contact not confirmed', value: '${summary['contactPending'] ?? 0}', hint: 'Phone or email not confirmed yet', icon: Icons.mark_email_unread_outlined,
                          tone: (summary['contactPending'] ?? 0) > 0 ? PillTone.warn : PillTone.neutral, selected: stage.value == 'CONTACT_PENDING', onTap: () => pickStage('CONTACT_PENDING')),
                      KitStat(label: 'Profile not set up', value: '${summary['profilePending'] ?? 0}', hint: 'Confirmed, but stopped there', icon: Icons.person_add_alt,
                          tone: (summary['profilePending'] ?? 0) > 0 ? PillTone.warn : PillTone.neutral, selected: stage.value == 'PROFILE_PENDING', onTap: () => pickStage('PROFILE_PENDING')),
                    ]),
                    const SizedBox(height: 12),
                    KitTile(
                      icon: Icons.people_outline,
                      title: query.value.isEmpty && stage.value == null ? 'Customers (${data['total']})' : 'Matching customers (${data['total']})',
                      help: 'Tap a customer to see their sign-in, ID check, deliveries and deals. Phone and email are partly hidden until you ask to see them on the customer’s page. Staff accounts are not listed.',
                      child: KitTable(
                        columns: const ['Customer', 'Phone', 'Sign-up', 'ID check', 'Account', 'Joined'],
                        flex: const [5, 3, 3, 2, 2, 3],
                        empty: 'No customers match these filters.',
                        rows: [
                          for (final c in rows)
                            KitTableRow(
                              onTap: () => context.go('/customers/${Uri.encodeComponent(c['id'])}'),
                              [
                                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                  Text('${c['displayName']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kitInk)),
                                  Text(c['email'] != null ? '${c['email']}' : 'ID ${c['id']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: kitMuted)),
                                ]),
                                KitTable.cell('${c['phoneNumber'] ?? 'None'}'),
                                KitTable.cell(_stageWords['${c['stage']}'] ?? codeWords(c['stage'])),
                                Pill(_verificationLabel(c['kycTier']), tone: _verificationLabel(c['kycTier']) == 'Verified' ? PillTone.good : PillTone.neutral),
                                Pill(_accountWords['${c['accountStatus'] ?? 'ACTIVE'}'] ?? codeWords(c['accountStatus']), tone: toneFor('${c['accountStatus'] ?? 'ACTIVE'}')),
                                KitTable.cell(when(c['createdAt']), muted: true),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.chevron_left, size: 18),
                          onPressed: cursors.value.isEmpty
                              ? null
                              : () => cursors.value = cursors.value.sublist(
                                  0,
                                  cursors.value.length - 1,
                                ),
                          label: const Text('Previous'),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.chevron_right, size: 18),
                          iconAlignment: IconAlignment.end,
                          onPressed: data['nextCursor'] == null
                              ? null
                              : () => cursors.value = [
                                  ...cursors.value,
                                  data['nextCursor'] as String,
                                ],
                          label: const Text('Next'),
                        ),
                        IconButton(
                          tooltip: 'Refresh customers',
                          onPressed: refresh,
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class CustomerJourneyPage extends HookConsumerWidget {
  const CustomerJourneyPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revealReason = useState<String?>(null);
    final busy = useState(false);
    final pendingCase = useRef<Map<String, String>?>(null);
    final session = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'Customer',
      actions: [
        IconButton(
          tooltip: 'Back to customers',
          onPressed: () => context.go('/customers'),
          icon: const Icon(Icons.arrow_back),
        ),
      ],
      child: AdminView(
        view: 'customerJourney',
        params: {
          'id': id,
          if (revealReason.value != null) ...{
            'reveal': true,
            'reason': revealReason.value,
          },
        },
        builder: (context, data, refresh) {
          final c = data['customer'] as Map;
          Future<void> createCase() async {
            final subject = await _caseSubject(context);
            if (subject == null || !context.mounted) return;
            busy.value = true;
            try {
              // The same request id is reused on a retry so a timeout cannot create two cases.
              final requestId = pendingCase.value?['subject'] == subject
                  ? pendingCase.value!['requestId']!
                  : List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
              pendingCase.value = {'subject': subject, 'requestId': requestId};
              final result = await ref.read(adminApiProvider).action('support.createCase', {'userId': id, 'subject': subject, 'requestId': requestId});
              if (result.ok) pendingCase.value = null;
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.message)));
                refresh();
              }
            } catch (e) {
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
            } finally {
              if (context.mounted) busy.value = false;
            }
          }

          return CustomerWorkspace(
            id: id,
            journey: data as Map,
            stageLabel: registrationStages[c['stage']] ?? '${c['stage']}',
            revealed: revealReason.value != null,
            onToggleReveal: () async {
              if (revealReason.value != null) {
                revealReason.value = null;
                return;
              }
              final reason = await requestDataRevealReason(context);
              if (context.mounted && reason != null) revealReason.value = reason;
            },
            onCreateCase: session?.can('support.reply') == true && c['profileExists'] == true && !busy.value ? createCase : null,
            onSuspend: () async {
              final done = await showSuspendAccountDialog(context, ref, userId: id, name: '${c['displayName']}', accountStatus: '${c['accountStatus']}');
              if (done) refresh();
            },
          );
        },
      ),
    );
  }
}

Future<String?> _caseSubject(BuildContext context) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Create customer support case'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Creates an in-app case. No message is sent automatically.',
          ),
          TextField(
            controller: controller,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Subject'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final v = controller.text.trim();
            if (v.length >= 3) Navigator.pop(d, v);
          },
          child: const Text('Create case'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

String _verificationLabel(Object? kycTier) => switch (kycTier) {
      'NIN' || 'BUSINESS' => 'Verified',
      _ => 'Not yet',
    };
