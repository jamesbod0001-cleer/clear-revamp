import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/domain/providers/activity/activity_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer/ui/core/widgets/user_profile_pill.dart';
import 'package:cleer_core/models/activity/activity.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class ActivityTimelineScreen extends HookConsumerWidget {
  const ActivityTimelineScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final guest = ref.watch(guestModeProvider);
    // Opening a preview must not attempt authenticated read-status mutations.
    useEffect(() {
      if (guest) return null;
      // Marked on the server first; the rows already on screen then show as read without reading the feed again.
      markActivitiesRead(
        ref.read(growthRepositoryProvider),
      ).then((_) {
        if (context.mounted) ref.read(userActivitiesProvider.notifier).markAllReadLocally();
      }).catchError((_) {});
      return null;
    }, [guest]);

    final user = ref.watch(userProfileProvider).value;
    final activitiesState = ref.watch(userActivitiesProvider);
    final loadMoreFailed = useState(false);
    Future<void> loadMore() async {
      final loaded = await ref.read(userActivitiesProvider.notifier).loadMore();
      if (context.mounted) loadMoreFailed.value = !loaded;
    }

    Future<void> markAllRead() async {
      try {
        await markActivitiesRead(ref.read(growthRepositoryProvider));
        ref.read(userActivitiesProvider.notifier).markAllReadLocally();
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    final markAllReadAction = GestureDetector(
      onTap: guest ? null : markAllRead,
      child: Text(
        tr.markAllRead,
        style: context.typo.labelMedium.copyWith(color: AppColors.brandDeep),
      ),
    );

    return AppOfflineBannerWrapper(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: context.isMobile
              ? Dimens.of(context).paddingScreenHorizontal
              : Dimens.size.s0,
          titleTextStyle: context.typo.headlineSmall,
          automaticallyImplyLeading: false,
          title: context.isMobile
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Gap(Dimens.spacing.sp12),
                    Row(
                      children: [
                        const AppBackButton(),
                        Expanded(
                          child: Center(
                            child: Text(
                              tr.activityTitle,
                              style: context.typo.titleMedium,
                            ),
                          ),
                        ),
                        markAllReadAction,
                      ],
                    ),
                  ],
                )
              : Container(
                  width: double.infinity,
                  height: Dimens.size.s72,
                  padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                  alignment: .centerLeft,
                  decoration: BoxDecoration(
                    border: .all(color: context.color.outline),
                  ),
                  child: Row(
                    mainAxisAlignment: .spaceBetween,
                    children: [
                      Text(
                        context.isMobile
                            ? l10n.activityTimeline
                            : l10n.activity,
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          markAllReadAction,
                          Gap(Dimens.spacing.sp12),
                          UserProfilePill(
                            profile: user,
                            // onTap: () => ProfileRoute().go(context),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
          toolbarHeight: context.isMobile ? 68 : Dimens.size.s72,
        ),
        body: activitiesState.when(
          skipLoadingOnReload: true,
          data: (PaginatedList<Activity> activities) {
            if (activities.items.isEmpty) {
              return Column(
                children: [
                  const Spacer(flex: 221),
                  Padding(
                    padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                    child: AppEmptyState(
                      icon: Assets.icons.rewindTimeOff.svg(
                        width: Dimens.size.s80,
                        height: Dimens.size.s80,
                        colorFilter: ColorFilter.mode(
 AppColors.brandDeep,
                          BlendMode.srcIn,
                        ),
                      ),
                      title: l10n.noActivityYet,
                      subtitle: Padding(
                        padding: .symmetric(horizontal: Dimens.padding.p40),
                        child: Text(
                          l10n.whenYouCreateAgreementsOrSecurePaymentsYourActivityHistoryWillAppearHere,
                          textAlign: .center,
                          style: context.typo.bodySmall.copyWith(
                            color: context.color.grey800,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Spacer(flex: 279),
                ],
              );
            }

            final groupedActivities = _groupActivitiesByDate(activities.items);

            return NotificationListener<ScrollNotification>(
              onNotification: (ScrollNotification scrollInfo) {
                if (!loadMoreFailed.value &&
                    scrollInfo.metrics.pixels >=
                        scrollInfo.metrics.maxScrollExtent - 200) {
                  loadMore();
                }
                return false;
              },
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: Dimens.of(context).edgeInsetsScreenHorizontal
                        .copyWith(
                          top: Dimens.padding.p16,
                          bottom: Dimens.padding.p20,
                        ),
                    sliver: MultiSliver(
                      children: [
                        ..._buildGroupedSlivers(context, groupedActivities),

                        if (activitiesState.value?.hasNextPage == true)
                          SliverToBoxAdapter(
                            child: loadMoreFailed.value
                                ? Center(
                                    child: TextButton(
                                      onPressed: () {
                                        loadMoreFailed.value = false;
                                        loadMore();
                                      },
                                      child: Text(tr.activityLoadMoreFailed),
                                    ),
                                  )
                                : ActivityCardSkeletonList(itemCount: 2),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
          error: (error, stack) => error.toErrorState(
            ref,
            onRetry: () {
              if (ref.read(userProfileProvider).hasError) {
                ref.invalidate(userProfileProvider);
              } else {
                ref.invalidate(userActivitiesProvider);
              }
            },
          ),
          loading: () => Padding(
            padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
              top: Dimens.padding.p36,
            ),
            child: ActivityCardSkeletonList(),
          ),
        ),
      ),
    );
  }

  // --- HELPER METHODS ---

  /// Groups a flat list of activities into a Map where the Key is the
  /// date header (e.g., "Today", "Yesterday") and the Value is the list of activities.
  Map<String, List<Activity>> _groupActivitiesByDate(
    List<Activity> activities,
  ) {
    final Map<String, List<Activity>> grouped = {};

    for (final activity in activities) {
      final header = _getDateHeader(activity.createdAt);
      grouped.putIfAbsent(header, () => []).add(activity);
    }

    return grouped;
  }

  /// Determines the string to use for the section header
  String _getDateHeader(DateTime? date) {
    if (date == null) return tr.unknown;

    final now = DateTime.now();
    final todayMidnight = DateTime(now.year, now.month, now.day);
    final activityMidnight = DateTime(date.year, date.month, date.day);
    final daysDifference = todayMidnight.difference(activityMidnight).inDays;

    if (daysDifference == 0) return tr.today;
    if (daysDifference == 1) return tr.yesterday;
    if (now.year == date.year) {
      return DateFormat('MMM d').format(date); // e.g., "Oct 12"
    }
    return DateFormat('MMM d, yyyy').format(date); // e.g., "Oct 12, 2023"
  }

  /// Builds the UI elements (Headers and Lists) for the CustomScrollView
  List<Widget> _buildGroupedSlivers(
    BuildContext context,
    Map<String, List<Activity>> groupedActivities,
  ) {
    final List<Widget> slivers = [];

    for (final entry in groupedActivities.entries) {
      final groupName = entry.key;
      final groupItems = entry.value;

      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: slivers.isEmpty ? 0 : Dimens.padding.p16,
              bottom: Dimens.padding.p16,
            ),
            child: Text(
              groupName.toUpperCase(),
              style: context.typo.labelSmall.copyWith(
                color: context.color.grey500,
                letterSpacing: .8,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );

      slivers.add(
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            return Padding(
              padding: EdgeInsets.only(bottom: Dimens.padding.p20),
              child: ActivityCard(
                activity: groupItems[index],
                onTap: () => ActivityDetailRoute(
                  id: groupItems[index].id!,
                ).push(context),
              ),
            );
          }, childCount: groupItems.length),
        ),
      );
    }

    return slivers;
  }
}

/// A simple helper widget to combine multiple Slivers into a single Sliver context.
/// (If you are using the `sliver_tools` package, you can use their `MultiSliver`.
/// Otherwise, you can just return the raw list directly into the `slivers` array of CustomScrollView).
class MultiSliver extends StatelessWidget {
  final List<Widget> children;
  const MultiSliver({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return SliverMainAxisGroup(slivers: children);
  }
}
