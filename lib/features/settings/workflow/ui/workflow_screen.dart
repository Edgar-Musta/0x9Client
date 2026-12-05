import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/blueprints/blueprint_models.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/text/humanize.dart';
import '../../../../shared/ui/widgets.dart';

class WorkflowScreen extends ConsumerWidget {
  const WorkflowScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stagesAsync = ref.watch(workflowStagesProvider);
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    final orderPlural = ref.watch(termPluralProvider('order'));

    return SettingsScaffold(
      title: '$orderPlural pipeline',
      subtitle: 'Stages, automatic triggers and manager gates.',
      floatingActionButton: tenant == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openEditor(context, ref, tenant),
              icon: const Icon(Icons.add),
              label: const Text('Add stage'),
            ),
      child: stagesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('The pipeline could not be loaded.'),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(workflowStagesProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (stages) => ListView(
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
                  Icon(Icons.account_tree_outlined,
                      size: 18, color: AppColors.blueInk),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'The pipeline is data, not code. Reorder stages, choose '
                      'what each one triggers, and keep exactly one start stage '
                      'and one paid stage.',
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
            if (stages.isEmpty)
              const EmptyState(
                icon: Icons.account_tree_outlined,
                title: 'No stages yet',
                message: 'Add the first stage to start the journey.',
              )
            else
              for (var index = 0; index < stages.length; index++) ...[
                _StageCard(
                  stage: stages[index],
                  index: index,
                  isLast: index == stages.length - 1,
                  onEdit: tenant == null
                      ? null
                      : () => _openEditor(context, ref, tenant,
                          existing: stages[index]),
                  onDelete: () => _delete(context, ref, stages[index]),
                  onMoveUp: index == 0
                      ? null
                      : () => _move(context, ref, stages[index], -1),
                  onMoveDown: index == stages.length - 1
                      ? null
                      : () => _move(context, ref, stages[index], 1),
                ),
                if (index != stages.length - 1) const SizedBox(height: 9),
              ],
          ],
        ),
      ),
    );
  }

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref,
    Tenant tenant, {
    WorkflowStage? existing,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _StageDialog(
        tenantId: tenant.id,
        existing: existing,
      ),
    );
    if (saved == true && context.mounted) {
      showToast(context, 'Stage saved.', tone: StatusTone.green);
    }
  }

  Future<void> _move(
    BuildContext context,
    WidgetRef ref,
    WorkflowStage stage,
    int direction,
  ) async {
    try {
      await ref
          .read(databaseProvider)
          .metaDao
          .moveStage(id: stage.id, direction: direction);
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, _friendly(error), tone: StatusTone.red);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    WorkflowStage stage,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete “${stage.name}”?',
      message:
          'Orders already in this stage keep their history. New orders will '
          'not pass through it.',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(databaseProvider).metaDao.deleteStage(stage.id);
      if (!context.mounted) return;
      showToast(context, 'Stage deleted.', tone: StatusTone.green);
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, _friendly(error), tone: StatusTone.red);
    }
  }

  static String _friendly(Object error) {
    final message = error.toString().replaceFirst('Bad state: ', '');
    return message.isEmpty ? 'The pipeline could not be updated.' : message;
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.stage,
    required this.index,
    required this.isLast,
    required this.onEdit,
    required this.onDelete,
    required this.onMoveUp,
    required this.onMoveDown,
  });

  final WorkflowStage stage;
  final int index;
  final bool isLast;
  final VoidCallback? onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final triggers = _decodeTriggers(stage.triggers)
        .entries
        .where((entry) =>
            entry.value && entry.key != 'is_terminal_paid_stage')
        .map((entry) => entry.key)
        .toList(growable: false);
    final tone = toneForStageColor(stage.color);
    final colors = ToneColors.of(tone);

    return SurfaceCard(
      onTap: onEdit,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.background,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!isLast)
                Container(
                  width: 2,
                  height: 24,
                  margin: const EdgeInsets.only(top: 6),
                  color: AppColors.border,
                ),
            ],
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      stage.name,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (stage.isInitial)
                      const StatusPill(
                        label: 'Start',
                        tone: StatusTone.green,
                        icon: Icons.play_arrow_rounded,
                      ),
                    if (stage.isTerminalPaid)
                      const StatusPill(
                        label: 'Paid',
                        tone: StatusTone.green,
                        icon: Icons.check,
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'key: ${stage.stageKey}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12,
                  ),
                ),
                if (triggers.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final trigger in triggers)
                        StatusPill(
                          label: _triggerLabel(trigger),
                          tone: StatusTone.neutral,
                          icon: Icons.bolt_outlined,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Column(
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Move up',
                    onPressed: onMoveUp,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.arrow_upward,
                      size: 17,
                      color:
                          onMoveUp == null ? AppColors.border : AppColors.inkSoft,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Move down',
                    onPressed: onMoveDown,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.arrow_downward,
                      size: 17,
                      color:
                          onMoveDown == null ? AppColors.border : AppColors.inkSoft,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Edit',
                    onPressed: onEdit,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Delete',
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
            ],
          ),
        ],
      ),
    );
  }

  static Map<String, bool> _decodeTriggers(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return <String, bool>{
          for (final entry in decoded.entries) entry.key.toString(): entry.value == true,
        };
      }
    } on FormatException {
      return const <String, bool>{};
    }
    return const <String, bool>{};
  }
}

String _triggerLabel(String key) {
  switch (key) {
    case 'deduct_stock_on_enter':
      return 'Deduct stock';
    case 'print_ticket_on_enter':
      return 'Print ticket';
    case 'require_manager_pin':
      return 'Manager PIN';
    case 'notify_kitchen':
      return 'Notify kitchen';
    case 'allow_editing':
      return 'Editable';
    case 'is_terminal':
      return 'Ends journey';
    default:
      return humanizeToken(key);
  }
}

String _triggerDescription(String key) {
  switch (key) {
    case 'deduct_stock_on_enter':
      return 'Reduce stock quantities when an order enters this stage.';
    case 'print_ticket_on_enter':
      return 'Send the configured document to the printer on entry.';
    case 'require_manager_pin':
      return 'Ask a manager to authorise the move with their PIN.';
    case 'notify_kitchen':
      return 'Alert the preparation team or kitchen display.';
    case 'allow_editing':
      return 'Allow the order to be edited while it sits here.';
    case 'is_terminal':
      return 'Mark this stage as the end of the order journey.';
    default:
      return '';
  }
}

class _StageDialog extends ConsumerStatefulWidget {
  const _StageDialog({required this.tenantId, this.existing});

  final String tenantId;
  final WorkflowStage? existing;

  @override
  ConsumerState<_StageDialog> createState() => _StageDialogState();
}

class _StageDialogState extends ConsumerState<_StageDialog> {
  late final TextEditingController _name;
  late final TextEditingController _key;
  late String _color;
  late bool _isInitial;
  late bool _isTerminalPaid;
  late Map<String, bool> _triggers;
  bool _keyTouched = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _key = TextEditingController(text: existing?.stageKey ?? '');
    _color = existing?.color ?? 'slate';
    _isInitial = existing?.isInitial ?? false;
    _isTerminalPaid = existing?.isTerminalPaid ?? false;
    _triggers = <String, bool>{};
    for (final key in kStageTriggerKeys) {
      _triggers[key] = false;
    }
    if (existing != null) {
      try {
        final decoded = jsonDecode(existing.triggers);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            _triggers[key.toString()] = value == true;
          });
        }
      } on FormatException {
        // Keep the defaults.
      }
    }
    _keyTouched = existing != null;
  }

  @override
  void dispose() {
    _name.dispose();
    _key.dispose();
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
          maxWidth: 560,
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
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
                      editing ? 'Edit stage' : 'Add stage',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(false),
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
                        Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: AppColors.redTint,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              color: AppColors.redInk,
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      const FormFieldLabel('Stage name', required: true),
                      TextFormField(
                        controller: _name,
                        onChanged: (value) {
                          if (!_keyTouched) _key.text = _slug(value);
                        },
                        decoration: const InputDecoration(
                          hintText: 'e.g. Awaiting payment',
                        ),
                      ),
                      const SizedBox(height: 12),
                      const FormFieldLabel('Key', required: true),
                      TextFormField(
                        controller: _key,
                        readOnly: editing,
                        onChanged: (_) => _keyTouched = true,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'awaiting_payment',
                          helperText: 'A stable identifier used in data and triggers.',
                        ),
                      ),
                      const SizedBox(height: 14),
                      const FormFieldLabel('Colour'),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final color in kStageColors)
                            _ColorChoice(
                              color: color,
                              selected: _color == color,
                              onTap: () => setState(() => _color = color),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.slateTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            SwitchListTile.adaptive(
                              value: _isInitial,
                              onChanged: (value) =>
                                  setState(() => _isInitial = value),
                              title: const Text(
                                'Starting stage',
                                style: TextStyle(fontSize: 13.5),
                              ),
                              subtitle: const Text(
                                'New orders begin here. Choosing this replaces the current start.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.muted,
                                ),
                              ),
                              dense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            const Divider(height: 1, indent: 14, endIndent: 14),
                            SwitchListTile.adaptive(
                              value: _isTerminalPaid,
                              onChanged: (value) =>
                                  setState(() => _isTerminalPaid = value),
                              title: const Text(
                                'Paid stage',
                                style: TextStyle(fontSize: 13.5),
                              ),
                              subtitle: const Text(
                                'The order is settled here. Exactly one stage holds this flag.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.muted,
                                ),
                              ),
                              dense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const FormFieldLabel('Automatic triggers'),
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.slateTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            for (final trigger in kStageTriggerKeys
                                .where((key) => key != 'is_terminal_paid_stage'))
                              Column(
                                children: [
                                  SwitchListTile.adaptive(
                                    value: _triggers[trigger] ?? false,
                                    onChanged: (value) => setState(
                                      () => _triggers[trigger] = value,
                                    ),
                                    title: Text(
                                      _triggerLabel(trigger),
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    subtitle: Text(
                                      _triggerDescription(trigger),
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                    dense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                  ),
                                  if (trigger != kStageTriggerKeys.last)
                                    const Divider(
                                      height: 1,
                                      indent: 14,
                                      endIndent: 14,
                                    ),
                                ],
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
                          : Text(editing ? 'Save changes' : 'Add stage'),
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
    final name = _name.text.trim();
    final key = _key.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the stage a name.');
      return;
    }
    if (!RegExp(r'^[a-z][a-z0-9_]{1,63}$').hasMatch(key)) {
      setState(() => _error =
          'The key must start with a letter and use lowercase letters, numbers or underscores.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(databaseProvider).metaDao.saveStage(
            id: widget.existing?.id,
            tenantId: widget.tenantId,
            stageKey: key,
            name: name,
            color: _color,
            triggers: <String, dynamic>{
              for (final entry in _triggers.entries)
                if (entry.value) entry.key: true,
            },
            isInitial: _isInitial,
            isTerminalPaid: _isTerminalPaid,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error
            .toString()
            .replaceFirst('Bad state: ', '')
            .replaceFirst('Invalid argument(s): ', '');
      });
    }
  }

  static String _slug(String value) {
    var key = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (key.isEmpty) return 'stage';
    if (!RegExp(r'^[a-z]').hasMatch(key)) key = 's_$key';
    if (key.length < 2) key = '${key}_1';
    if (key.length > 64) key = key.substring(0, 64);
    return key;
  }
}

class _ColorChoice extends StatelessWidget {
  const _ColorChoice({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = ToneColors.of(toneForStageColor(color));
    final dot = switch (color) {
      'green' => AppColors.green,
      'red' => AppColors.red,
      'amber' => AppColors.amber,
      'blue' => AppColors.blue,
      'purple' => AppColors.purple,
      _ => AppColors.inkSoft,
    };
    return Tooltip(
      message: humanizeToken(color),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: tone.background,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? AppColors.ink : Colors.transparent,
              width: 2,
            ),
          ),
          alignment: Alignment.center,
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }
}
