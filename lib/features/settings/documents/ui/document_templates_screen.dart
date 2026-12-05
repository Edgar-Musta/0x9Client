import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/blueprints/blueprint_models.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../shared/ui/category_visuals.dart';
import '../../../../shared/ui/widgets.dart';
import 'template_editor_screen.dart';
import 'template_preview.dart';

class DocumentTemplatesScreen extends ConsumerWidget {
  const DocumentTemplatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templatesAsync = ref.watch(documentTemplatesProvider);
    final tenant = ref.watch(currentTenantProvider).valueOrNull;

    return SettingsScaffold(
      title: 'Documents',
      subtitle: 'Receipts, invoices and labels, composed from blocks.',
      floatingActionButton: tenant == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _create(context, ref, tenant),
              icon: const Icon(Icons.add),
              label: const Text('New template'),
            ),
      child: templatesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Templates could not be loaded.'),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(documentTemplatesProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (templates) {
          final grouped = <String, List<DocumentTemplate>>{};
          for (final template in templates) {
            grouped.putIfAbsent(template.kind, () => []).add(template);
          }
          final kinds = <String>[
            ...kTemplateKinds.where(grouped.containsKey),
            ...grouped.keys.where((kind) => !kTemplateKinds.contains(kind)),
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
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
                    Icon(Icons.description_outlined,
                        size: 18, color: AppColors.blueInk),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Each document type has one default template and any '
                        'number of alternatives. Tap a template to rearrange '
                        'its blocks; the print engine follows your order.',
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
              const SizedBox(height: 18),
              if (templates.isEmpty)
                const EmptyState(
                  icon: Icons.description_outlined,
                  title: 'No templates yet',
                  message:
                      'Create a receipt, invoice or label and compose it from '
                      'blocks.',
                )
              else
                for (var index = 0; index < kinds.length; index++) ...[
                  SectionHeader(
                    title: templateKindLabel(kinds[index]),
                    subtitle:
                        '${grouped[kinds[index]]!.length} variant${grouped[kinds[index]]!.length == 1 ? '' : 's'}',
                  ),
                  const SizedBox(height: 10),
                  for (var i = 0; i < grouped[kinds[index]]!.length; i++) ...[
                    _TemplateCard(
                      template: grouped[kinds[index]]![i],
                      onTap: () => _edit(
                        context,
                        grouped[kinds[index]]![i],
                      ),
                      onPreview: () => _preview(
                        context,
                        grouped[kinds[index]]![i],
                      ),
                      onSetDefault: grouped[kinds[index]]![i].isDefault
                          ? null
                          : () => _setDefault(
                                context,
                                ref,
                                grouped[kinds[index]]![i],
                              ),
                      onDelete: grouped[kinds[index]]![i].isDefault
                          ? null
                          : () => _delete(
                                context,
                                ref,
                                grouped[kinds[index]]![i],
                              ),
                    ),
                    if (i != grouped[kinds[index]]!.length - 1)
                      const SizedBox(height: 8),
                  ],
                  if (index != kinds.length - 1) const SizedBox(height: 20),
                ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _create(
    BuildContext context,
    WidgetRef ref,
    Tenant tenant,
  ) async {
    final draft = await showDialog<_TemplateDraft>(
      context: context,
      builder: (context) => const _NewTemplateDialog(),
    );
    if (draft == null || !context.mounted) return;

    Map<String, dynamic> layout = <String, dynamic>{
      'blocks': <Map<String, dynamic>>[],
    };
    var paperSize = _defaultPaperSize(draft.kind);
    try {
      final definition = ref.read(blueprintCatalogProvider).resolve(tenant.category);
      BlueprintTemplate? source;
      for (final template in definition.templates) {
        if (template.kind != draft.kind) continue;
        if (source == null || template.isDefault) source = template;
        if (template.isDefault) break;
      }
      if (source != null) {
        layout = _deepCopy(source.layout);
        paperSize = source.paperSize;
      }
    } on FormatException {
      // An empty block list is still a valid starting point.
    }

    try {
      final dao = ref.read(databaseProvider).metaDao;
      final id = await dao.saveTemplate(
        tenantId: tenant.id,
        kind: draft.kind,
        name: draft.name,
        paperSize: paperSize,
        layout: layout,
        isDefault: false,
      );
      final created = await dao.getTemplate(id);
      if (!context.mounted || created == null) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TemplateEditorScreen(template: created),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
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

  Future<void> _edit(BuildContext context, DocumentTemplate template) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TemplateEditorScreen(template: template),
      ),
    );
  }

  Future<void> _preview(
    BuildContext context,
    DocumentTemplate template,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TemplatePreviewScreen(
          templateName: template.name,
          kind: template.kind,
          paperSize: template.paperSize,
          blocks: decodeTemplateBlocks(template.layout),
        ),
      ),
    );
  }

  Future<void> _setDefault(
    BuildContext context,
    WidgetRef ref,
    DocumentTemplate template,
  ) async {
    try {
      await ref.read(databaseProvider).metaDao.setDefaultTemplate(template.id);
      if (!context.mounted) return;
      showToast(
        context,
        '${template.name} is now the default ${templateKindLabel(template.kind).toLowerCase()}.',
        tone: StatusTone.green,
      );
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, 'The default could not be changed.',
          tone: StatusTone.red);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    DocumentTemplate template,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete “${template.name}”?',
      message:
          'Documents already printed keep their own copy. The template will '
          'no longer be available for new prints.',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(databaseProvider).metaDao.deleteTemplate(template.id);
      if (!context.mounted) return;
      showToast(context, 'Template deleted.', tone: StatusTone.green);
    } catch (error) {
      if (!context.mounted) return;
      showToast(
        context,
        error.toString().replaceFirst('Bad state: ', ''),
        tone: StatusTone.red,
      );
    }
  }

  static String _defaultPaperSize(String kind) {
    switch (kind) {
      case 'receipt_58':
        return '58mm';
      case 'receipt_80':
      case 'kitchen_ticket':
        return '80mm';
      case 'barcode_label':
        return 'label';
      default:
        return 'A4';
    }
  }
}

List<Map<String, dynamic>> decodeTemplateBlocks(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['blocks'] is List) {
      return (decoded['blocks'] as List)
          .whereType<Map>()
          .map((block) => Map<String, dynamic>.from(block))
          .toList(growable: false);
    }
  } on FormatException {
    return const <Map<String, dynamic>>[];
  }
  return const <Map<String, dynamic>>[];
}

Map<String, dynamic> _deepCopy(Map<String, dynamic> source) {
  return jsonDecode(jsonEncode(source)) as Map<String, dynamic>;
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.template,
    required this.onTap,
    required this.onPreview,
    required this.onSetDefault,
    required this.onDelete,
  });

  final DocumentTemplate template;
  final VoidCallback onTap;
  final VoidCallback onPreview;
  final VoidCallback? onSetDefault;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final blocks = decodeTemplateBlocks(template.layout);
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          IconBadge(icon: templateKindIcon(template.kind), size: 42),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 7,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      template.name,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (template.isDefault)
                      const StatusPill(
                        label: 'Default',
                        tone: StatusTone.green,
                        icon: Icons.check,
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${template.paperSize}  ·  ${blocks.length} block${blocks.length == 1 ? '' : 's'}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Template actions',
            icon: const Icon(Icons.more_horiz, color: AppColors.muted),
            onSelected: (value) {
              switch (value) {
                case 'preview':
                  onPreview();
                  break;
                case 'default':
                  onSetDefault?.call();
                  break;
                case 'delete':
                  onDelete?.call();
                  break;
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem<String>(
                value: 'preview',
                child: Text('Preview'),
              ),
              if (onSetDefault != null)
                const PopupMenuItem<String>(
                  value: 'default',
                  child: Text('Make default'),
                ),
              if (onDelete != null)
                const PopupMenuItem<String>(
                  value: 'delete',
                  child: Text('Delete'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NewTemplateDialog extends StatefulWidget {
  const _NewTemplateDialog();

  @override
  State<_NewTemplateDialog> createState() => _NewTemplateDialogState();
}

class _NewTemplateDialogState extends State<_NewTemplateDialog> {
  late final TextEditingController _name;
  late String _kind;
  bool _nameTouched = false;

  @override
  void initState() {
    super.initState();
    _kind = kTemplateKinds.first;
    _name = TextEditingController(text: _suggestedName(_kind));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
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
                  const Expanded(
                    child: Text(
                      'New template',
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
              const SizedBox(height: 6),
              const FormFieldLabel('Document type'),
              DropdownButtonFormField<String>(
                value: _kind,
                items: kTemplateKinds
                    .map((kind) => DropdownMenuItem<String>(
                          value: kind,
                          child: Text(templateKindLabel(kind)),
                        ))
                    .toList(growable: false),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _kind = value;
                    if (!_nameTouched) _name.text = _suggestedName(value);
                  });
                },
                decoration: const InputDecoration(),
              ),
              const SizedBox(height: 12),
              const FormFieldLabel('Template name', required: true),
              TextFormField(
                controller: _name,
                onChanged: (_) => _nameTouched = true,
                decoration: const InputDecoration(hintText: 'Template name'),
              ),
              const SizedBox(height: 8),
              const Text(
                'The new template starts from the industry default for this '
                'document type, then belongs entirely to you.',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 11.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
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
                        final name = _name.text.trim();
                        if (name.isEmpty) return;
                        Navigator.of(context).pop(
                          _TemplateDraft(kind: _kind, name: name),
                        );
                      },
                      child: const Text('Create'),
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

  static String _suggestedName(String kind) =>
      '${templateKindLabel(kind)} copy';
}

class _TemplateDraft {
  const _TemplateDraft({required this.kind, required this.name});

  final String kind;
  final String name;
}
