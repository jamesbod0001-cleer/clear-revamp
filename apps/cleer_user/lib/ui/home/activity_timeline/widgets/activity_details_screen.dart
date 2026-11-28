import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer_core/cleer_core.dart' show DataFailure;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

final activityDetailsProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
      if (ref.watch(guestModeProvider)) {
        final activity = SampleData.activities
            .where((a) => a.id == id)
            .firstOrNull;
        if (activity == null) throw DataFailure.notFound();
        return {
          'activity': {
            'heading': activity.heading,
            'supportingText': activity.supportingText,
            'formattedAmount': activity.formattedAmount,
            'description': activity.description,
            'createdAt': activity.createdAt?.toIso8601String(),
          },
          'agreementId': activity.entityId,
        };
      }
      return Map<String, dynamic>.from(
        await runGrowth(
          ref.watch(growthRepositoryProvider),
          'activityDetails',
          {'id': id},
        ),
      );
    });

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
                if (data['retainer'] case {
                  'handle': final String handle,
                  'slug': final String slug,
                })
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(
                      onPressed: () => PaymentLinkCheckoutRoute(
                        handle: handle,
                        slug: slug,
                      ).push(context),
                      child: Text(tr.businessOpenMonth),
                    ),
                  ),
                if (data['storefrontHandle'] case final String handle)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(
                      onPressed: () =>
                          PublicStorefrontRoute(handle: handle).push(context),
                      child: Text(tr.businessRestockOpenShop),
                    ),
                  ),
                if (data['agreementId'] case final String id
                    when data['completionFollowup'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(
                      onPressed: () => ReceiptRoute(
                        id: id,
                        counterparty:
                            data['counterpartyName'] as String? ?? tr.seller,
                      ).push(context),
                      child: Text(tr.receipt),
                    ),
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
