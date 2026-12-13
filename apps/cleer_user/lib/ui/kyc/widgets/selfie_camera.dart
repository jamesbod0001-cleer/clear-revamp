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

/// The width over height of the camera picture inside the oval (the oval less its 4 px ring on each side).
const _ovalAspect = (220 - 8) / (260 - 8);

/// How often the web's face finder looks at the camera, and how many good looks in a row take the photo (about a
/// second of holding still).
const _lookEvery = Duration(milliseconds: 200);
const _goodLooksToShoot = 5;

/// The words for what to change, from the live face finder.
String faceAdviceText(FaceAdvice advice) => switch (advice) {
  FaceAdvice.noFace => tr.selfieFaceNone,
  FaceAdvice.moreThanOne => tr.selfieFaceMany,
  FaceAdvice.tooFar => tr.selfieFaceFar,
  FaceAdvice.tooClose => tr.selfieFaceClose,
  FaceAdvice.offCentre => tr.selfieFaceCentre,
  FaceAdvice.tooDark => tr.selfieLiveTooDark,
  FaceAdvice.tooBright => tr.selfieLiveTooBright,
  FaceAdvice.backlit => tr.selfieFaceBacklit,
  FaceAdvice.lookStraight => tr.selfieFaceStraight,
  FaceAdvice.good => tr.selfieHoldStill,
};

/// The front camera inside the oval, with a hint under it and a button to take the photo. On the web a face finder
/// watches the camera and says what to change (closer, middle of the oval, look straight, light), then takes the
/// photo itself once the face has been right for about a second; only the oval's part of the frame is sent. On
/// phones the hint follows the light in the frame. Gives back the photo, prepared for upload, through [onCaptured];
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

  /// Web only: the face finder is running, its latest advice, and how many good looks in a row.
  bool _guide = false;
  FaceAdvice? _advice;
  int _goodLooks = 0;
  Timer? _looking;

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
      unawaited(_startGuide());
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

  /// Web only: loads the face finder and looks at the camera five times a second. If it cannot load, the button
  /// still takes the photo as before.
  Future<void> _startGuide() async {
    if (!kIsWeb) return;
    final ready = await loadFaceGuide().catchError((Object _) => false);
    if (!mounted || _gone || !ready) return;
    _guide = true;
    _looking?.cancel();
    _looking = Timer.periodic(_lookEvery, (_) => _look());
  }

  void _look() {
    if (!mounted || _gone || _controller == null) return;
    if (_taking || widget.checking) {
      _goodLooks = 0;
      return;
    }
    final seen = readFace();
    if (seen == null) return;
    final advice = faceAdvice(seen, ovalAspect: _ovalAspect);
    _goodLooks = advice == FaceAdvice.good ? _goodLooks + 1 : 0;
    if (advice != _advice) setState(() => _advice = advice);
    if (_goodLooks >= _goodLooksToShoot) {
      _goodLooks = 0;
      unawaited(_take());
    }
  }

  /// The part of the camera frame the oval shows, so the face fills the photo the way it filled the oval.
  (double, double, double, double)? _ovalCrop() {
    final frame = cameraFrameSize();
    return frame == null ? null : ovalWindow(frame.$1, frame.$2, _ovalAspect);
  }

  Future<void> _take() async {
    final c = _controller;
    if (c == null || _taking || widget.checking) return;
    setState(() => _taking = true);
    try {
      if (c.value.isStreamingImages) await c.stopImageStream();
      final raw = await grabCameraFrame(crop: kIsWeb ? _ovalCrop() : null) ?? await (await c.takePicture()).readAsBytes();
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
      _looking?.cancel();
      _guide = false;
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
    _looking?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final busy = _taking || widget.checking;
    // With the face finder running, its live advice leads; the note on a refused photo stays under it.
    final advice = _guide ? _advice : null;
    final ready = advice == FaceAdvice.good;
    final badLight = const {FaceAdvice.tooDark, FaceAdvice.tooBright, FaceAdvice.backlit}.contains(advice);
    final warn = advice != null
        ? badLight || advice == FaceAdvice.moreThanOne
        : widget.message != null || _light == _Light.dark || _light == _Light.bright;
    final ring = busy
        ? AppColors.primaryBlue
        : ready
        ? context.color.success
        : warn
        ? context.color.error
        : AppColors.blue300;
    final hint = busy
        ? (widget.checking ? tr.selfieCheckingPhoto : tr.selfieHoldStill)
        : advice != null
        ? faceAdviceText(advice)
        : widget.message ??
              switch (_light) {
                _Light.dark => tr.selfieLiveTooDark,
                _Light.bright => tr.selfieLiveTooBright,
                _ => tr.selfieOvalHint,
              };
    final note = !busy && advice != null && !ready ? widget.message : null;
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
            color: warn && !busy
                ? context.color.error
                : ready || busy
                ? context.color.success
                : context.color.grey800,
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(
            note,
            key: const Key('selfie-note'),
            textAlign: TextAlign.center,
            style: context.typo.labelSmall.copyWith(color: context.color.grey700),
          ),
        ],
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
