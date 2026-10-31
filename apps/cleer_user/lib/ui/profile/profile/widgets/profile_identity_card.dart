import 'dart:math' as math;

import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Profile hero: avatar with verified tick, name, phone, member-since,
/// trust ring (tap → TrustScoreExplainerSheet) and verification badges.
class ProfileIdentityCard extends StatelessWidget {
  const ProfileIdentityCard({
    super.key,
    required this.initials,
    required this.name,
    required this.phone,
    required this.memberSince,
    required this.trustScore,
    required this.isEmailVerified,
    required this.hasPayoutBank,
    this.onTrustTap,
    this.onVerifyEmail,
  });

  final String initials;
  final String name;
  final String phone;
  final String memberSince;
  final int? trustScore; // null = new account
  final bool isEmailVerified;
  final bool hasPayoutBank;
  final VoidCallback? onTrustTap;
  final VoidCallback? onVerifyEmail;

  @override
  Widget build(BuildContext context) {
    final ok = (String l) => _Badge(icon: PhosphorIcons.checkCircle(PhosphorIconsStyle.fill), label: l, positive: true);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(20)),
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            CircleAvatar(
              radius: 34,
              backgroundColor: context.color.primaryBlueLight,
              child: Text(initials, style: context.typo.headlineSmall.copyWith(color: context.color.secondary)),
            ),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: context.color.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: context.color.secondary, width: 3),
                ),
                child: PhosphorIcon(PhosphorIcons.check(PhosphorIconsStyle.bold), size: 12, color: context.color.secondary),
              ),
            ),
          ]),
          const Gap(16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: context.typo.titleLarge.copyWith(color: context.color.background)),
              const Gap(3),
              Text(phone, style: context.typo.bodySmall.copyWith(color: context.color.blue300)),
              Text(memberSince, style: context.typo.bodySmall.copyWith(color: context.color.blue400)),
            ]),
          ),
          GestureDetector(onTap: onTrustTap, child: _TrustRing(score: trustScore)),
        ]),
        const Gap(16),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ok('Phone verified'),
          isEmailVerified
              ? ok('Email verified')
              : GestureDetector(
                  onTap: onVerifyEmail,
                  child: _Badge(icon: PhosphorIcons.warningCircle(PhosphorIconsStyle.bold), label: 'Email not verified', positive: false),
                ),
          _Badge(icon: PhosphorIcons.bank(PhosphorIconsStyle.fill), label: hasPayoutBank ? 'Bank linked' : 'No payout bank', positive: null),
        ]),
      ]),
    );
  }
}

class _TrustRing extends StatelessWidget {
  const _TrustRing({required this.score});
  final int? score;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 68,
        child: CustomPaint(
          painter: _RingPainter(value: (score ?? 8) / 100, color: context.color.primary),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(score?.toString() ?? 'New', style: context.typo.titleMedium.copyWith(color: context.color.background)),
              Text('TRUST', style: context.typo.bodySmall.copyWith(color: context.color.green400, fontSize: 9, letterSpacing: .5)),
            ]),
          ),
        ),
      );
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(3, 3, size.width - 6, size.height - 6);
    final base = Paint()..color = Colors.white.withValues(alpha: .12)..style = PaintingStyle.stroke..strokeWidth = 6;
    final fg = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 6..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, 2 * math.pi, false, base);
    canvas.drawArc(r, -math.pi / 2, 2 * math.pi * value.clamp(0, 1), false, fg);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value;
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label, required this.positive});
  final PhosphorIconData icon;
  final String label;
  final bool? positive;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (positive) {
      true => (context.color.primary.withValues(alpha: .12), context.color.green400),
      false => (context.color.warningLight.withValues(alpha: .12), context.color.warningLight),
      null => (Colors.white.withValues(alpha: .08), context.color.blue200),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20), border: Border.all(color: fg.withValues(alpha: .3))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        PhosphorIcon(icon, size: 13, color: fg),
        const Gap(5),
        Text(label, style: context.typo.bodySmall.copyWith(color: fg)),
      ]),
    );
  }
}
