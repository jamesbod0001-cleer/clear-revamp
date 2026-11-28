import 'dart:math';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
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
String _proof(dynamic value) => value == true
    ? 'Verified'
    : value == false
    ? 'Not verified'
    : 'Unknown';

class CustomersPage extends HookConsumerWidget {
  const CustomersPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final search = useTextEditingController();
    final query = useState('');
    final stage = useState<String?>(null);
    final cursors = useState<List<String>>([]);
    void reset() => cursors.value = [];
    return PageScaffold(
      title: 'Customers',
      subtitle: 'Registrations, account setup and customer journeys',
      child: Column(
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 320,
                child: TextField(
                  controller: search,
                  onSubmitted: (v) {
                    query.value = v.trim();
                    reset();
                  },
                  decoration: InputDecoration(
                    labelText: 'Name, email, phone or customer ID',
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
              SizedBox(
                width: 290,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: ValueKey(stage.value),
                  initialValue: stage.value ?? '',
                  decoration: const InputDecoration(
                    labelText: 'Registration stage',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('All customers'),
                    ),
                    for (final e in registrationStages.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) {
                    stage.value = v == '' ? null : v;
                    reset();
                  },
                ),
              ),
              TextButton(
                onPressed: () {
                  search.clear();
                  query.value = '';
                  stage.value = null;
                  reset();
                },
                child: const Text('Clear filters'),
              ),
            ],
          ),
          const SizedBox(height: 16),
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
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final item in [
                          ('Registrations', 'total'),
                          ('Profiles', 'profiles'),
                          ('Contact pending', 'contactPending'),
                          ('Profile pending', 'profilePending'),
                        ])
                          SizedBox(
                            width: 170,
                            child: Kpi(
                              label: item.$1,
                              value: '${summary[item.$2] ?? 0}',
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Current account records, including incomplete signups. Staff accounts are excluded. This is not a log of every signup attempt.',
                    ),
                    const SizedBox(height: 12),
                    Section(
                      title: '${data['total']} matching customers',
                      child: rows.isEmpty
                          ? const Text('No customers match these filters.')
                          : Column(
                              children: [
                                for (final c in rows)
                                  ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: const CircleAvatar(
                                      child: Icon(Icons.person_outline),
                                    ),
                                    title: Text('${c['displayName']}'),
                                    subtitle: Text(
                                      '${c['email'] ?? c['phoneNumber'] ?? c['id']}\n${registrationStages[c['stage']] ?? c['stage']} · ${when(c['createdAt'])}',
                                    ),
                                    isThreeLine: true,
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => context.go(
                                      '/customers/${Uri.encodeComponent(c['id'])}',
                                    ),
                                  ),
                              ],
                            ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: cursors.value.isEmpty
                              ? null
                              : () => cursors.value = cursors.value.sublist(
                                  0,
                                  cursors.value.length - 1,
                                ),
                          child: const Text('Previous'),
                        ),
                        TextButton(
                          onPressed: data['nextCursor'] == null
                              ? null
                              : () => cursors.value = [
                                  ...cursors.value,
                                  data['nextCursor'] as String,
                                ],
                          child: const Text('Next'),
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
      title: 'Customer journey',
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
          final proof = c['verification'] as Map;
          Widget records(String title, String key, String? Function(Map) path) {
            final rows = List<Map>.from(data[key] ?? []);
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Section(
                title: '$title (${rows.length})',
                child: rows.isEmpty
                    ? const Text('No records yet.')
                    : Column(
                        children: [
                          for (final r in rows)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                '${r['shortCode'] ?? r['subject'] ?? r['title'] ?? r['kind'] ?? r['id']}',
                              ),
                              subtitle: Text(
                                [
                                  r['status'],
                                  r['role'],
                                  if (r['amount'] is num) naira(r['amount']),
                                  if (r['rewardAmount'] is num)
                                    naira(r['rewardAmount']),
                                  when(r['createdAt']),
                                ].whereType<String>().join(' · '),
                              ),
                              trailing: path(r) == null
                                  ? null
                                  : const Icon(Icons.chevron_right),
                              onTap: path(r) == null
                                  ? null
                                  : () => context.go(path(r)!),
                            ),
                        ],
                      ),
              ),
            );
          }

          return ListView(
            children: [
              Section(
                title: '${c['displayName']}',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText('Customer ID: $id'),
                    Text(
                      '${c['email'] ?? 'No email'} · ${c['phoneNumber'] ?? 'No phone'}',
                    ),
                    const SizedBox(height: 8),
                    Pill(registrationStages[c['stage']] ?? '${c['stage']}'),
                    const SizedBox(height: 8),
                    Text(
                      'Registered: ${when(c['createdAt'])}\nEmail: ${_proof(proof['email'])} · Phone: ${_proof(proof['sms'])}\nIdentity tier: ${c['kycTier']} · Account: ${c['accountStatus']}',
                    ),
                    const Text(
                      'Email verification does not verify the phone. A profile record does not mean identity verification or all setup steps are complete.',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (session?.can('pii.reveal') == true)
                          TextButton(
                            onPressed: () async {
                              if (revealReason.value != null) {
                                revealReason.value = null;
                                return;
                              }
                              final reason = await requestDataRevealReason(
                                context,
                              );
                              if (context.mounted && reason != null)
                                revealReason.value = reason;
                            },
                            child: Text(
                              revealReason.value == null
                                  ? 'Reveal contact details'
                                  : 'Hide contact details',
                            ),
                          ),
                        if (session?.can('support.reply') == true &&
                            c['profileExists'] == true)
                          TextButton(
                            onPressed: busy.value
                                ? null
                                : () async {
                                    final subject = await _caseSubject(context);
                                    if (subject == null || !context.mounted)
                                      return;
                                    busy.value = true;
                                    try {
                                      final requestId = pendingCase.value?['subject'] == subject ? pendingCase.value!['requestId']! : List.generate(
                                        16,
                                        (_) => Random.secure()
                                            .nextInt(256)
                                            .toRadixString(16)
                                            .padLeft(2, '0'),
                                      ).join();
                                      pendingCase.value = {'subject': subject, 'requestId': requestId};
                                      final result = await ref
                                          .read(adminApiProvider)
                                          .action('support.createCase', {
                                            'userId': id,
                                            'subject': subject,
                                            'requestId': requestId,
                                          });
                                      if (result.ok) pendingCase.value = null;
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(result.message),
                                          ),
                                        );
                                        refresh();
                                      }
                                    } catch (e) {
                                      if (context.mounted)
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(content: Text('$e')),
                                        );
                                    } finally {
                                      if (context.mounted) busy.value = false;
                                    }
                                  },
                            child: const Text('Create support case'),
                          ),
                        if (session?.can('kyc.review') == true)
                          TextButton(
                            onPressed: () => context.go('/verification'),
                            child: const Text('Verification queue'),
                          ),
                        if (session?.can('account.actions') == true ||
                            session?.can('risk.manage') == true)
                          TextButton(
                            onPressed: () => context.go(
                              '/risk/user/${Uri.encodeComponent(id)}',
                            ),
                            child: const Text('Account & risk controls'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              records(
                'Verification reviews',
                'verification',
                (_) =>
                    session?.can('kyc.review') == true ? '/verification' : null,
              ),
              records(
                'Agreements',
                'agreements',
                (r) => '/transactions/${r['id']}',
              ),
              records(
                'Payments',
                'payments',
                (r) => '/transactions/${r['agreementId']}',
              ),
              records(
                'Deliveries',
                'deliveries',
                (r) =>
                    session?.can('delivery.manage') == true ||
                        session?.can('risk.manage') == true
                    ? '/deliveries/${r['id']}'
                    : null,
              ),
              records(
                'Disputes',
                'disputes',
                (r) =>
                    [
                      'support.reply',
                      'dispute.decide',
                      'refund.issue',
                      'risk.manage',
                    ].any((p) => session?.can(p) == true)
                    ? '/disputes/${r['id']}'
                    : null,
              ),
              records(
                'Payouts',
                'payouts',
                (r) => '/transactions/${r['agreementId']}',
              ),
              records(
                'Refunds',
                'refunds',
                (r) => '/transactions/${r['agreementId']}',
              ),
              records('Referral rewards', 'referrals', (_) => null),
              records(
                'In-app support',
                'support',
                (r) => session?.can('support.reply') == true
                    ? '/support/${r['id']}'
                    : null,
              ),
              records(
                'Agreement timeline',
                'timeline',
                (r) => r['kind'] == 'AGREEMENT'
                    ? '/transactions/${r['entityId']}'
                    : null,
              ),
              const Text(
                'Only recorded events are shown. Historical OTP attempts, browsing activity and WhatsApp history from the phone app are not imported.',
              ),
            ],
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
