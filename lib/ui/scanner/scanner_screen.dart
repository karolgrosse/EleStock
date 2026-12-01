import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../item_details/item_details_screen.dart';
import 'scanner_camera.dart';
import 'scanner_view_model.dart';

/// Scan a box's QR label to open its item. The id can also be typed in,
/// for a torn label or a device without a camera.
class ScannerScreen extends StatelessWidget {
  const ScannerScreen({super.key, this.cameraBuilder = buildDeviceCamera});

  /// The camera preview. Tests replace it, because there is no camera in a
  /// widget test.
  final ScannerCameraBuilder cameraBuilder;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: ScannerViewModel.of,
      child: Scaffold(
        appBar: AppBar(title: const Text('Scan')),
        body: ScannerBody(cameraBuilder: cameraBuilder),
      ),
    );
  }
}

/// The scanner content without a Scaffold, so the app shell can use it as a
/// tab. Needs a [ScannerViewModel] above it.
class ScannerBody extends StatefulWidget {
  const ScannerBody({super.key, this.cameraBuilder = buildDeviceCamera});

  final ScannerCameraBuilder cameraBuilder;

  @override
  State<ScannerBody> createState() => _ScannerBodyState();
}

class _ScannerBodyState extends State<ScannerBody> {
  // Local UI state only: what is typed in the field, and whether the camera
  // should pause because an item is open.
  final _code = TextEditingController();
  bool _itemOpen = false;

  /// The camera sees the same label many times a second. A code that was
  /// just looked up is ignored for a moment, so one wrong label shows one
  /// error instead of a flood.
  String? _lastCode;
  DateTime _lastCodeAt = DateTime(0);
  static const _repeatDelay = Duration(seconds: 3);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  /// The manual field and the Open button.
  Future<void> _openTyped() async {
    final id = await context.read<ScannerViewModel>().lookUp(_code.text);
    if (id == null || !mounted) return;
    _code.clear();
    await _openItem(id);
  }

  /// A QR code seen by the camera.
  Future<void> _onScanned(String code) async {
    final vm = context.read<ScannerViewModel>();
    final now = DateTime.now();
    if (_itemOpen || vm.state is ScannerLookingUp) return;
    if (code == _lastCode && now.difference(_lastCodeAt) < _repeatDelay) {
      return;
    }
    _lastCode = code;
    _lastCodeAt = now;

    final id = await vm.lookUp(code);
    if (id == null || !mounted) return;
    unawaited(HapticFeedback.mediumImpact());
    await _openItem(id);
  }

  Future<void> _openItem(String id) async {
    final navigator = Navigator.of(context);
    setState(() => _itemOpen = true);
    await navigator.push(
      MaterialPageRoute<void>(builder: (_) => ItemDetailsScreen(itemId: id)),
    );
    if (!mounted) return;
    // Back from the item: ready for the next box, even the same one again.
    _lastCode = null;
    setState(() => _itemOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<ScannerViewModel>().state;
    final busy = state is ScannerLookingUp;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            // A square preview, but not a giant one on the workshop tablet.
            constraints: const BoxConstraints(maxWidth: 480),
            child: AspectRatio(
              aspectRatio: 1,
              child: widget.cameraBuilder(
                context,
                onCode: _onScanned,
                paused: _itemOpen,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Point the camera at the QR label on a box.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        TextField(
          key: const Key('item-id-field'),
          controller: _code,
          enabled: !busy,
          textInputAction: TextInputAction.go,
          decoration: InputDecoration(
            labelText: 'Or type the item id',
            hintText: 'e.g. dt-crimp-16',
            border: const OutlineInputBorder(),
            errorText: switch (state) {
              ScannerNotFound(:final code) when code.isEmpty =>
                'Enter an item id',
              ScannerNotFound(:final code) => 'No item with the id "$code"',
              ScannerError(:final message) => message,
              _ => null,
            },
          ),
          onChanged: (_) {
            if (state is ScannerNotFound || state is ScannerError) {
              context.read<ScannerViewModel>().reset();
            }
          },
          onSubmitted: (_) => _openTyped(),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: busy ? null : _openTyped,
          icon: busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.open_in_new),
          label: const Text('Open item'),
        ),
      ],
    );
  }
}
