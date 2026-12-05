import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../shared/ui/category_visuals.dart';
import '../../../../shared/ui/widgets.dart';
import 'template_preview.dart';

const List<String> _paperSizes = <String>['58mm', '80mm', 'A4', 'label'];

class TemplateEditorScreen extends ConsumerStatefulWidget {
  const TemplateEditorScreen({super.key, required this.template});

  final DocumentTemplate template;

  @override
  ConsumerState<TemplateEditorScreen> createState() =>
      _TemplateEditorScreenState();
}

class _TemplateEditorScreenState extends ConsumerState<TemplateEditorScreen> {
  late final TextEditingController _name;
  late String _paperSize;
  late bool _isDefault;
  late List<Map<String, dynamic>> _blocks;
  bool _saving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.template.name);
    _paperSize = widget.template.paperSize;
    _isDefault = widget.template.isDefault;
    _blocks = _decodeBlocks(widget.template.layout);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kindLabel = templateKindLabel(widget.template.kind);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Edit template'),
            Text(
              kindLabel,
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Preview',
            onPressed: _preview,
            icon: const Icon(Icons.visibility_outlined),
          ),
          const SizedBox(width: 4),
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Save'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.blueTint,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.view_quilt_outlined,
                          size: 18, color: AppColors.blueInk),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'A document is a list of blocks. Reorder them, edit '
                          'their words, and drop in tokens like '
                          '{{customer.name}} — the print engine fills them at '
                          'transaction time.',
                          style: TextStyle(
                            color: AppColors.blueInk,
                            fontSize: 12.5,
                            height: 1.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SurfaceCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const FormFieldLabel('Template name', required: true),
                      TextFormField(
                        controller: _name,
                        onChanged: (_) => _markDirty(),
                        decoration: const InputDecoration(
                          hintText: 'e.g. Counter receipt',
                        ),
                      ),
                      const SizedBox(height: 12),
                      const FormFieldLabel('Paper size'),
                      DropdownButtonFormField<String>(
                        value: _paperSize,
                        items: <String>{..._paperSizes, _paperSize}
                            .map((size) => DropdownMenuItem<String>(
                                  value: size,
                                  child: Text(size),
                                ))
                            .toList(growable: false),
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() {
                            _paperSize = value;
                            _dirty = true;
                          });
                        },
                        decoration: const InputDecoration(),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.slateTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: SwitchListTile.adaptive(
                          value: _isDefault,
                          onChanged: (value) => setState(() {
                            _isDefault = value;
                            _dirty = true;
                          }),
                          title: const Text(
                            'Default for this document type',
                            style: TextStyle(fontSize: 13.5),
                          ),
                          subtitle: Text(
                            'Only one $kindLabel is used automatically.',
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 11.5,
                            ),
                          ),
                          dense: true,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 14),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SectionHeader(
                  title: 'Blocks',
                  subtitle:
                      '${_blocks.length} block${_blocks.length == 1 ? '' : 's'} '
                      'in this template.',
                  trailing: FilledButton.tonalIcon(
                    onPressed: _addBlock,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add block'),
                  ),
                ),
                const SizedBox(height: 12),
                if (_blocks.isEmpty)
                  const EmptyState(
                    icon: Icons.view_quilt_outlined,
                    title: 'No blocks yet',
                    message:
                        'Add a header, an items table, totals and a footer — '
                        'the document is composed right here.',
                  )
                else
                  for (var index = 0; index < _blocks.length; index++) ...[
                    _BlockCard(
                      block: _blocks[index],
                      index: index,
                      isFirst: index == 0,
                      onEdit: () => _editBlock(index),
                      onMoveUp: index == 0
                          ? null
                          : () {
                              setState(() {
                                final block = _blocks.removeAt(index);
                                _blocks.insert(index - 1, block);
                                _dirty = true;
                              });
                            },
                      onMoveDown: index == _blocks.length - 1
                          ? null
                          : () {
                              setState(() {
                                final block = _blocks.removeAt(index);
                                _blocks.insert(index + 1, block);
                                _dirty = true;
                              });
                            },
                      onDelete: () => _deleteBlock(index),
                    ),
                    if (index != _blocks.length - 1)
                      const SizedBox(height: 9),
                  ],
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Save template'),
                ),
                if (_dirty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Unsaved changes',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.amberInk,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _markDirty() {
    if (_dirty) return;
    setState(() => _dirty = true);
  }

  Future<void> _preview() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TemplatePreviewScreen(
          templateName: _name.text.trim().isEmpty
              ? templateKindLabel(widget.template.kind)
              : _name.text.trim(),
          kind: widget.template.kind,
          paperSize: _paperSize,
          blocks: _blocks
              .map((block) => Map<String, dynamic>.from(block))
              .toList(growable: false),
        ),
      ),
    );
  }

  Future<void> _addBlock() async {
    final type = await showDialog<String>(
      context: context,
      builder: (context) => const _BlockTypeDialog(),
    );
    if (type == null || !mounted) return;
    final block = _defaultBlock(type);
    final edited = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _BlockDialog(type: type, block: block),
    );
    if (!mounted) return;
    setState(() {
      _blocks.add(edited ?? block);
      _dirty = true;
    });
  }

  Future<void> _editBlock(int index) async {
    final block = _blocks[index];
    final type = block['type']?.toString() ?? 'text';
    final edited = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _BlockDialog(type: type, block: block),
    );
    if (edited == null || !mounted) return;
    setState(() {
      _blocks[index] = edited;
      _dirty = true;
    });
  }

  Future<void> _deleteBlock(int index) async {
    final confirmed = await confirmAction(
      context,
      title: 'Remove this block?',
      message:
          'The rest of the template stays untouched. Save to apply the change.',
      confirmLabel: 'Remove',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _blocks.removeAt(index);
      _dirty = true;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showToast(context, 'Give the template a name.', tone: StatusTone.red);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(databaseProvider).metaDao.saveTemplate(
            id: widget.template.id,
            tenantId: widget.template.tenantId,
            kind: widget.template.kind,
            name: name,
            paperSize: _paperSize,
            layout: <String, dynamic>{'blocks': _blocks},
            isDefault: _isDefault,
          );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _dirty = false;
      });
      showToast(context, 'Template saved.', tone: StatusTone.green);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(
        context,
        error
            .toString()
            .replaceFirst('Bad state: ', '')
            .replaceFirst('Invalid argument(s): ', ''),
        tone: StatusTone.red,
      );
    }
  }

  static List<Map<String, dynamic>> _decodeBlocks(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['blocks'] is List) {
        return (decoded['blocks'] as List)
            .whereType<Map>()
            .map((block) => Map<String, dynamic>.from(block))
            .toList();
      }
    } on FormatException {
      return <Map<String, dynamic>>[];
    }
    return <Map<String, dynamic>>[];
  }

  static Map<String, dynamic> _defaultBlock(String type) {
    switch (type) {
      case 'header':
        return <String, dynamic>{
          'type': type,
          'text': '{{tenant.name}}',
          'subtitle': '{{branch.name}}',
        };
      case 'heading':
        return <String, dynamic>{'type': type, 'text': '{{document.title}}'};
      case 'text':
        return <String, dynamic>{'type': type, 'text': 'Your text here'};
      case 'meta_row':
        return <String, dynamic>{
          'type': type,
          'label': 'Reference',
          'value': '{{order.number}}',
        };
      case 'qr':
        return <String, dynamic>{
          'type': type,
          'value': '{{efris.qr_code}}',
          'caption': 'Scan to verify',
        };
      case 'barcode':
        return <String, dynamic>{
          'type': type,
          'value': '{{product.barcode}}',
        };
      case 'footer':
        return <String, dynamic>{
          'type': type,
          'text': 'Thank you for your business',
        };
      default:
        return <String, dynamic>{'type': type};
    }
  }
}

class _BlockCard extends StatelessWidget {
  const _BlockCard({
    required this.block,
    required this.index,
    required this.isFirst,
    required this.onEdit,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onDelete,
  });

  final Map<String, dynamic> block;
  final int index;
  final bool isFirst;
  final VoidCallback onEdit;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final type = block['type']?.toString() ?? 'text';
    final summary = _summary(block);
    return SurfaceCard(
      onTap: onEdit,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          IconBadge(icon: _blockIcon(type), size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${index + 1}. ${_blockLabel(type)}',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (isFirst) ...[
                      const SizedBox(width: 7),
                      const StatusPill(label: 'First'),
                    ],
                  ],
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Move up',
            onPressed: onMoveUp,
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.arrow_upward,
              size: 16,
              color: onMoveUp == null ? AppColors.border : AppColors.inkSoft,
            ),
          ),
          IconButton(
            tooltip: 'Move down',
            onPressed: onMoveDown,
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.arrow_downward,
              size: 16,
              color: onMoveDown == null ? AppColors.border : AppColors.inkSoft,
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: onDelete,
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.delete_outline,
              size: 18,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }

  static String _summary(Map<String, dynamic> block) {
    for (final key in const ['text', 'label', 'value', 'caption']) {
      final value = block[key]?.toString().trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return '';
  }
}

class _BlockTypeDialog extends StatelessWidget {
  const _BlockTypeDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Add a block',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Flexible(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    children: [
                      for (final type in kBlockTypes)
                        SizedBox(
                          width: 160,
                          child: SurfaceCard(
                            padding: const EdgeInsets.all(12),
                            onTap: () => Navigator.of(context).pop(type),
                            child: Row(
                              children: [
                                Icon(_blockIcon(type),
                                    size: 20, color: AppColors.inkSoft),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    _blockLabel(type),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlockDialog extends StatefulWidget {
  const _BlockDialog({required this.type, required this.block});

  final String type;
  final Map<String, dynamic> block;

  @override
  State<_BlockDialog> createState() => _BlockDialogState();
}

class _BlockDialogState extends State<_BlockDialog> {
  late final Map<String, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = <String, TextEditingController>{
      for (final field in _fieldsFor(widget.type))
        field.$1: TextEditingController(
          text: widget.block[field.$1]?.toString() ?? '',
        ),
    };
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
    final fields = _fieldsFor(widget.type);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 500,
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Edit ${_blockLabel(widget.type).toLowerCase()} block',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (fields.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.slateTint,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'This block renders from live transaction data and '
                            'needs no settings.',
                            style: TextStyle(
                              color: AppColors.inkSoft,
                              fontSize: 12.5,
                              height: 1.45,
                            ),
                          ),
                        )
                      else
                        for (var index = 0; index < fields.length; index++) ...[
                          FormFieldLabel(fields[index].$2),
                          TextFormField(
                            controller: _controllers[fields[index].$1],
                            maxLines: fields[index].$3,
                            minLines: fields[index].$3 > 1 ? 2 : 1,
                            decoration: InputDecoration(
                              hintText: fields[index].$4,
                            ),
                          ),
                          if (index != fields.length - 1)
                            const SizedBox(height: 12),
                        ],
                      const SizedBox(height: 12),
                      const Text(
                        'Tokens such as {{tenant.name}}, {{order.number}} and '
                        '{{customer.name}} are filled automatically.',
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 11.5,
                          height: 1.45,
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
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        final updated = Map<String, dynamic>.from(widget.block);
                        _controllers.forEach((key, controller) {
                          updated[key] = controller.text.trim();
                        });
                        Navigator.of(context).pop(updated);
                      },
                      child: const Text('Done'),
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

  static List<(String, String, int, String)> _fieldsFor(String type) {
    switch (type) {
      case 'header':
        return [
          ('text', 'Title', 1, '{{tenant.name}}'),
          ('subtitle', 'Subtitle', 1, '{{branch.name}}'),
        ];
      case 'heading':
        return [('text', 'Heading', 1, '{{document.title}}')];
      case 'text':
        return [('text', 'Text', 3, 'Write anything')];
      case 'meta_row':
        return [
          ('label', 'Label', 1, 'Reference'),
          ('value', 'Value', 1, '{{order.number}}'),
        ];
      case 'qr':
        return [
          ('value', 'Value', 1, '{{efris.qr_code}}'),
          ('caption', 'Caption', 1, 'Scan to verify'),
        ];
      case 'barcode':
        return [('value', 'Value', 1, '{{product.barcode}}')];
      case 'footer':
        return [('text', 'Footer text', 2, 'Thank you for your business')];
      default:
        return const [];
    }
  }
}

const List<String> kBlockTypes = <String>[
  'header',
  'heading',
  'text',
  'meta_row',
  'divider',
  'spacer',
  'items_table',
  'totals',
  'payments',
  'qr',
  'barcode',
  'footer',
];

String _blockLabel(String type) {
  switch (type) {
    case 'meta_row':
      return 'Meta row';
    case 'items_table':
      return 'Items table';
    case 'qr':
      return 'QR code';
    default:
      return '${type[0].toUpperCase()}${type.substring(1)}';
  }
}

IconData _blockIcon(String type) {
  switch (type) {
    case 'header':
      return Icons.title_outlined;
    case 'heading':
      return Icons.short_text_outlined;
    case 'text':
      return Icons.notes_outlined;
    case 'meta_row':
      return Icons.table_rows_outlined;
    case 'divider':
      return Icons.horizontal_rule_outlined;
    case 'spacer':
      return Icons.space_bar_outlined;
    case 'items_table':
      return Icons.receipt_long_outlined;
    case 'totals':
      return Icons.calculate_outlined;
    case 'payments':
      return Icons.payments_outlined;
    case 'qr':
      return Icons.qr_code_2_outlined;
    case 'barcode':
      return Icons.view_week_outlined;
    case 'footer':
      return Icons.vertical_align_bottom_outlined;
    default:
      return Icons.article_outlined;
  }
}
