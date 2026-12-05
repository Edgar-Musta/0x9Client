import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/forms/dynamic_form_builder.dart';
import '../../shared/ui/widgets.dart';

Future<Customer?> showCustomerForm(
  BuildContext context,
  WidgetRef ref, {
  Customer? existing,
}) {
  return showDialog<Customer>(
    context: context,
    builder: (context) => _CustomerForm(existing: existing),
  );
}

class _CustomerForm extends ConsumerStatefulWidget {
  const _CustomerForm({this.existing});

  final Customer? existing;

  @override
  ConsumerState<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends ConsumerState<_CustomerForm> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _address;
  late final TextEditingController _taxId;
  late final TextEditingController _creditLimit;
  late Map<String, dynamic> _custom;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _phone = TextEditingController(text: existing?.phone ?? '');
    _email = TextEditingController(text: existing?.email ?? '');
    _address = TextEditingController(text: existing?.address ?? '');
    _taxId = TextEditingController(text: existing?.taxId ?? '');
    _creditLimit = TextEditingController(
      text: existing == null || existing.creditLimit == 0
          ? ''
          : existing.creditLimit.toString(),
    );
    _custom = _decode(existing?.customData ?? '{}');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _address.dispose();
    _taxId.dispose();
    _creditLimit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      showToast(context, 'Give the customer a name.', tone: StatusTone.red);
      return;
    }
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    if (tenant == null) return;
    setState(() => _saving = true);
    try {
      final id = await ref.read(catalogDaoProvider).saveCustomer(
            id: widget.existing?.id,
            tenantId: tenant.id,
            name: _name.text,
            phone: _phone.text,
            email: _email.text,
            address: _address.text,
            creditLimit: parseMoney(_creditLimit.text) ?? 0,
            loyaltyPoints: widget.existing?.loyaltyPoints ?? 0,
            taxId: _taxId.text,
            customData: _custom,
            isActive: widget.existing?.isActive ?? true,
          );
      final saved = await ref.read(catalogDaoProvider).getCustomer(id);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = ref.watch(customFieldsProvider('customer')).valueOrNull ??
        const <CustomFieldDefinition>[];
    final activeFields = fields
        .where((field) => field.isActive && field.deletedAt == null)
        .toList(growable: false)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(widget.existing == null ? 'New customer' : 'Edit customer'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const FormFieldLabel('Name', required: true),
              TextField(controller: _name, autofocus: true),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FormFieldLabel('Phone'),
                        TextField(controller: _phone),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FormFieldLabel('Email'),
                        TextField(controller: _email),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const FormFieldLabel('Address'),
              TextField(controller: _address, minLines: 2, maxLines: 3),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FormFieldLabel('Tax ID'),
                        TextField(controller: _taxId),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FormFieldLabel('Credit limit'),
                        TextField(
                          controller: _creditLimit,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                          ],
                          decoration: const InputDecoration(
                            prefixText: 'UGX ',
                            hintText: '0',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (widget.existing != null) ...[
                const SizedBox(height: 12),
                Text(
                  '${formatPoints(widget.existing!.loyaltyPoints)} loyalty points',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12,
                  ),
                ),
              ],
              if (activeFields.isNotEmpty) ...[
                const SizedBox(height: 18),
                const SectionHeader(
                  title: 'Customer details',
                  subtitle: 'Fields your business configured.',
                ),
                const SizedBox(height: 10),
                DynamicFormBuilder(
                  fields: activeFields,
                  initialValues: _custom,
                  showSubmit: false,
                  onSubmit: (_) {},
                  onChanged: (values) => _custom = values,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save customer'),
        ),
      ],
    );
  }

  static Map<String, dynamic> _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } on FormatException {
      // Treated as empty.
    }
    return <String, dynamic>{};
  }
}
