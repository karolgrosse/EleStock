import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Builds the camera part of the scanner. [onCode] is called with the raw
/// text of every QR code the camera sees. Tests pass their own builder,
/// because there is no camera in a widget test.
typedef ScannerCameraBuilder = Widget Function(
  BuildContext context, {
  required ValueChanged<String> onCode,
  required bool paused,
});

/// The real camera, from `mobile_scanner`.
Widget buildDeviceCamera(
  BuildContext context, {
  required ValueChanged<String> onCode,
  required bool paused,
}) => cameraSupported
    ? ScannerCamera(onCode: onCode, paused: paused)
    : const _CameraMessage(
        icon: Icons.no_photography_outlined,
        message: 'This device has no camera scanner. Type the id below.',
      );

/// `mobile_scanner` works on Android, iOS, macOS and the web, not on
/// Windows or Linux.
bool get cameraSupported =>
    kIsWeb ||
    switch (defaultTargetPlatform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      _ => false,
    };

/// Live camera preview that reads QR codes.
///
/// The camera only runs while it is visible: it stops when [paused] is set
/// (an item is open), when its tab is hidden ([TickerMode] off) and when the
/// app goes to the background, and starts again when all three are over.
class ScannerCamera extends StatefulWidget {
  const ScannerCamera({super.key, required this.onCode, required this.paused});

  final ValueChanged<String> onCode;
  final bool paused;

  @override
  State<ScannerCamera> createState() => _ScannerCameraState();
}

class _ScannerCameraState extends State<ScannerCamera>
    with WidgetsBindingObserver {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    autoStart: false,
  );

  bool _tabVisible = true;
  bool _appInForeground = true;
  bool _running = false;

  bool get _shouldRun => !widget.paused && _tabVisible && _appInForeground;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabVisible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(ScannerCamera oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appInForeground = state == AppLifecycleState.resumed;
    _sync();
  }

  /// Starts or stops the camera to match [_shouldRun].
  void _sync() {
    if (_shouldRun == _running) return;
    _running = _shouldRun;
    // Errors (no permission, no camera) are shown by the errorBuilder.
    unawaited(
      (_running ? _controller.start() : _controller.stop()).catchError((_) {}),
    );
  }

  void _onDetect(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.isNotEmpty) {
        widget.onCode(value);
        return;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Camera preview. Point it at a QR label.',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: MobileScanner(
          controller: _controller,
          onDetect: _onDetect,
          errorBuilder: (context, error) => _CameraMessage(
            icon: Icons.no_photography_outlined,
            message: switch (error.errorCode) {
              MobileScannerErrorCode.permissionDenied =>
                'Camera access was denied. Allow it in the system settings, '
                    'or type the id below.',
              MobileScannerErrorCode.unsupported =>
                'This device has no camera scanner. Type the id below.',
              _ => 'The camera could not start. Type the id below.',
            },
          ),
          overlayBuilder: (context, constraints) => Center(
            child: Container(
              width: constraints.biggest.shortestSide * 0.65,
              height: constraints.biggest.shortestSide * 0.65,
              decoration: BoxDecoration(
                border: Border.all(color: colors.primary, width: 3),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown instead of the preview when there is no camera to use.
class _CameraMessage extends StatelessWidget {
  const _CameraMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: theme.colorScheme.outline),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
