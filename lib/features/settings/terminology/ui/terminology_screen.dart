import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/db/seed/blueprint_seeder.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../shared/ui/widgets.dart';

class TerminologyScreen extends ConsumerWidget {
  const TerminologyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final termsAsync = ref.watch(terminologyProvider);
    final tenant = ref.watch(currentTenantProvider).valueOrNull;

    return SettingsScaffold(
      title: 'Vocabulary',
      subtitle: 'Every noun, in your words.',
      actions: [
        IconButton(
          tooltip: 'Restore industry defaults',
          onPressed: tenant == null
              ? null
              : () => _resetDefaults(context, ref, tenant),
          icon: const Icon(Icons.restart_alt_outlined),
        ),
        const SizedBox(width: 8),
      ],
      child: termsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Vocabulary could not be loaded.'),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(terminologyProvider),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        data: (terms) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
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
                  Icon(Icons.auto_awesome_outlined,
                      size: 18, color: AppColors.blueInk),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'A pharmacy calls them Medicines. An electronics shop calls '
                      'them Items. Rename a term here and every screen, receipt '
                      'and report follows immediately.',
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
            for (var index = 0; index < terms.length; index++) ...[
              _TermCard(
                term: terms[index],
                onTap: () => _edit(context, ref, terms[index]),
              ),
              if (index != terms.length - 1) const SizedBox(height: 9),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    TerminologyOverride term,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _TermDialog(term: term),
    );
    if (saved == true && context.mounted) {
      showToast(context, 'Vocabulary updated.', tone: StatusTone.green);
    }
  }

  Future<void> _resetDefaults(
    BuildContext context,
    WidgetRef ref,
    Tenant tenant,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: 'Restore industry defaults?',
      message:
          'This replaces your current labels with the defaults for your '
          'business type. You can rename them again afterwards.',
      confirmLabel: 'Restore',
      destructive: false,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final catalog = ref.read(blueprintCatalogProvider);
      final definition = catalog.resolve(tenant.category);
      await BlueprintSeeder(ref.read(databaseProvider)).resetTerminology(
        tenantId: tenant.id,
        definition: definition,
      );
      if (!context.mounted) return;
      showToast(context, 'Vocabulary restored.', tone: StatusTone.green);
    } on FormatException {
      if (!context.mounted) return;
      showToast(context, 'This business type has no saved defaults.',
          tone: StatusTone.red);
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, 'The vocabulary could not be restored.',
          tone: StatusTone.red);
    }
  }
}

class _TermCard extends StatelessWidget {
  const _TermCard({required this.term, required this.onTap});

  final TerminologyOverride term;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          const IconBadge(icon: Icons.translate_outlined, size: 42),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  term.plural,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${term.singular}  ·  ${term.termKey}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.edit_outlined,
            size: 18,
            color: AppColors.muted,
          ),
        ],
      ),
    );
  }
}

class _TermDialog extends ConsumerStatefulWidget {
  const _TermDialog({required this.term});

  final TerminologyOverride term;

  @override
  ConsumerState<_TermDialog> createState() => _TermDialogState();
}

class _TermDialogState extends ConsumerState<_TermDialog> {
  late final TextEditingController _singular;
  late final TextEditingController _plural;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _singular = TextEditingController(text: widget.term.singular);
    _plural = TextEditingController(text: widget.term.plural);
  }

  @override
  void dispose() {
    _singular.dispose();
    _plural.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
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
                      'Rename “${widget.term.termKey}”',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 6),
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
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const FormFieldLabel('Singular', required: true),
              TextFormField(
                controller: _singular,
                decoration: const InputDecoration(hintText: 'e.g. Medicine'),
              ),
              const SizedBox(height: 12),
              const FormFieldLabel('Plural', required: true),
              TextFormField(
                controller: _plural,
                decoration: const InputDecoration(hintText: 'e.g. Medicines'),
              ),
              const SizedBox(height: 18),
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
                          : const Text('Save'),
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
    final singular = _singular.text.trim();
    final plural = _plural.text.trim();
    if (singular.isEmpty || plural.isEmpty) {
      setState(() => _error = 'Both labels are required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(databaseProvider).metaDao.updateTerminology(
            id: widget.term.id,
            singular: singular,
            plural: plural,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'The term could not be saved.';
      });
    }
  }
}
