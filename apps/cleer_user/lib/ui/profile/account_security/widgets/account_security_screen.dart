import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/auth/widgets/biometric_unlock_tile.dart';
import 'package:cleer/domain/providers/storage/file_url_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer/ui/core/extensions/string_extensions.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer_ui/widgets/images/app_image.dart';
import 'package:cleer_ui/widgets/images/blur_hash_widget.dart';
import 'package:cleer/ui/profile/account_security/view_model/account_security_view_model.dart';
import 'package:cleer_ui/widgets/menu_section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class AccountSecurityScreen extends HookConsumerWidget {
  const AccountSecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final userState = ref.watch(userProfileProvider);

    ref.watch(accountSecurityViewModelProvider);
    final viewModel = ref.read(accountSecurityViewModelProvider.notifier);

    final uploadProfilePictureCommand = viewModel.uploadProfilePicture;
    useEffect(() {
      // A failed photo upload says so; closing the picker without choosing is not an error.
      void listener() {
        final e = uploadProfilePictureCommand.errors.value?.error;
        if (e == null || e is CanceledStorageFailure) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(l10n.profilePhotoUploadFailed)));
      }

      uploadProfilePictureCommand.errors.addListener(listener);
      return () => uploadProfilePictureCommand.errors.removeListener(listener);
    }, [uploadProfilePictureCommand]);
    return AppOfflineBannerWrapper(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: Dimens.padding.p18,
          titleTextStyle: context.typo.headlineSmall,
          automaticallyImplyLeading: false,
          title: Column(
            crossAxisAlignment: .start,
            children: [
              Gap(Dimens.spacing.sp12),
              AppBackButton(),
              Gap(Dimens.spacing.sp24),
              Text(l10n.accountAndSecurity),
            ],
          ),
          toolbarHeight: 102,
        ),
        body: userState.when(
          skipLoadingOnReload: true,
          data: (User? user) {
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                    top: Dimens.padding.p4,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      Text(
                        l10n.manageYourPersonalDetailsAndLoginSecurity,
                        style: context.typo.bodyMedium.copyWith(
                          fontWeight: AppFontWeights.regular,
                          color: context.color.grey600,
                        ),
                      ),
                      Gap(Dimens.spacing.sp40),
                      ProfilePicture(),
                      Gap(Dimens.spacing.sp40),
                      const BiometricUnlockTile(),
                      Gap(Dimens.spacing.sp24),
                      MenuSectionHeader(title: l10n.personalInformation),
                      Row(
                        mainAxisAlignment: .spaceBetween,
                        children: [
                          Text(
                            l10n.firstName,
                            style: context.typo.bodyMedium.copyWith(
                              fontWeight: AppFontWeights.regular,
                              color: context.color.grey600,
                            ),
                          ),
                          Gap(Dimens.spacing.sp24),
                          Expanded(
                            child: Text(
                              user?.firstName ?? '',
                              style: context.typo.titleSmall.copyWith(
                                color: context.color.grey800,
                              ),
                              overflow: TextOverflow.ellipsis,
                              textAlign: .end,
                            ),
                          ),
                        ],
                      ),
                      Gap(Dimens.spacing.sp24),
                      Row(
                        mainAxisAlignment: .spaceBetween,
                        children: [
                          Text(
                            l10n.lastName,
                            style: context.typo.bodyMedium.copyWith(
                              fontWeight: AppFontWeights.regular,
                              color: context.color.grey600,
                            ),
                          ),
                          Gap(Dimens.spacing.sp24),
                          Expanded(
                            child: Text(
                              user?.lastName ?? '',
                              style: context.typo.titleSmall.copyWith(
                                color: context.color.grey800,
                              ),
                              overflow: TextOverflow.ellipsis,
                              textAlign: .end,
                            ),
                          ),
                        ],
                      ),
                      Gap(Dimens.spacing.sp40),
                      MenuSectionHeader(title: l10n.contactDetails),
                      Row(
                        mainAxisAlignment: .spaceBetween,
                        children: [
                          Text(
                            l10n.phoneNumber,
                            style: context.typo.bodyMedium.copyWith(
                              fontWeight: AppFontWeights.regular,
                              color: context.color.grey600,
                            ),
                          ),
                          Gap(Dimens.spacing.sp24),
                          Expanded(
                            child: Text(
                              user?.phoneNumber.maskPhoneNumber ?? '',
                              style: context.typo.titleSmall.copyWith(
                                color: context.color.grey800,
                              ),
                              overflow: TextOverflow.ellipsis,
                              textAlign: .end,
                            ),
                          ),
                        ],
                      ),
                      Gap(Dimens.spacing.sp24),
                      Row(
                        mainAxisAlignment: .spaceBetween,
                        children: [
                          Text(
                            l10n.emailAddress,
                            style: context.typo.bodyMedium.copyWith(
                              fontWeight: AppFontWeights.regular,
                              color: context.color.grey600,
                            ),
                          ),
                          Gap(Dimens.spacing.sp24),
                          Expanded(
                            child: GestureDetector(
                              onTap:
                                  (user?.email != null &&
                                      user?.isEmailVerified == true)
                                  ? null
                                  : () {
                                      if (user?.email == null) {
                                        AddEmailRoute().push(context);
                                      } else {
                                        VerifyEmailRoute().push(context);
                                      }
                                    },
                              child: Visibility(
                                visible: user?.email != null,
                                replacement: Row(
                                  mainAxisAlignment: .end,
                                  children: [
                                    Text(
                                      l10n.addEmail,
                                      style: context.typo.bodyLink.copyWith(
                                        color: AppColors.brandDeep,
                                        decorationColor: AppColors.brandDeep,
                                      ),
                                    ),
                                    Gap(Dimens.spacing.sp8),
                                    Material(
                                      color: context.color.error,
                                      borderRadius: .circular(
                                        Dimens.radius.r20,
                                      ),
                                      child: Padding(
                                        padding: .symmetric(
                                          horizontal: Dimens.padding.p6,
                                          vertical: Dimens.padding.p2,
                                        ),
                                        child: Text(
                                          l10n.notAdded,
                                          style: context.typo.bodySmall
                                              .copyWith(
                                                color: context.color.background,
                                                fontStyle: .italic,
                                              ),
                                        ),
                                      ),
                                    ),
                                    PhosphorIcon(
                                      PhosphorIconsRegular.caretRight,
                                      size: Dimens.size.s20,
                                      color: AppColors.brandDeep,
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        user?.email?.maskEmail ?? '',
                                        style: context.typo.titleSmall.copyWith(
                                          color: context.color.grey800,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: .end,
                                      ),
                                    ),
                                    if (user?.isEmailVerified != true) ...[
                                      Gap(Dimens.spacing.sp8),
                                      Material(
                                        color: context.color.warning,
                                        borderRadius: .circular(
                                          Dimens.radius.r20,
                                        ),
                                        child: Padding(
                                          padding: .symmetric(
                                            horizontal: Dimens.padding.p6,
                                            vertical: Dimens.padding.p2,
                                          ),
                                          child: Text(
                                            l10n.unverified,
                                            style: context.typo.bodySmall
                                                .copyWith(
                                                  color:
                                                      context.color.background,
                                                  fontStyle: .italic,
                                                ),
                                          ),
                                        ),
                                      ),
                                      PhosphorIcon(
                                        PhosphorIconsRegular.caretRight,
                                        size: Dimens.size.s20,
                                        color: AppColors.brandDeep,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Gap(Dimens.spacing.sp40),
                      Container(
                        padding: .all(Dimens.padding.p8),
                        decoration: BoxDecoration(
                          color: context.color.grayComponent,
                          borderRadius: .circular(Dimens.radius.r8),
                        ),
                        child: Row(
                          children: [
                            PhosphorIcon(
                              PhosphorIconsRegular.info,
                              color: context.color.grey800,
                            ),
                            Gap(Dimens.spacing.sp12),
                            Expanded(
                              child: Text(
                                l10n.contactSupportToEditYourDetails,
                                style: context.typo.bodyMedium.copyWith(
                                  color: context.color.grey800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Gap(Dimens.spacing.sp40),
                      MenuSectionHeader(title: l10n.passwordAndSecurity),
                      _SecurityRow(
                        key: const Key('security-devices'),
                        icon: PhosphorIconsDuotone.deviceMobile,
                        title: l10n.signedInDevices,
                        subtitle: l10n.secDevicesSub,
                        onTap: () => const SignedInDevicesRoute().push(context),
                      ),
                      // Once the email is confirmed there is nothing left to add or verify.
                      if (!(user?.email != null && user?.isEmailVerified == true))
                        _SecurityRow(
                          key: const Key('security-email'),
                          icon: PhosphorIconsDuotone.envelopeSimple,
                          title: l10n.secAddOrVerifyEmail,
                          subtitle: l10n.secEmailSub,
                          onTap: () => user?.email == null ? AddEmailRoute().push(context) : VerifyEmailRoute().push(context),
                        ),
                      _SecurityRow(
                        key: const Key('security-phone'),
                        icon: PhosphorIconsDuotone.phone,
                        title: l10n.secChangePhone,
                        subtitle: l10n.secChangePhoneSub,
                        onTap: () => const ChangePhoneRoute().push(context),
                      ),
                      _SecurityRow(
                        key: const Key('security-password'),
                        icon: PhosphorIconsDuotone.password,
                        title: l10n.changePasswordLabel,
                        onTap: () => ChangePasswordRoute().push(context),
                      ),
                      _SecurityRow(
                        key: const Key('security-shared-phone'),
                        icon: PhosphorIconsDuotone.usersThree,
                        title: l10n.secSharingThisPhone,
                        subtitle: l10n.secSharingSub,
                        onTap: () => const SharedPhoneRoute().push(context),
                      ),
                      Gap(Dimens.spacing.sp20),
                    ]),
                  ),
                ),
              ],
            );
          },
          error: (Object error, StackTrace stackTrace) => error.toErrorState(
            ref,
            onRetry: () {
              ref.invalidate(userProfileProvider);
            },
          ),
          loading: () => Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        ),
      ),
    );
  }
}

class ProfilePicture extends ConsumerWidget {
  const ProfilePicture({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    // Use watch for the command so the UI rebuilds when isRunning changes
    final uploadCommand = ref
        .watch(accountSecurityViewModelProvider.notifier)
        .uploadProfilePicture;
    final user = ref.watch(userProfileProvider).value;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () => uploadCommand.runAsync(),
          child: Container(
            width: Dimens.radius.r80, // radius * 2
            height: Dimens.radius.r80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.color.grayComponent,
            ),
            child: ClipOval(
              child: ValueListenableBuilder<bool>(
                valueListenable: uploadCommand.isRunning,
                builder: (context, isUploading, _) {
                  // 1. Show Progress Loader if uploading
                  if (isUploading) {
                    return Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.brandDeep,
                      ),
                    );
                  }

                  // 2. No User/Picture? Show Placeholder
                  if (user?.profilePicture == null) {
                    return Center(
                      child: PhosphorIcon(
                        PhosphorIconsRegular.user,
                        size: Dimens.size.s32,
                        color: context.color.grey400,
                      ),
                    );
                  }

                  // 3. Show the Image with Cache Busting
                  final profileUrlAsync = ref.watch(
                    fileUrlProvider(user!.profilePicture!.key),
                  );

                  return profileUrlAsync.when(
                    data: (url) => AppImage(
                      imageUrl: url,
                      blurHash: user.profilePicture!.blurHash ?? '',
                      fit: BoxFit.cover,
                    ),
                    loading: () => BlurHashWidget(
                      hash: user.profilePicture!.blurHash ?? '',
                    ),
                    error: (_, _) => Center(
                      child: PhosphorIcon(PhosphorIconsRegular.imageBroken),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        Gap(Dimens.spacing.sp8),
        Text(
          l10n.tapToChangeImage,
          style: context.typo.bodySmall.copyWith(color: context.color.grey600),
        ),
      ],
    );
  }
}

/// One line under Password & Security: what it opens, with a line of explanation where it helps.
class _SecurityRow extends StatelessWidget {
  const _SecurityRow({super.key, required this.icon, required this.title, this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(Dimens.radius.r4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                PhosphorIcon(icon, color: AppColors.brandDeep),
                Gap(Dimens.spacing.sp12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(title, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
                      if (subtitle != null)
                        Text(subtitle!, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                    ],
                  ),
                ),
                Gap(Dimens.spacing.sp8),
                PhosphorIcon(PhosphorIconsRegular.caretRight, size: Dimens.size.s20, color: AppColors.brandDeep),
              ],
            ),
          ),
        ),
      );
}
