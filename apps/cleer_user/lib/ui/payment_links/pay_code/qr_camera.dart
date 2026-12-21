// QR-Scan's live camera. Loaded only when the scan screen opens (deferred import), so mobile_scanner stays out of
// the web app's main script.
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_links/pay_code/qr_scan_target.dart'
    show QrCameraProblem;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// The back camera with a scan frame and a light switch. Calls [onScan] with each QR's text and [onProblem] once
/// when the camera can't start (no permission, no camera, or any other failure).
class QrCamera extends StatefulWidget {
  const QrCamera({super.key, required this.onScan, required this.onProblem});
  final ValueChanged<String> onScan;
  final ValueChanged<QrCameraProblem> onProblem;

  @override
  State<QrCamera> createState() => _QrCameraState();
}

class _QrCameraState extends State<QrCamera> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  var _reported = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_watch);
  }

  void _watch() {
    final error = _controller.value.error;
    if (error == null || _reported) return;
    _reported = true;
    widget.onProblem(
      error.errorCode == MobileScannerErrorCode.permissionDenied
          ? QrCameraProblem.denied
          : QrCameraProblem.unavailable,
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_watch);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: AspectRatio(
        aspectRatio: 1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: (capture) {
                for (final code in capture.barcodes) {
                  final raw = code.rawValue;
                  if (raw != null && raw.trim().isNotEmpty)
                    return widget.onScan(raw);
                }
              },
              errorBuilder: (context, _) =>
                  const ColoredBox(color: Colors.black),
            ),
            const IgnorePointer(child: CustomPaint(painter: _FramePainter())),
            Positioned(
              right: 12,
              bottom: 12,
              child: ValueListenableBuilder<MobileScannerState>(
                valueListenable: _controller,
                builder: (context, state, _) {
                  if (state.torchState == TorchState.unavailable ||
                      !state.isRunning)
                    return const SizedBox.shrink();
                  final on = state.torchState == TorchState.on;
                  return IconButton.filled(
                    key: const Key('qr-torch'),
                    tooltip: on ? tr.sellQrTorchOff : tr.sellQrTorchOn,
                    style: IconButton.styleFrom(
                      backgroundColor: on ? AppColors.brand : Colors.black54,
                    ),
                    onPressed: _controller.toggleTorch,
                    icon: Icon(
                      on
                          ? PhosphorIconsFill.flashlight
                          : PhosphorIconsBold.flashlight,
                      color: Colors.white,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A dimmed edge around a square window with bright corners, where the QR should sit.
class _FramePainter extends CustomPainter {
  const _FramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide * 0.68;
    final window = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side,
      height: side,
    );
    final hole = RRect.fromRectAndRadius(window, const Radius.circular(16));
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(hole),
      ),
      Paint()..color = Colors.black45,
    );
    final corner = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    const len = 28.0;
    final l = window.left, t = window.top, r = window.right, b = window.bottom;
    for (final path in [
      Path()
        ..moveTo(l, t + len)
        ..lineTo(l, t)
        ..lineTo(l + len, t),
      Path()
        ..moveTo(r - len, t)
        ..lineTo(r, t)
        ..lineTo(r, t + len),
      Path()
        ..moveTo(l, b - len)
        ..lineTo(l, b)
        ..lineTo(l + len, b),
      Path()
        ..moveTo(r - len, b)
        ..lineTo(r, b)
        ..lineTo(r, b - len),
    ]) {
      canvas.drawPath(path, corner);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
