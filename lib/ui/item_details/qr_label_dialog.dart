import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../domain/item_code.dart';
import '../../domain/models/item.dart';

/// Shows the QR label of [item], to print and stick on its box (or to scan
/// straight from this screen with another phone).
Future<void> showQrLabelDialog(BuildContext context, Item item) =>
    showDialog<void>(
      context: context,
      builder: (context) => QrLabelDialog(item: item),
    );

class QrLabelDialog extends StatelessWidget {
  const QrLabelDialog({super.key, required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = itemCodeFor(item.id);
    return AlertDialog(
      title: const Text('QR label'),
      content: SizedBox(
        width: 260,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: 'QR code for ${item.name}',
              child: Container(
                // QR codes need a light background and a quiet zone to scan,
                // also in dark mode.
                color: Colors.white,
                padding: const EdgeInsets.all(12),
                child: QrImageView(
                  data: code,
                  size: 220,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              item.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            SelectableText(
              item.id,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
