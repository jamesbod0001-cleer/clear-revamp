import 'dart:math' as math;

import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum VoiceOrbMode { idle, listening, thinking, speaking }

/// The listening picture: rings that swell with the speaker's voice, a slow sweep while the words are worked out,
/// and a gentle pulse while a reply is spoken. Stays still when the device asks for reduced motion.
class VoiceOrb extends StatefulWidget {
  const VoiceOrb({super.key, required this.mode, required this.level, this.size = 96, this.onTap, this.semanticLabel});
  final VoiceOrbMode mode;

  /// How loud the speaker is, 0 to 1.
  final ValueListenable<double> level;
  final double size;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _VoiceOrbState extends State<VoiceOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(VoiceOrb old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final move = !_still && widget.mode != VoiceOrbMode.idle;
    if (move && !_spin.isAnimating) _spin.repeat();
    if (!move && _spin.isAnimating) _spin.stop();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outer = widget.size * 2;
    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      child: GestureDetector(
        key: const ValueKey('voice-orb'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: SizedBox(
          width: outer,
          height: outer,
          child: AnimatedBuilder(
            animation: Listenable.merge([_spin, widget.level]),
            builder: (context, child) => CustomPaint(
              painter: _OrbPainter(mode: widget.mode, level: _still ? 0 : widget.level.value, turn: _still ? 0 : _spin.value, core: widget.size),
              child: child,
            ),
            child: Center(
              child: PhosphorIcon(
                widget.mode == VoiceOrbMode.speaking ? PhosphorIconsFill.speakerHigh : PhosphorIconsFill.microphone,
                size: widget.size * .36,
                color: AppColors.secondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({required this.mode, required this.level, required this.turn, required this.core});
  final VoiceOrbMode mode;
  final double level, turn, core;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = core / 2;
    final wave = math.sin(turn * 2 * math.pi);
    // How far the rings reach beyond the centre: the voice while listening, a slow breath otherwise.
    final reach = switch (mode) {
      VoiceOrbMode.listening => .12 + level * .88,
      VoiceOrbMode.speaking => .35 + wave * .15,
      VoiceOrbMode.thinking => .25,
      VoiceOrbMode.idle => .2,
    };
    final room = size.width / 2 - r;
    canvas.drawCircle(c, r + room * reach, Paint()..color = AppColors.primary.withValues(alpha: .16));
    canvas.drawCircle(c, r + room * reach * .55, Paint()..color = AppColors.primary.withValues(alpha: .30));
    canvas.drawCircle(c, r, Paint()..color = AppColors.primary);
    if (mode == VoiceOrbMode.thinking) {
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = AppColors.brandDeep;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r + 8), turn * 2 * math.pi, math.pi * .7, false, arc);
    }
  }

  @override
  bool shouldRepaint(_OrbPainter old) => old.mode != mode || old.level != level || old.turn != turn;
}
