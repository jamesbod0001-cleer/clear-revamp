import 'dart:async';

import 'package:camera/camera.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'prepare_selfie.dart';
import 'selfie_frame.dart' if (dart.library.js_interop) 'selfie_frame_web.dart';
import 'selfie_quality.dart';

export 'prepare_selfie.dart' show prepareSelfie;
export 'selfie_quality.dart';

/// The words for a photo the quality check refused: what to change before the next one.
String selfieIssueText(SelfieIssue issue) => switch (issue) {
  SelfieIssue.tooSmall => tr.selfieIssueTooSmall,
  SelfieIssue.tooDark => tr.selfieIssueTooDark,
  SelfieIssue.tooBright => tr.selfieIssueTooBright,
  SelfieIssue.backlit => tr.selfieIssueBacklit,
  SelfieIssue.blurry => tr.selfieIssueBlurry,
};

/// Runs the quality check off the main thread on phones (on the web it runs in place).
Future<SelfieIssue?> checkSelfie(Uint8List jpeg) => compute(selfieQualityIssue, jpeg);

/// Size of the oval, as in the prototype's selfie step.
const selfieOvalSize = Size(220, 260);

/// The front camera inside the oval, with a hint under it and a button to take the photo. On phones the hint
/// follows the light in the frame as it changes. Gives back the photo, prepared for upload, through [onCaptured];
/// [onUnavailable] when there is no camera or no permission, so the caller can fall back to the phone's own camera.
class SelfieCamera extends StatefulWidget {
  const SelfieCamera({
    super.key,
    required this.onCaptured,
    required this.onUnavailable,
    this.message,
    this.checking = false,
  });
  final Future<void> Function(Uint8List jpeg) onCaptured;
  final VoidCallback onUnavailable;

  /// Advice from the last photo the quality check refused, shown until the next one.
  final String? message;

  /// The caller is checking the last photo.
  final bool checking;

  @override
  State<SelfieCamera> createState() => _SelfieCameraState();
}

enum _Light { unknown, ok, dark, bright }

class _SelfieCameraState extends State<SelfieCamera> with WidgetsBindingObserver {
  CameraController? _controller;
  bool _taking = false;
  bool _gone = false;
  _Light _light = _Light.unknown;
  int _frames = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  Future<void> _open() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return _unavailable();
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        front,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: kIsWeb ? null : ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      if (!mounted || _gone) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      await _watchLight();
    } catch (e) {
      debugPrint('Selfie camera could not open: $e');
      _unavailable();
    }
  }

  void _unavailable() {
    if (!mounted || _gone) return;
    _gone = true;
    widget.onUnavailable();
  }

  /// Phones only: a look at every tenth frame's brightness, for the live "too dark" / "too bright" hint.
  Future<void> _watchLight() async {
    final c = _controller;
    if (kIsWeb || c == null || !c.value.isInitialized || c.value.isStreamingImages) return;
    try {
      await c.startImageStream((frame) {
        if (++_frames % 10 != 0 || frame.planes.isEmpty) return;
        final y = frame.planes.first;
        final level = frameBrightness(y.bytes, frame.width, frame.height, y.bytesPerRow);
        final light = level < darkBelow
            ? _Light.dark
            : level > brightAbove
            ? _Light.bright
            : _Light.ok;
        if (mounted && light != _light) setState(() => _light = light);
      });
    } catch (_) {
      // The live hint is a help only; the photo is still checked after it is taken.
    }
  }

  Future<void> _take() async {
    final c = _controller;
    if (c == null || _taking || widget.checking) return;
    setState(() => _taking = true);
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
      final raw = await grabCameraFrame() ?? await (await c.takePicture()).readAsBytes();
      final jpeg = prepareSelfie(raw);
      await widget.onCaptured(jpeg);
    } catch (e) {
      debugPrint('Selfie camera could not take a photo: $e');
      if (mounted) _unavailable();
      return;
    } finally {
      if (mounted) setState(() => _taking = false);
    }
    if (mounted && !_gone) await _watchLight();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null) return;
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      _controller = null;
      c.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && !_gone) {
      _open();
    }
  }

  @override
  void dispose() {
    _gone = true;
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final busy = _taking || widget.checking;
    final warn = widget.message != null || _light == _Light.dark || _light == _Light.bright;
    final ring = busy
        ? AppColors.primaryBlue
        : warn
        ? context.color.error
        : AppColors.blue300;
    final hint = busy
        ? (widget.checking ? tr.selfieCheckingPhoto : tr.selfieHoldStill)
        : widget.message ??
              switch (_light) {
                _Light.dark => tr.selfieLiveTooDark,
                _Light.bright => tr.selfieLiveTooBright,
                _ => tr.selfieOvalHint,
              };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: const Key('selfie-oval'),
          width: selfieOvalSize.width,
          height: selfieOvalSize.height,
          decoration: ShapeDecoration(
            shape: OvalBorder(side: BorderSide(color: ring, width: 4)),
            color: AppColors.cFF0B0D1A,
          ),
          padding: const EdgeInsets.all(4),
          child: ClipOval(
            child: c == null || !c.value.isInitialized
                ? const Center(child: CircularProgressIndicator(color: AppColors.blue500, strokeWidth: 2))
                : FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: 300,
                      height: 300 * _previewHeightPerWidth(c),
                      child: CameraPreview(c),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          hint,
          key: const Key('selfie-hint'),
          textAlign: TextAlign.center,
          style: context.typo.labelMedium.copyWith(
            fontWeight: FontWeight.w600,
            color: warn && !busy ? context.color.error : context.color.grey800,
          ),
        ),
        const SizedBox(height: 16),
        PrimaryButton(
          key: const Key('selfie-shutter'),
          onPressed: c == null || busy ? null : _take,
          child: busy
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2),
                )
              : Text(tr.selfieTakePhoto),
        ),
      ],
    );
  }

  /// The preview's height for each unit of width as CameraPreview draws it: upright on a phone held upright,
  /// as the camera gives it on the web.
  double _previewHeightPerWidth(CameraController c) {
    final ratio = c.value.aspectRatio; // the camera's width over height
    if (ratio <= 0) return 4 / 3;
    final upright = c.value.deviceOrientation == DeviceOrientation.portraitUp ||
        c.value.deviceOrientation == DeviceOrientation.portraitDown;
    return upright ? ratio : 1 / ratio;
  }
}
