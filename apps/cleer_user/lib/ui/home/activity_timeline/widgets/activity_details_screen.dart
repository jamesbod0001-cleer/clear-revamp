import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

final activityDetailsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>(
      (ref, id) async => Map<String, dynamic>.from(
        await runGrowth(
          ref.watch(growthRepositoryProvider),
          'activityDetails',
          {'id': id},
        ),
      ),
    );

class ActivityDetailsScreen extends ConsumerWidget {
  const ActivityDetailsScreen({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text(tr.activityDetails)),
    body: ref
        .watch(activityDetailsProvider(id))
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(activityDetailsProvider(id)),
              child: Text(tr.retryActivity),
            ),
          ),
          data: (data) {
            final a = data['activity'] as Map;
            final at = DateTime.tryParse(a['createdAt'] as String? ?? '');
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  a['heading'] as String? ?? '',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (at != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      DateFormat.yMMMd().add_jm().format(at.toLocal()),
                    ),
                  ),
                Text(a['supportingText'] as String? ?? ''),
                if (a['formattedAmount'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      '${a['formattedAmount']}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                if (a['description'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text('${a['description']}'),
                  ),
                if (data['agreementId'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(
                      onPressed: () => AgreementDetailsRoute(
                        id: data['agreementId'],
                      ).push(context),
                      child: Text(tr.openRelatedAgreement),
                    ),
                  ),
              ],
            );
          },
        ),
  );
}
