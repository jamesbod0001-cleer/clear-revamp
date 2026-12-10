import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer_core/cleer_core.dart' show DataFailure;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/security_lock_provider.dart' show securityLockProvider;
import 'package:cleer/ui/security/takeover/takeover_screens.dart' show TakeoverScreen;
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
          loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(failureText(e), textAlign: TextAlign.center),
                  TextButton(
                    onPressed: () => ref.invalidate(activityDetailsProvider(id)),
                    child: Text(tr.tryAgain),
                  ),
                ],
              ),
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
                // Alerts-Map: the account was locked to keep it safe. Opens the lock pages while it is still locked.
                if (data['accountLock'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(
                      key: const ValueKey('activity-account-lock'),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          final lock = await ref.refresh(securityLockProvider.future);
                          if (!context.mounted) return;
                          if (lock.locked) {
                            await TakeoverScreen.open(context, lock);
                          } else {
                            messenger.showSnackBar(SnackBar(content: Text(tr.activityLockLifted)));
                          }
                        } catch (e) {
                          messenger.showSnackBar(SnackBar(content: Text(failureText(e))));
                        }
                      },
                      child: Text(tr.activityOpenAccountLock),
                    ),
                  ),
                // Alerts-Map: "New sign-in on another phone" opens the signed-in devices page.
                if (data['accountDevices'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(
                      key: const ValueKey('activity-account-devices'),
                      onPressed: () => const SignedInDevicesRoute().push(context),
                      child: Text(tr.activityOpenDevices),
                    ),
                  ),
                // A shop team invite: it is accepted or declined in Business tools.
                if (data['businessTools'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(
                      onPressed: () => const BusinessToolsRoute().push(context),
                      child: Text(tr.activityOpenBusinessTools),
                    ),
                  ),
                // A seller not yet on a deal: open the link they were sent (a price answer, for one).
                if (data['linkShortCode'] case final String code)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(onPressed: () => AcceptAgreementRoute(shortCode: code).push(context), child: Text(tr.openTheDeal)),
                  ),
                if (data['findRequests'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(onPressed: () => const NearbyStorefrontsRoute().push(context), child: Text(tr.seeYourRequests)),
                  ),
                if (data['wantedNearYou'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(onPressed: () => const WantedNearYouRoute().push(context), child: Text(tr.seeWhatBuyersWant)),
                  ),
                // A shop's first deal on Cleer: the quickest way to more buyers is a payment link for their bio.
                if (data['sellerStart'] == true) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(onPressed: () => PaymentLinksRoute().push(context), child: Text(tr.createAPaymentLink)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton(onPressed: () => StorefrontRoute().push(context), child: Text(tr.seeHowToOpenMyShop)),
                  ),
                ],
                if (data['trustScore'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: FilledButton(
                      key: const ValueKey('activity-trust-score'),
                      onPressed: () => const TrustScoreRoute().push(context),
                      child: Text(tr.xtraTrustSeeWhy),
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
