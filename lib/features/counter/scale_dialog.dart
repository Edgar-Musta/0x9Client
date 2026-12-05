import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/domain/scale_reading.dart';
import '../../shared/ui/widgets.dart';

/// Captures a weighing-scale frame. Most scales present as a keyboard and send
/// the value followed by Enter, so the same field works for USB HID, serial
/// adapters and manual entry.
Future<ScaleReading?> showScaleDialog(
  BuildContext context, {
  required String targetUnit,
}) {
  return showDialog<ScaleReading>(
    context: context,
    builder: (context) => _ScaleDialog(targetUnit: targetUnit),
  );
}

class _ScaleDialog extends StatefulWidget {
  const _ScaleDialog({required this.targetUnit});

  final String targetUnit;

  @override
  State<_ScaleDialog> createState() => _ScaleDialogState();
}

class _ScaleDialogState extends State<_ScaleDialog> {
  final TextEditingController _controller = TextEditingController();
  ScaleReading? _reading;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _capture() {
    final parsed = ScaleReading.parse(_controller.text);
    if (parsed == null) {
      setState(() => _reading = null);
      showToast(context, 'That reading could not be understood.', tone: StatusTone.red);
      return;
    }
    setState(() => _reading = parsed);
  }

  @override
  Widget build(BuildContext context) {
    final converted = _reading?.valueIn(widget.targetUnit);
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Read the scale'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Step on the scale, then save. You can also type the weight the '
              'scale shows.',
              style: TextStyle(
                color: AppColors.inkSoft,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            const FormFieldLabel('Scale reading'),
            TextField(
              controller: _controller,
              autofocus: true,
              onChanged: (_) => _capture(),
              onSubmitted: (_) => _capture(),
              decoration: InputDecoration(
                hintText: 'ST,GS, 12.450 kg',
                suffixIcon: IconButton(
                  onPressed: _capture,
                  icon: const Icon(Icons.download_outlined),
                  tooltip: 'Read now',
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.slateTint,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Text(
                    converted == null
                        ? 'Waiting for a stable reading'
                        : '${_format(converted)} ${widget.targetUnit}',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                  if (_reading != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Scale sent ${_format(_reading!.value)} '
                      '${_reading!.unit.isEmpty ? 'units' : _reading!.unit}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _reading == null
              ? null
              : () => Navigator.of(context).pop(_reading),
          child: const Text('Use reading'),
        ),
      ],
    );
  }

  static String _format(double value) {
    final text = value.toStringAsFixed(3);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}
