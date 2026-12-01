import 'package:flutter/material.dart';

/// What the user entered in [showQuantityDialog].
typedef QuantityInput = ({int quantity, String? note});

/// Asks how many units to take or put back, with validation.
///
/// [max] limits the quantity (the current stock when taking); `null` means
/// no upper limit. [min] is 1 for taking and putting back, 0 for a stock
/// count (the box can be empty). [initial] prefills the field, and
/// [helperText] replaces the default "N in stock" hint.
/// Returns `null` when the dialog is cancelled.
Future<QuantityInput?> showQuantityDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required String unit,
  int? max,
  int min = 1,
  int? initial,
  String? helperText,
}) => showDialog<QuantityInput>(
  context: context,
  builder: (_) => _QuantityDialog(
    title: title,
    confirmLabel: confirmLabel,
    unit: unit,
    max: max,
    min: min,
    initial: initial ?? 1,
    helperText: helperText,
  ),
);

/// Validates the quantity field. Public so that it can be unit-tested.
String? validateQuantity(String? value, {int? max, int min = 1}) {
  final n = int.tryParse(value?.trim() ?? '');
  if (n == null) return 'Enter a whole number';
  if (n < min) return 'Enter at least $min';
  if (max != null && n > max) return 'Only $max left';
  return null;
}

class _QuantityDialog extends StatefulWidget {
  const _QuantityDialog({
    required this.title,
    required this.confirmLabel,
    required this.unit,
    required this.max,
    required this.min,
    required this.initial,
    required this.helperText,
  });

  final String title;
  final String confirmLabel;
  final String unit;
  final int? max;
  final int min;
  final int initial;
  final String? helperText;

  @override
  State<_QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<_QuantityDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _quantity = TextEditingController(text: '${widget.initial}');
  final _note = TextEditingController();

  @override
  void dispose() {
    _quantity.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop<QuantityInput>((
      quantity: int.parse(_quantity.text.trim()),
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const Key('quantity-field'),
              controller: _quantity,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Quantity',
                helperMaxLines: 2,
                suffixText: widget.unit,
                helperText:
                    widget.helperText ??
                    (widget.max == null
                        ? null
                        : '${widget.max} ${widget.unit} in stock'),
              ),
              validator: (v) =>
                  validateQuantity(v, max: widget.max, min: widget.min),
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _note,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                hintText: 'e.g. steering wheel harness',
              ),
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}
