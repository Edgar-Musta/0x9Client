import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/blueprints/blueprint_models.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../shared/forms/dynamic_form_builder.dart';
import '../../../../shared/ui/category_visuals.dart';
import '../../../../shared/ui/widgets.dart';

class CustomFieldsScreen extends ConsumerStatefulWidget {
  const CustomFieldsScreen({super.key});

  @override
  ConsumerState<CustomFieldsScreen> createState() => _CustomFieldsScreenState();
}

class _CustomFieldsScreenState extends ConsumerState<CustomFieldsScreen> {
  static const List<String> _entities = [
    'product',
    'customer',
    'order',
    'order_item',
    'supplier',
  ];

  String _entity = 'product';

  @override
  Widget build(BuildContext context) {
    // Rebuild labels whenever the tenant edits its vocabulary.
    ref.watch(terminologyProvider);
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    final fieldsAsync = ref.watch(customFieldsProvider(_entity));
    final fields = fieldsAsync.valueOrNull ?? const <CustomFieldDefinition>[];

    return SettingsScaffold(
      title: 'Custom Fields',
      subtitle: 'Extra data on your records, without code.',
      actions: [
        IconButton(
          tooltip: 'Preview form',
          onPressed: fields.isEmpty ? null : () => _preview(fields),
          icon: const Icon(Icons.visibility_outlined),
        ),
        const SizedBox(width: 8),
      ],
      floatingActionButton: FloatingActionButton.extended(
        onPressed: tenant == null
            ? null
            : () => _openEditor(
                  tenantId: tenant.id,
                  nextSortOrder: fields.isEmpty
                      ? 10
                      : fields
                              .map((f) => f.sortOrder)
                              .reduce((a, b) => a > b ? a : b) +
                          10,
                ),
        icon: const Icon(Icons.add),
        label: const Text('Add field'),
      ),
      child: fieldsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => _LoadError(
          message: 'Custom fields could not be loaded.',
          onRetry: () => ref.invalidate(customFieldsProvider(_entity)),
        ),
        data: (fields) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entity in _entities)
                  _EntityPill(
                    label: _entityLabel(entity),
                    selected: _entity == entity,
                    onTap: () => setState(() => _entity = entity),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _EngineExplainer(entityLabel: _entityLabel(_entity)),
            const SizedBox(height: 16),
            if (fields.isEmpty)
              EmptyState(
                icon: Icons.playlist_add_outlined,
                title: 'No fields for ${_entityLabel(_entity).toLowerCase()} yet',
                message:
                    'Fields you add here appear on the ${_entityLabel(_entity).toLowerCase()} '
                    'form immediately. Nothing is compiled in.',
                action: tenant == null
                    ? null
                    : OutlinedButton.icon(
                        onPressed: () => _openEditor(
                          tenantId: tenant.id,
                          nextSortOrder: 10,
                        ),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add the first field'),
                      ),
              )
            else
              for (var index = 0; index < fields.length; index++) ...[
                _FieldCard(
                  field: fields[index],
                  onEdit: tenant == null
                      ? null
                      : () => _openEditor(
                            tenantId: tenant.id,
                            existing: fields[index],
                            nextSortOrder: fields[index].sortOrder,
                          ),
                  onDelete: () => _delete(fields[index]),
                ),
                if (index != fields.length - 1) const SizedBox(height: 10),
              ],
          ],
        ),
      ),
    );
  }

  String _entityLabel(String entity) {
    switch (entity) {
      case 'order_item':
        return ref.read(termPluralProvider('order_item'));
      case 'product':
        return ref.read(termPluralProvider('product'));
      case 'customer':
        return ref.read(termPluralProvider('customer'));
      case 'order':
        return ref.read(termPluralProvider('order'));
      case 'supplier':
        return ref.read(termPluralProvider('supplier'));
      default:
        return entity;
    }
  }

  Future<void> _openEditor({
    required String tenantId,
    required int nextSortOrder,
    CustomFieldDefinition? existing,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _CustomFieldDialog(
        tenantId: tenantId,
        entityType: _entity,
        existing: existing,
        nextSortOrder: nextSortOrder,
      ),
    );
    if (saved == true && mounted) {
      showToast(context, 'Custom field saved.', tone: StatusTone.green);
    }
  }

  Future<void> _delete(CustomFieldDefinition field) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete this field?',
      message:
          '“${field.label}” will be removed from forms. Values already captured '
          'stay in historical records.',
    );
    if (!confirmed || !mounted) return;
    try {
      await ref.read(databaseProvider).metaDao.deleteCustomField(field.id);
      if (!mounted) return;
      showToast(context, 'Field deleted.', tone: StatusTone.green);
    } catch (error) {
      if (!mounted) return;
      showToast(context, 'The field could not be deleted.', tone: StatusTone.red);
    }
  }

  Future<void> _preview(List<CustomFieldDefinition> fields) async {
    final captured = await showDialog<int>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 720),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const IconBadge(icon: Icons.visibility_outlined, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Live form preview',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _entityLabel(_entity),
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Flexible(
                  child: SingleChildScrollView(
                    child: DynamicFormBuilder(
                      fields: fields,
                      submitLabel: 'Capture values',
                      onSubmit: (values) {
                        Navigator.of(context).pop(values.length);
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (captured != null && context.mounted) {
      showToast(
        context,
        'Captured $captured value${captured == 1 ? '' : 's'} from the preview.',
        tone: StatusTone.green,
      );
    }
  }
}

class _EntityPill extends StatelessWidget {
  const _EntityPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.ink : AppColors.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppColors.ink : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : AppColors.inkSoft,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _EngineExplainer extends StatelessWidget {
  const _EngineExplainer({required this.entityLabel});

  final String entityLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.blueTint,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 18, color: AppColors.blueInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Field definitions drive $entityLabel forms, the POS grid, '
              'receipts, invoices and reports. Toggle where each one appears.',
              style: const TextStyle(
                color: AppColors.blueInk,
                fontSize: 12.5,
                height: 1.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldCard extends StatelessWidget {
  const _FieldCard({
    required this.field,
    required this.onEdit,
    required this.onDelete,
  });

  final CustomFieldDefinition field;
  final VoidCallback? onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final flags = <Widget>[
      if (field.isRequired)
        const StatusPill(label: 'Required', tone: StatusTone.amber),
      if (field.showInPosGrid)
        const StatusPill(label: 'POS grid', tone: StatusTone.blue),
      if (field.showOnReceipt)
        const StatusPill(label: 'Receipt', tone: StatusTone.neutral),
      if (field.showOnInvoice)
        const StatusPill(label: 'Invoice', tone: StatusTone.neutral),
      if (field.showInReports)
        const StatusPill(label: 'Reports', tone: StatusTone.neutral),
    ];

    return SurfaceCard(
      onTap: onEdit,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: customFieldTypeIcon(field.dataType), size: 44),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  field.label,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${field.fieldKey}  ·  ${customFieldTypeLabel(field.dataType)}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12,
                  ),
                ),
                if (flags.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  Wrap(spacing: 6, runSpacing: 6, children: flags),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Edit',
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, size: 19),
          ),
          IconButton(
            tooltip: 'Delete',
            onPressed: onDelete,
            icon: const Icon(
              Icons.delete_outline,
              size: 19,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomFieldDialog extends StatefulWidget {
  const _CustomFieldDialog({
    required this.tenantId,
    required this.entityType,
    required this.existing,
    required this.nextSortOrder,
  });

  final String tenantId;
  final String entityType;
  final CustomFieldDefinition? existing;
  final int nextSortOrder;

  @override
  State<_CustomFieldDialog> createState() => _CustomFieldDialogState();
}

class _CustomFieldDialogState extends State<_CustomFieldDialog> {
  late final TextEditingController _label;
  late final TextEditingController _key;
  late final TextEditingController _options;
  late final TextEditingController _defaultValue;
  late String _dataType;
  late bool _required;
  late bool _posGrid;
  late bool _receipt;
  late bool _invoice;
  late bool _reports;
  bool _keyTouched = false;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _label = TextEditingController(text: existing?.label ?? '');
    _key = TextEditingController(text: existing?.fieldKey ?? '');
    _options = TextEditingController(
      text: existing == null ? '' : fieldOptions(existing).join(', '),
    );
    _defaultValue =
        TextEditingController(text: existing?.defaultValue ?? '');
    _dataType = existing?.dataType ?? 'text';
    _required = existing?.isRequired ?? false;
    _posGrid = existing?.showInPosGrid ?? false;
    _receipt = existing?.showOnReceipt ?? false;
    _invoice = existing?.showOnInvoice ?? false;
    _reports = existing?.showInReports ?? false;
    _keyTouched = existing != null;
  }

  @override
  void dispose() {
    _label.dispose();
    _key.dispose();
    _options.dispose();
    _defaultValue.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 580,
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      editing ? 'Edit custom field' : 'Add custom field',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null) ...[
                        _DialogError(message: _error!),
                        const SizedBox(height: 12),
                      ],
                      const FormFieldLabel('Label', required: true),
                      TextFormField(
                        controller: _label,
                        onChanged: (value) {
                          if (!_keyTouched) {
                            _key.text = _slug(value);
                          }
                        },
                        decoration: const InputDecoration(
                          hintText: 'e.g. IMEI / serial number',
                        ),
                      ),
                      const SizedBox(height: 12),
                      const FormFieldLabel('Key', required: true),
                      TextFormField(
                        controller: _key,
                        readOnly: editing,
                        onChanged: (_) => _keyTouched = true,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'imei_serial',
                          helperText: editing
                              ? 'The key is fixed once saved so stored values stay intact.'
                              : 'Used in stored data, receipts and reports.',
                        ),
                      ),
                      const SizedBox(height: 12),
                      const FormFieldLabel('Type', required: true),
                      DropdownButtonFormField<String>(
                        value: _dataType,
                        items: kCustomFieldTypes
                            .map((type) => DropdownMenuItem<String>(
                                  value: type,
                                  child: Row(
                                    children: [
                                      Icon(
                                        customFieldTypeIcon(type),
                                        size: 17,
                                        color: AppColors.inkSoft,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(customFieldTypeLabel(type)),
                                    ],
                                  ),
                                ))
                            .toList(growable: false),
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() => _dataType = value);
                        },
                      ),
                      if (_dataType == 'dropdown') ...[
                        const SizedBox(height: 12),
                        const FormFieldLabel('Options', required: true),
                        TextFormField(
                          controller: _options,
                          decoration: const InputDecoration(
                            hintText: 'Small, Medium, Large',
                            helperText: 'Separate options with commas.',
                          ),
                        ),
                      ],
                      if (_dataType != 'boolean' && _dataType != 'dropdown') ...[
                        const SizedBox(height: 12),
                        const FormFieldLabel('Default value'),
                        TextFormField(
                          controller: _defaultValue,
                          decoration: const InputDecoration(
                            hintText: 'Optional',
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.slateTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            _FlagTile(
                              title: 'Required',
                              value: _required,
                              onChanged: (value) => setState(() => _required = value),
                            ),
                            const Divider(height: 1, indent: 14, endIndent: 14),
                            _FlagTile(
                              title: 'Show in POS grid',
                              value: _posGrid,
                              onChanged: (value) => setState(() => _posGrid = value),
                            ),
                            const Divider(height: 1, indent: 14, endIndent: 14),
                            _FlagTile(
                              title: 'Show on receipt',
                              value: _receipt,
                              onChanged: (value) => setState(() => _receipt = value),
                            ),
                            const Divider(height: 1, indent: 14, endIndent: 14),
                            _FlagTile(
                              title: 'Show on invoice',
                              value: _invoice,
                              onChanged: (value) => setState(() => _invoice = value),
                            ),
                            const Divider(height: 1, indent: 14, endIndent: 14),
                            _FlagTile(
                              title: 'Show in reports',
                              value: _reports,
                              onChanged: (value) => setState(() => _reports = value),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _saving ? null : () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(editing ? 'Save changes' : 'Add field'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final label = _label.text.trim();
    final key = _key.text.trim();
    if (label.isEmpty) {
      setState(() => _error = 'Give the field a label.');
      return;
    }
    if (!RegExp(r'^[a-z][a-z0-9_]{1,63}$').hasMatch(key)) {
      setState(() => _error =
          'The key must start with a letter and use lowercase letters, numbers or underscores.');
      return;
    }
    final options = _options.text
        .split(',')
        .map((option) => option.trim())
        .where((option) => option.isNotEmpty)
        .toList(growable: false);
    if (_dataType == 'dropdown' && options.isEmpty) {
      setState(() => _error = 'Add at least one dropdown option.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await ref.read(databaseProvider).metaDao.saveCustomField(
            id: widget.existing?.id,
            tenantId: widget.tenantId,
            entityType: widget.entityType,
            fieldKey: key,
            label: label,
            dataType: _dataType,
            options: options,
            isRequired: _required,
            showInPosGrid: _posGrid,
            showOnReceipt: _receipt,
            showOnInvoice: _invoice,
            showInReports: _reports,
            defaultValue: _defaultValue.text,
            sortOrder: widget.existing?.sortOrder ?? widget.nextSortOrder,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString().contains('UNIQUE')
            ? 'A field with this key already exists for this record type.'
            : error is ArgumentError
                ? error.toString().replaceFirst('Invalid argument(s): ', '')
                : 'The field could not be saved. Try a different key.';
      });
    }
  }

  static String _slug(String value) {
    var key = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (key.isEmpty) return 'field';
    if (!RegExp(r'^[a-z]').hasMatch(key)) key = 'f_$key';
    if (key.length < 2) key = '${key}_1';
    if (key.length > 64) key = key.substring(0, 64);
    return key;
  }
}

class _FlagTile extends StatelessWidget {
  const _FlagTile({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      value: value,
      onChanged: onChanged,
      title: Text(title, style: const TextStyle(fontSize: 13)),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      visualDensity: VisualDensity.compact,
    );
  }
}

class _DialogError extends StatelessWidget {
  const _DialogError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.redTint,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        message,
        style: const TextStyle(
          color: AppColors.redInk,
          fontSize: 12.5,
          height: 1.4,
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 32, color: AppColors.muted),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
