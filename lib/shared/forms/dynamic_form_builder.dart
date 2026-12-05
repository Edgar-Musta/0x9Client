import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/db/app_database.dart';
import '../../app/theme.dart';
import '../ui/widgets.dart';

/// Renders a form from `custom_field_definitions` rows. The widget knows
/// nothing about any industry: labels, types, options and requirements all
/// come from tenant configuration.
class DynamicFormBuilder extends StatefulWidget {
  const DynamicFormBuilder({
    super.key,
    required this.fields,
    required this.onSubmit,
    this.initialValues = const <String, dynamic>{},
    this.submitLabel = 'Save',
    this.showSubmit = true,
    this.onChanged,
  });

  final List<CustomFieldDefinition> fields;
  final Map<String, dynamic> initialValues;
  final ValueChanged<Map<String, dynamic>> onSubmit;
  final String submitLabel;
  final bool showSubmit;

  /// Fires after every edit with the current values. The POS uses this to react
  /// the moment a serial or barcode field receives a scan.
  final ValueChanged<Map<String, dynamic>>? onChanged;

  @override
  State<DynamicFormBuilder> createState() => _DynamicFormBuilderState();
}

class _DynamicFormBuilderState extends State<DynamicFormBuilder> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _controllers =
      <String, TextEditingController>{};
  final Map<String, dynamic> _values = <String, dynamic>{};
  final Set<String> _boolErrors = <String>{};

  static final DateFormat _displayFormat = DateFormat('d MMM yyyy');
  static final DateFormat _storageFormat = DateFormat('yyyy-MM-dd');

  @override
  void initState() {
    super.initState();
    _ensureControllers();
  }

  @override
  void didUpdateWidget(covariant DynamicFormBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKeys = oldWidget.fields.map((f) => f.fieldKey).toSet();
    final newKeys = widget.fields.map((f) => f.fieldKey).toSet();
    if (!oldKeys.containsAll(newKeys) || !newKeys.containsAll(oldKeys)) {
      _ensureControllers();
    }
  }

  void _ensureControllers() {
    for (final field in widget.fields) {
      if (field.dataType == 'boolean') continue;
      if (_controllers.containsKey(field.fieldKey)) continue;
      final initial = _initialText(field);
      _controllers[field.fieldKey] = TextEditingController(text: initial);
      _values[field.fieldKey] = _initialValue(field);
    }
    final staleKeys = _controllers.keys
        .where((key) => !widget.fields.any((f) => f.fieldKey == key))
        .toList(growable: false);
    for (final key in staleKeys) {
      _controllers.remove(key)?.dispose();
      _values.remove(key);
    }
  }

  String _initialText(CustomFieldDefinition field) {
    final value = widget.initialValues[field.fieldKey] ?? field.defaultValue;
    if (value == null) return '';
    if (field.dataType == 'date') {
      final parsed = DateTime.tryParse(value.toString());
      if (parsed != null) return _displayFormat.format(parsed);
    }
    return value.toString();
  }

  dynamic _initialValue(CustomFieldDefinition field) {
    final raw = widget.initialValues[field.fieldKey];
    if (raw != null) return raw;
    final fallback = field.defaultValue;
    if (fallback == null) {
      return field.dataType == 'boolean' ? false : null;
    }
    switch (field.dataType) {
      case 'number':
        return double.tryParse(fallback);
      case 'boolean':
        return fallback == 'true' || fallback == '1';
      default:
        return fallback;
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.fields.isEmpty) {
      return const EmptyState(
        icon: Icons.playlist_add_outlined,
        title: 'No fields yet',
        message:
            'Add a field definition and it appears here automatically — no '
            'code, no rebuild.',
      );
    }
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < widget.fields.length; index++) ...[
            _buildField(widget.fields[index]),
            if (index != widget.fields.length - 1) const SizedBox(height: 14),
          ],
          if (widget.showSubmit) ...[
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _submit,
              child: Text(widget.submitLabel),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildField(CustomFieldDefinition field) {
    final label = _label(field);
    final required = field.isRequired;
    Widget input;
    switch (field.dataType) {
      case 'number':
        input = TextFormField(
          controller: _controllers[field.fieldKey],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (value) => _setValue(field.fieldKey, value),
          validator: (value) {
            if (required && (value == null || value.trim().isEmpty)) {
              return 'This field is required.';
            }
            if (value != null &&
                value.trim().isNotEmpty &&
                double.tryParse(value.trim()) == null) {
              return 'Enter a number.';
            }
            return null;
          },
          decoration: const InputDecoration(hintText: '0'),
        );
        break;
      case 'date':
        input = TextFormField(
          controller: _controllers[field.fieldKey],
          readOnly: true,
          onTap: () => _pickDate(field),
          validator: (value) {
            if (required && (value == null || value.trim().isEmpty)) {
              return 'Choose a date.';
            }
            return null;
          },
          decoration: const InputDecoration(
            hintText: 'Choose a date',
            suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
          ),
        );
        break;
      case 'dropdown':
        final options = fieldOptions(field);
        final current = _values[field.fieldKey]?.toString();
        input = DropdownButtonFormField<String>(
          value: options.contains(current) ? current : null,
          items: options
              .map((option) => DropdownMenuItem<String>(
                    value: option,
                    child: Text(option),
                  ))
              .toList(growable: false),
          onChanged: (value) => _setValue(field.fieldKey, value),
          validator: (value) =>
              required && (value == null || value.isEmpty) ? 'Choose an option.' : null,
          decoration: const InputDecoration(hintText: 'Select'),
        );
        break;
      case 'boolean':
        final value = _values[field.fieldKey] == true;
        input = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppColors.slateTint,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _boolErrors.contains(field.fieldKey)
                      ? AppColors.red
                      : AppColors.border,
                ),
              ),
              child: SwitchListTile.adaptive(
                value: value,
                onChanged: (next) {
                  setState(() {
                    _values[field.fieldKey] = next;
                    _boolErrors.remove(field.fieldKey);
                  });
                  _notifyChanged();
                },
                title: Text(label, style: const TextStyle(fontSize: 13.5)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              ),
            ),
            if (_boolErrors.contains(field.fieldKey))
              const Padding(
                padding: EdgeInsets.only(top: 6, left: 12),
                child: Text(
                  'This field is required.',
                  style: TextStyle(color: AppColors.redInk, fontSize: 12),
                ),
              ),
          ],
        );
        break;
      default:
        input = TextFormField(
          controller: _controllers[field.fieldKey],
          onChanged: (value) => _setValue(field.fieldKey, value),
          validator: (value) {
            if (required && (value == null || value.trim().isEmpty)) {
              return 'This field is required.';
            }
            return null;
          },
          decoration: InputDecoration(
            hintText: field.dataType == 'barcode_serial_scan'
                ? 'Scan or type the code'
                : 'Enter $label',
            prefixIcon: field.dataType == 'barcode_serial_scan'
                ? const Icon(Icons.qr_code_scanner_outlined, size: 19)
                : null,
            helperText: field.dataType == 'barcode_serial_scan'
                ? 'Works with a USB scanner or the phone camera.'
                : null,
          ),
        );
    }

    if (field.dataType == 'boolean') {
      return input;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (field.dataType != 'boolean') FormFieldLabel(label, required: required),
        input,
      ],
    );
  }

  String _label(CustomFieldDefinition field) {
    final label = field.label.trim();
    return label.isEmpty ? field.fieldKey : label;
  }

  Future<void> _pickDate(CustomFieldDefinition field) async {
    final now = DateTime.now();
    final current = _values[field.fieldKey]?.toString();
    final parsed = current == null ? null : DateTime.tryParse(current);
    final picked = await showDatePicker(
      context: context,
      initialDate: parsed ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 30),
    );
    if (picked == null) return;
    if (!mounted) return;
    _controllers[field.fieldKey]?.text = _displayFormat.format(picked);
    setState(() {
      _values[field.fieldKey] = _storageFormat.format(picked);
    });
    _notifyChanged();
  }

  void _setValue(String key, dynamic value) {
    _values[key] = value;
    _notifyChanged();
  }

  void _notifyChanged() {
    widget.onChanged?.call(
      Map<String, dynamic>.unmodifiable(Map<String, dynamic>.from(_values)),
    );
  }

  void _submit() {
    final formValid = _formKey.currentState?.validate() ?? false;
    final boolErrors = <String>{};
    for (final field in widget.fields) {
      if (field.dataType != 'boolean' || !field.isRequired) continue;
      final value = _values[field.fieldKey];
      final truthy = value == true || value == 'true' || value == 1;
      if (!truthy) boolErrors.add(field.fieldKey);
    }
    if (!formValid || boolErrors.isNotEmpty) {
      setState(() => _boolErrors
        ..clear()
        ..addAll(boolErrors));
      return;
    }
    final payload = <String, dynamic>{};
    for (final field in widget.fields) {
      final raw = _values[field.fieldKey];
      switch (field.dataType) {
        case 'number':
          payload[field.fieldKey] =
              raw is num ? raw.toDouble() : double.tryParse(raw?.toString() ?? '');
          break;
        case 'boolean':
          payload[field.fieldKey] = raw == true;
          break;
        default:
          payload[field.fieldKey] = raw;
          break;
      }
    }
    widget.onSubmit(Map<String, dynamic>.unmodifiable(payload));
  }
}

List<String> fieldOptions(CustomFieldDefinition field) {
  try {
    final decoded = jsonDecode(field.options);
    if (decoded is List) {
      return decoded.map((entry) => entry.toString()).toList(growable: false);
    }
  } on FormatException {
    return const <String>[];
  }
  return const <String>[];
}
