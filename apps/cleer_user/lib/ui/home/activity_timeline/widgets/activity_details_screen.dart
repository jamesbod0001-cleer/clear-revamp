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
import 'package:cleer/ui/common/cleer_kit.dart' show KitCard;
import 'package:cleer/ui/common/flow_page.dart' show FlowRow;
import 'package:cleer/ui/core/format/naira.dart';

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
          'deal': _sampleDeal(activity.entityId),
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

/// Activity-Detail in preview: the sample deal behind a sample alert, shaped like the server's `deal`.
Map<String, dynamic>? _sampleDeal(String? id) {
  final a = [...SampleData.ongoingAgreements, ...SampleData.completedAgreements].where((x) => x.id == id).firstOrNull;
  if (a == null) return null;
  final other = a.sender?.id == SampleData.guestUser.id ? a.recipient : a.sender;
  final last = other?.lastName ?? '';
  return {
    'shortCode': a.shortCode,
    'title': a.description,
    'amount': a.amount,
    'counterparty': other == null ? null : (last.isEmpty ? other.firstName : '${other.firstName} ${last[0]}.'),
  };
}

/// "Today, 10:53 AM · Sofa set": when it happened, and which deal.
String activityWhen(DateTime at, String? title, {DateTime? now}) {
  final local = at.toLocal();
  final today = now ?? DateTime.now();
  final day = DateTime(local.year, local.month, local.day);
  final diff = DateTime(today.year, today.month, today.day).difference(day).inDays;
  final time = DateFormat('h:mm a').format(local);
  final when = diff == 0 ? '${tr.today}, $time' : diff == 1 ? '${tr.yesterday}, $time' : DateFormat.yMMMd().add_jm().format(local);
  return (title ?? '').isEmpty ? when : '$when · $title';
}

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
            final deal = data['deal'] is Map ? Map<String, dynamic>.from(data['deal'] as Map) : null;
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
                      activityWhen(at, (deal?['title'] ?? a['description']) as String?),
                      key: const Key('activity-when'),
                    ),
                  ),
                Text(a['supportingText'] as String? ?? ''),
                if (deal != null)
                  // Activity-Detail: the deal behind the alert, in rows.
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: KitCard(
                      key: const Key('activity-deal'),
                      child: Column(children: [
                        FlowRow(tr.activityRowDeal, ['#${deal['shortCode']}', if (deal['counterparty'] is String) deal['counterparty'] as String].join(' · ')),
                        if (deal['amount'] is num) FlowRow(tr.activityRowAmount, naira(deal['amount'] as num), strong: true)
                        else if (a['formattedAmount'] != null) FlowRow(tr.activityRowAmount, '${a['formattedAmount']}', strong: true),
                        if (DateTime.tryParse('${deal['checksUntil']}') case final DateTime until)
                          FlowRow(tr.activityRowChecksBy, DateFormat('EEE d MMM, h:mm a').format(until.toLocal())),
                      ]),
                    ),
                  )
                else ...[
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
                ],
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
                      child: Text(tr.openTheDeal),
                    ),
                  ),
              ],
            );
          },
        ),
  );
}
