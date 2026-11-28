import 'package:flutter/services.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/add_bank_account_trigger.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/milestone/milestone_preview.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/decline_agreement_bottom_sheet.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/link_locked_view.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/form_error.dart';
import 'package:cleer_ui/widgets/status_circle_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class AgreementDetailsStep extends HookConsumerWidget {
  const AgreementDetailsStep({super.key, required this.shortCode, this.action});

  final String shortCode;
  final String? action;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final User? user = ref.watch(userProfileProvider).value;
    final state = ref.watch(acceptAgreementViewModelProvider((shortCode)));
    final viewModel = ref.read(
      acceptAgreementViewModelProvider(shortCode).notifier,
    );
    final AgreementPreview? previewAgreement = state.value?.agreementPreview;

    final pendingPayout =
        previewAgreement?.recipientAccountNumber == kPendingPayout ||
        (previewAgreement?.initiatorRole == InitiatorRole.sender &&
            previewAgreement?.status == AgreementStatus.awaitingRecipient);
    final chosenPayout = useState<PayoutDestination?>(null);
    final errorType = viewModel.getEligibilityError(user, previewAgreement);
    final bool isEligible = errorType == null;

    String? getErrorMessage() {
      switch (errorType) {
        case EligibilityErrorType.cannotAcceptOwn:
          return l10n.youCannotActionAnAgreementYouCreated(
            action ?? l10n.accept.toLowerCase(),
          );
        case EligibilityErrorType.notTheRecipient:
          return l10n.youAreNotTheRecipientOfThisAgreement;
        case EligibilityErrorType.nameMismatch:
          return l10n
              .youCanOnlyActionAgreementsWhereTheRecipientBankAccountIsInYourName(
                action ?? l10n.accept.toLowerCase(),
              );
        case EligibilityErrorType.doesNotBelongToYou:
          return l10n.thisAgreementDoesNotBelongToYou;
        case null:
          return null;
      }
    }

    final eligibilityError = getErrorMessage();

    void handleGuestRouting(String actionIntent) {
      LoginRoute(redirectTo: '/a/$shortCode?action=$actionIntent').go(context);
    }

    void handleAccept() async {
      // v5 — account limit check before joining (join-agreement enforces it too).
      if (previewAgreement != null &&
          !await ensureWithinLimit(context, ref, previewAgreement.amount))
        return;
      if (previewAgreement?.initiatorRole == InitiatorRole.sender) {
        await viewModel.acceptAgreementAsRecipient(payout: chosenPayout.value);
      } else if (previewAgreement?.initiatorRole == InitiatorRole.recipient) {
        await viewModel.acceptAgreementAsSender();
      }
    }

    final isAutoProcessing = useState(action != null);

    Future<void> handleDecline() async {
      if (previewAgreement?.initiatorRole == InitiatorRole.sender &&
          previewAgreement?.status == AgreementStatus.awaitingRecipient) {
        HomeRoute().go(context);
        return;
      }
      bool? isDeclining = await DeclineAgreementBottomSheet.show(
        context,
        onConfirm: () async {
          context.pop(true);
          await viewModel.declineAgreement();
        },
      );
      isAutoProcessing.value = isDeclining ?? false;
    }

    final hasAutoTriggered = useRef(false);
    useEffect(() {
      if (user != null &&
          action != null &&
          !hasAutoTriggered.value &&
          previewAgreement != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (isEligible) {
            hasAutoTriggered.value = true;
            if (action == 'accept' && pendingPayout) {
              isAutoProcessing.value =
                  false; // They still have to choose a payout bank.
            } else if (action == 'accept') {
              handleAccept();
            } else if (action == 'decline') {
              handleDecline();
            }
          } else {
            hasAutoTriggered.value = true;
            isAutoProcessing.value = false;
          }
        });
      }
      return null;
    }, [user, action, previewAgreement, isEligible]);

    void onPrimaryButtonPressed() {
      if (user == null) {
        handleGuestRouting('accept');
        return;
      }

      if (isEligible) {
        handleAccept();
      }
    }

    return PopScope(
      child: Builder(
        builder: (context) {
          if (state.hasError &&
              state.error is UnknownDataFailure &&
              (state.error as UnknownDataFailure).code == 'BackendException') {
            String? errorMessage = state.error == null
                ? null
                : failureText(state.error!);
            return Padding(
              padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                bottom: MediaQuery.of(context).padding.bottom,
              ),
              child: Column(
                children: [
                  const Spacer(flex: 196),
                  StatusCircleIcon(type: .error),
                  Gap(Dimens.spacing.sp24),
                  Text(
                    errorMessage ?? l10n.unknownExceptionMessage,
                    style: context.typo.headlineSmall,
                    textAlign: .center,
                  ),
                  const Spacer(flex: 328),
                  OutlinedButton(
                    onPressed: () => HomeRoute().go(context),
                    child: Text(l10n.goToDashboard),
                  ),
                  Gap(Dimens.spacing.sp20),
                ],
              ),
            );
          }
          if (previewAgreement == null || isAutoProcessing.value) {
            return Center(child: CircularProgressIndicator());
          }

          return ColoredBox(
            color: const Color(0xFFF6F7F9),
            child: CustomScrollView(
            slivers: [
              const _Header(),
              SliverPadding(
                padding: Dimens.mobile.edgeInsetsScreenHorizontal,
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    const Gap(18),
                    FormError(
                      hasError: !isEligible && user != null,
                      errorMessage: eligibilityError,
                    ),
                    if (previewAgreement.disbursementType == .milestones &&
                        previewAgreement.milestones != null)
                      _MilestoneBreakdown(
                        milestones: List.from(previewAgreement.milestones!)
                          ..sort((a, b) => a.order.compareTo(b.order)),
                      ),
                    // Signed out on a number-locked link: the server sends no details.
                    if (previewAgreement.amount == 0) ...[
                      _LockedPreview(preview: previewAgreement, onLogIn: () => handleGuestRouting('accept'), shortCode: shortCode),
                    ] else ...[
                      if (previewAgreement.isInvitee && previewAgreement.lockedToMasked != null) ...[
                        const _VerifiedBanner(),
                        const Gap(16),
                      ],
                      _FullCard(preview: previewAgreement, pendingPayout: pendingPayout),
                    ],
                    // Only the person who can accept chooses a bank: never the creator.
                    if (pendingPayout && user != null && isEligible)
                      _PayoutChooser(selected: chosenPayout),
                  ]),
                ),
              ),
              if (previewAgreement.amount != 0 || previewAgreement.lockedToMasked == null)
              _ActionFooter(
                shortCode: shortCode,
                user: user,
                previewAgreement: previewAgreement,
                isEligible:
                    isEligible &&
                    (!pendingPayout ||
                        user == null ||
                        chosenPayout.value != null),
                onPrimaryButtonPressed: onPrimaryButtonPressed,
                handleDecline: handleDecline,
                handleGuestRouting: handleGuestRouting,
              ),
            ],
          ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) => const PinnedHeaderSliver(child: LinkHeaderBar());
}

const _ink = Color(0xFF1C211C);

/// What a signed-out visitor sees on a number-locked link: who sent it, a price band, and the number it is
/// locked to. "Send me the code" texts that number and swaps this for the code entry.
class _LockedPreview extends HookConsumerWidget {
  const _LockedPreview({required this.preview, required this.onLogIn, required this.shortCode});
  final AgreementPreview preview;
  final VoidCallback onLogIn;
  final String shortCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sentTo = useState<String?>(null);
    final busy = useState(false);
    final code = useTextEditingController();
    useListenable(code);
    final vm = ref.read(acceptAgreementViewModelProvider(shortCode).notifier);
    void say(Object e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    Future<void> send() async {
      if (busy.value) return;
      busy.value = true;
      try {
        sentTo.value = await vm.sendUnlockCode();
      } catch (e) {
        if (context.mounted) say(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> verify() async {
      if (busy.value || code.text.length != 6) return;
      busy.value = true;
      try {
        await vm.unlockWithCode(code.text);
      } catch (e) {
        if (context.mounted) say(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    if (sentTo.value != null) {
      final ready = code.text.length == 6 && !busy.value;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Enter the 6-digit code', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3, color: _ink)),
        const Gap(6),
        Text('Sent to ${sentTo.value!.isEmpty ? (preview.lockedToMasked ?? 'your number') : sentTo.value}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.3, color: Color(0xFF575C57))),
        const Gap(16),
        SizedBox(
          height: 58,
          child: TextField(
            controller: code,
            autofocus: true,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            autofillHints: const [AutofillHints.oneTimeCode],
            onSubmitted: (_) => verify(),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: 6.6, color: _ink),
            decoration: InputDecoration(
              hintText: '••••••',
              hintStyle: const TextStyle(fontSize: 22, letterSpacing: 6.6, color: Color(0xFF9B9E9B)),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF8799BB), width: 2)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF8799BB), width: 2)),
            ),
          ),
        ),
        const Gap(16),
        _BigButton(
          label: 'Verify & view agreement',
          bg: ready ? const Color(0xFF60E491) : const Color(0xFFCCCDCC),
          fg: ready ? const Color(0xFF04190C) : const Color(0xFF6D716D),
          onTap: ready ? verify : null,
        ),
        const Gap(16),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _TextLink(label: tr.linkCodeResend, onTap: send),
          const Text('  ·  ', style: TextStyle(fontSize: 13, color: Color(0xFF9B9E9B))),
          _TextLink(label: 'Back to preview', onTap: () => sentTo.value = null),
        ]),
      ]);
    }

    final name = preview.initiator?.fullName.trim() ?? '';
    final record = [
      if (preview.initiatorTrust != null) tr.trust('${preview.initiatorTrust}'),
      if (preview.initiatorCompleted != null) tr.badgeCompleted(preview.initiatorCompleted!),
    ].join(' · ');
    final locked = preview.lockedToMasked != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFFE6E8EB))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: Color(0xFFC0DFFF), shape: BoxShape.circle),
              child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1, color: Color(0xFF030551))),
            ),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(name.isEmpty ? tr.linkOnCleer : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.3, color: _ink))),
                  const Gap(6),
                  const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 16, color: Color(0xFF3B935C)),
                ]),
                if (record.isNotEmpty) ...[
                  const Gap(2),
                  Text(record, style: const TextStyle(fontWeight: FontWeight.w400, fontSize: 12, height: 1.3, color: Color(0xFF6D716D))),
                ],
              ]),
            ),
          ]),
          if (preview.amountRange != null) ...[
            const Gap(12),
            Text.rich(TextSpan(style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w400, height: 1.45, color: _ink), children: [
              TextSpan(text: tr.linkSentYouA),
              TextSpan(text: preview.category.label.toLowerCase(), style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: tr.linkAgreementForAbout),
              TextSpan(text: preview.amountRange!, style: const TextStyle(fontWeight: FontWeight.w700)),
              const TextSpan(text: '.'),
            ])),
          ],
          const Gap(12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFFF6F7F9), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsFill.eyeSlash, size: 16, color: Color(0xFF6A82A9)),
              const Gap(8),
              Expanded(child: Text(tr.linkDetailsHidden, style: const TextStyle(fontWeight: FontWeight.w400, fontSize: 12, height: 1.3, color: Color(0xFF575C57)))),
            ]),
          ),
        ]),
      ),
      const Gap(16),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: const Color(0xFF030551), borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const PhosphorIcon(PhosphorIconsFill.lockKey, size: 13, color: Color(0xFF60E491)),
            const Gap(6),
            Text(tr.linkLockedTo, style: const TextStyle(fontWeight: FontWeight.w400, fontSize: 13, height: 1.3, color: Color(0xFFA3B1CC))),
          ]),
          if (locked) ...[
            const Gap(12),
            Text(preview.lockedToMasked!, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFFFAFAFA))),
          ],
          const Gap(12),
          Text(
              locked
                  ? 'We’ll text a code to this number. If it isn’t yours, you can’t open this agreement.'
                  : tr.logInWithTheInvitedNumber,
              style: const TextStyle(fontWeight: FontWeight.w400, fontSize: 12, height: 1.3, color: Color(0xFFC2CBDE))),
          const Gap(12),
          _BigButton(
            label: locked ? (busy.value ? 'Sending…' : 'Send me the code') : tr.linkContinueWithNumber,
            height: 48,
            radius: 12,
            fontSize: 15,
            bg: const Color(0xFF60E491),
            fg: const Color(0xFF04190C),
            onTap: locked ? send : onLogIn,
          ),
        ]),
      ),
      if (locked) ...[
        const Gap(16),
        Center(child: _TextLink(label: 'Log in with this number instead', color: const Color(0xFF6D716D), onTap: onLogIn)),
      ],
    ]);
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.label, required this.bg, required this.fg, this.onTap, this.height = 52, this.radius = 14, this.fontSize = 16});
  final String label;
  final Color bg, fg;
  final VoidCallback? onTap;
  final double height, radius, fontSize;

  @override
  Widget build(BuildContext context) => Material(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: height,
            child: Center(child: Text(label, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, height: 1.3, color: fg))),
          ),
        ),
      );
}

class _TextLink extends StatelessWidget {
  const _TextLink({required this.label, this.onTap, this.color = const Color(0xFF365287), this.fontSize = 13});
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, height: 1.3, color: color)),
        ),
      );
}

class _VerifiedBanner extends StatelessWidget {
  const _VerifiedBanner();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: const Color(0xFFEEFDF3), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFBFF5D3))),
        child: Row(children: [
          const PhosphorIcon(PhosphorIconsFill.checkCircle, size: 20, color: Color(0xFF3B935C)),
          const Gap(10),
          Expanded(child: Text(tr.linkNumberVerified, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, height: 1.3, color: Color(0xFF205634)))),
        ]),
      );
}

/// The agreement once the viewer is allowed to see it: who, how much, what for, and the three facts that matter.
class _FullCard extends StatelessWidget {
  const _FullCard({required this.preview, required this.pendingPayout});
  final AgreementPreview preview;
  final bool pendingPayout;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    final name = p.initiator?.fullName.trim() ?? '';
    final paysMe = p.initiatorRole == InitiatorRole.sender;
    final who = name.isEmpty ? 'Someone on Cleer' : name;
    final rows = <(String, String)>[
      if (p.disbursementType == DisbursementType.oneTime && p.expectedReleaseDate != null)
        ('Delivery by', DateFormat('EEE, d MMM yyyy').format(p.expectedReleaseDate!)),
      (
        'Funds',
        p.fundsSecured
            ? 'Already secured in escrow ✓'
            : paysMe
                ? 'Secured in escrow before you deliver'
                : 'Held in escrow until you confirm',
      ),
      (
        'Paid out to',
        pendingPayout || p.recipientBankName == null
            ? (paysMe ? 'Your payout bank on release' : 'The seller on release')
            : '${p.recipientBankName} · ${p.recipientAccountName ?? ''}',
      ),
      ('Category', p.category.label),
    ];
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFFE6E8EB))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(paysMe ? '$who is paying you' : '$who is asking you to pay',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, height: 1.3, color: Color(0xFF6D716D))),
            const Gap(4),
            Text('₦${NumberFormat('#,###.##').format(p.amount)}',
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600, height: 1.3, letterSpacing: -.6, color: Color(0xFF030551))),
            if (p.description.trim().isNotEmpty) ...[
              const Gap(4),
              Text(p.description, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.3, color: _ink)),
            ],
          ]),
        ),
        for (final (k, v) in rows)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF0F1F3)))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, height: 1.3, color: Color(0xFF6D716D))),
              const Gap(16),
              Expanded(
                child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: _ink)),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _MilestoneBreakdown extends HookWidget {
  final List<MilestonePreview> milestones;
  const _MilestoneBreakdown({required this.milestones});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isExpanded = useState(true);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(
          l10n.paymentWillBeReleasedInMilestones,
          style: context.typo.bodyMedium.copyWith(
            fontWeight: AppFontWeights.regular,
            color: context.color.grey600,
          ),
        ),
        Gap(Dimens.spacing.sp4),
        Container(
          margin: .only(bottom: Dimens.padding.p40),
          color: context.color.transparent,
          child: ExpansionTile(
            initiallyExpanded: true,
            onExpansionChanged: (value) => isExpanded.value = value,
            trailing: PhosphorIcon(
              isExpanded.value
                  ? PhosphorIconsRegular.caretUp
                  : PhosphorIconsRegular.caretDown,
              size: Dimens.size.s16,
              color: context.color.blue700,
            ),
            tilePadding: .zero,
            minTileHeight: 0,
            visualDensity: .comfortable,
            childrenPadding: .zero,
            collapsedShape: Border(
              bottom: BorderSide(color: context.color.outline),
            ),
            shape: Border(),
            title: Text(
              l10n.milestoneBreakdown,
              style: context.typo.labelSmall.copyWith(
                color: context.color.grey600,
              ),
            ),
            children: List.generate(milestones.length, (int index) {
              final milestone = milestones[index];

              return Container(
                decoration: BoxDecoration(
                  border: Border(
                    top: index == 0
                        ? BorderSide(
                            color: context.color.black.withValues(alpha: .10),
                          )
                        : .none,
                  ),
                ),
                padding: .only(top: Dimens.padding.p12),
                child: Row(
                  children: [
                    Container(
                      width: Dimens.size.s16,
                      height: Dimens.size.s16,
                      decoration: BoxDecoration(
                        shape: .circle,
                        color: context.color.transparent,
                        border: .all(color: context.color.outline),
                      ),
                    ),
                    Gap(Dimens.spacing.sp8),
                    Expanded(
                      child: Column(
                        mainAxisSize: .min,
                        crossAxisAlignment: .start,
                        children: [
                          Row(
                            mainAxisAlignment: .spaceBetween,
                            children: [
                              Text(
                                l10n.milestoneCount(index + 1),
                                style: context.typo.bodyMedium.copyWith(
                                  fontWeight: AppFontWeights.regular,
                                  color: context.color.grey600,
                                ),
                              ),
                              Gap(Dimens.spacing.sp24),
                              Text(
                                DateFormat(
                                  'dd/MM/yyyy',
                                ).format(milestone.expectedReleaseDate),
                                style: context.typo.bodySmall.copyWith(
                                  color: context.color.grey600,
                                ),
                              ),
                            ],
                          ),
                          Gap(Dimens.spacing.sp2),
                          Row(
                            mainAxisAlignment: .spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  milestone.name,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                  ),
                                  overflow: .ellipsis,
                                ),
                              ),
                              Gap(Dimens.spacing.sp24),
                              Text(
                                "${l10n.nairaSign}${NumberFormat('#,###.##').format(milestone.amount)}",
                                style: context.typo.labelMedium,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _ActionFooter extends StatelessWidget {
  const _ActionFooter({
    required this.shortCode,
    required this.user,
    required this.previewAgreement,
    required this.isEligible,
    required this.onPrimaryButtonPressed,
    required this.handleDecline,
    required this.handleGuestRouting,
  });

  final String shortCode;
  final User? user;
  final AgreementPreview previewAgreement;
  final bool isEligible;
  final VoidCallback onPrimaryButtonPressed;
  final VoidCallback handleDecline;
  final Function(String actionIntent) handleGuestRouting;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final label = user == null && previewAgreement.amount == 0
        ? tr.linkLogInToView
        : previewAgreement.initiatorRole == InitiatorRole.sender
            ? 'Accept agreement'
            : l10n.continueToPayment;
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 28 + MediaQuery.of(context).padding.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _BigButton(
            label: label,
            bg: isEligible ? const Color(0xFF60E491) : const Color(0xFFCCCDCC),
            fg: isEligible ? const Color(0xFF04190C) : const Color(0xFF6D716D),
            onTap: isEligible ? onPrimaryButtonPressed : null,
          ),
          const Gap(16),
          Center(
            child: _TextLink(
              label: 'Decline',
              fontSize: 14,
              color: isEligible ? const Color(0xFF9F1B1D) : const Color(0xFF9B9E9B),
              onTap: isEligible ? () => user == null ? handleGuestRouting('decline') : handleDecline() : null,
            ),
          ),
        ]),
      ),
    );
  }
}

class _PayoutChooser extends ConsumerWidget {
  const _PayoutChooser({required this.selected});
  final ValueNotifier<PayoutDestination?> selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banks =
        ref.watch(userPayoutDestinationsProvider).value ??
        const <PayoutDestination>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Gap(Dimens.spacing.sp20),
        Text(tr.chooseYourPayoutBank, style: context.typo.titleSmall),
        Gap(Dimens.spacing.sp4),
        Text(
          tr.mustBeInYourName,
          style: context.typo.bodySmall.copyWith(color: context.color.grey600),
        ),
        Gap(Dimens.spacing.sp12),
        for (final b in banks)
          InkWell(
            onTap: () => selected.value = b,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.color.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color:
                      selected.value?.accountNumber == b.accountNumber &&
                          selected.value?.bankCode == b.bankCode
                      ? context.color.secondary
                      : context.color.outline,
                  width: 2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${b.bankName} ••••${b.accountNumber.substring(b.accountNumber.length - 4)}',
                    style: context.typo.titleSmall,
                  ),
                  Text(
                    b.accountName,
                    style: context.typo.bodySmall.copyWith(
                      color: context.color.grey600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        AddBankAccountTrigger.card(
          onResult: (b) {
            selected.value = b;
            ref.invalidate(userPayoutDestinationsProvider);
          },
        ),
      ],
    );
  }
}
