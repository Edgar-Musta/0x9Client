import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/blueprints/blueprint_models.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../shared/ui/category_visuals.dart';
import '../../../../shared/ui/widgets.dart';

enum _PricingSection { payments, tiers, taxes }

class PaymentsPricingScreen extends ConsumerStatefulWidget {
  const PaymentsPricingScreen({super.key});

  @override
  ConsumerState<PaymentsPricingScreen> createState() =>
      _PaymentsPricingScreenState();
}

class _PaymentsPricingScreenState extends ConsumerState<PaymentsPricingScreen> {
  _PricingSection _section = _PricingSection.payments;

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    final accounts = ref.watch(ledgerAccountsProvider).valueOrNull ??
        const <LedgerAccount>[];
    final payments = ref.watch(paymentMethodsProvider).valueOrNull ??
        const <PaymentMethod>[];
    final tiers =
        ref.watch(priceTiersProvider).valueOrNull ?? const <PriceTier>[];
    final taxes = ref.watch(taxRulesProvider).valueOrNull ?? const <TaxRule>[];

    final tierPlural = ref.watch(termPluralProvider('price_tier')).toLowerCase();
    final paymentPlural = ref.watch(termPluralProvider('payment')).toLowerCase();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Payments & pricing'),
            const SizedBox(3),
            Text(
              '${paymentPlural[0].toUpperCase()}${paymentPlural.substring(1)}, '
              '$tierPlural and tax treatments.',
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 12.5,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: tenant == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _add(context, tenant, payments.length),
              icon: const Icon(Icons.add),
              label: Text(
                switch (_section) {
                  _PricingSection.payments => 'Add tender',
                  _PricingSection.tiers => 'Add tier',
                  _PricingSection.taxes => 'Add tax rule',
                },
              ),
            ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 96),
              children: [
                SegmentedButton<_PricingSection>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment<_PricingSection>(
                      value: _PricingSection.payments,
                      icon: Icon(Icons.payments_outlined, size: 18),
                      label: Text('Payments'),
                    ),
                    ButtonSegment<_PricingSection>(
                      value: _PricingSection.tiers,
                      icon: Icon(Icons.sell_outlined, size: 18),
                      label: Text('Price tiers'),
                    ),
                    ButtonSegment<_PricingSection>(
                      value: _PricingSection.taxes,
                      icon: Icon(Icons.percent_outlined, size: 18),
                      label: Text('Taxes'),
                    ),
                  ],
                  selected: <_PricingSection>{_section},
                  onSelectionChanged: (selection) =>
                      setState(() => _section = selection.first),
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    textStyle: const WidgetStatePropertyAll(
                      TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: switch (_section) {
                    _PricingSection.payments => _PaymentSection(
                        key: const ValueKey('payments'),
                        payments: payments,
                        onEdit: (payment) =>
                            _editPayment(context, tenant, payment),
                        onDelete: (payment) =>
                            _deletePayment(context, payment),
                      ),
                    _PricingSection.tiers => _TierSection(
                        key: const ValueKey('tiers'),
                        tiers: tiers,
                        onEdit: (tier) => _editTier(context, tenant, tier),
                        onSetDefault: (tier) => _defaultTier(context, tier),
                        onDelete: (tier) => _deleteTier(context, tier),
                      ),
                    _PricingSection.taxes => _TaxSection(
                        key: const ValueKey('taxes'),
                        taxes: taxes,
                        onEdit: (tax) => _editTax(context, tenant, tax),
                        onSetDefault: (tax) => _defaultTax(context, tax),
                        onDelete: (tax) => _deleteTax(context, tax),
                      ),
                  },
                ),
                const SizedBox(height: 16),
                Text(
                  accounts.isEmpty
                      ? 'Ledger accounts are still loading — payment methods '
                          'map to them for automatic bookkeeping.'
                      : 'Every tender maps to one of ${accounts.length} ledger '
                          'accounts, so cash, mobile money and credit reconcile '
                          'themselves.',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _add(
    BuildContext context,
    Tenant tenant,
    int paymentCount,
  ) async {
    switch (_section) {
      case _PricingSection.payments:
        final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => _PaymentDialog(
            tenantId: tenant.id,
            nextSortOrder: paymentCount,
          ),
        );
        if (saved == true && context.mounted) {
          showToast(context, 'Payment method added.', tone: StatusTone.green);
        }
        break;
      case _PricingSection.tiers:
        final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => _TierDialog(tenantId: tenant.id),
        );
        if (saved == true && context.mounted) {
          showToast(context, 'Price tier added.', tone: StatusTone.green);
        }
        break;
      case _PricingSection.taxes:
        final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => _TaxDialog(tenantId: tenant.id),
        );
        if (saved == true && context.mounted) {
          showToast(context, 'Tax rule added.', tone: StatusTone.green);
        }
        break;
    }
  }

  Future<void> _editPayment(
    BuildContext context,
    Tenant? tenant,
    PaymentMethod payment,
  ) async {
    if (tenant == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _PaymentDialog(
        tenantId: tenant.id,
        existing: payment,
        nextSortOrder: payment.sortOrder,
      ),
    );
    if (saved == true && context.mounted) {
      showToast(context, 'Payment method saved.', tone: StatusTone.green);
    }
  }

  Future<void> _deletePayment(
    BuildContext context,
    PaymentMethod payment,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: 'Remove ${payment.name}?',
      message:
          'Past payments keep their ledger entries. This tender simply stops '
          'appearing at checkout.',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(databaseProvider).metaDao.deletePaymentMethod(payment.id);
      if (!context.mounted) return;
      showToast(context, 'Payment method removed.', tone: StatusTone.green);
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, _friendly(error), tone: StatusTone.red);
    }
  }

  Future<void> _editTier(
    BuildContext context,
    Tenant? tenant,
    PriceTier tier,
  ) async {
    if (tenant == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _TierDialog(
        tenantId: tenant.id,
        existing: tier,
      ),
    );
    if (saved == true && context.mounted) {
      showToast(context, 'Price tier saved.', tone: StatusTone.green);
    }
  }

  Future<void> _defaultTier(BuildContext context, PriceTier tier) async {
    try {
      await ref.read(databaseProvider).metaDao.savePriceTier(
            id: tier.id,
            tenantId: tier.tenantId,
            code: tier.code,
            name: tier.name,
            isDefault: true,
          );
      if (!context.mounted) return;
      showToast(context, '${tier.name} is now the default tier.',
          tone: StatusTone.green);
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, _friendly(error), tone: StatusTone.red);
    }
  }

  Future<void> _deleteTier(BuildContext context, PriceTier tier) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete the ${tier.name} tier?',
      message:
          'Products priced on this tier keep their last price; the tier stops '
          'being selectable.',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(databaseProvider).metaDao.deletePriceTier(tier.id);
      if (!context.mounted) return;
      showToast(context, 'Price tier deleted.', tone: StatusTone.green);
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, _friendly(error), tone: StatusTone.red);
    }
  }

  Future<void> _editTax(
    BuildContext context,
    Tenant? tenant,
    TaxRule tax,
  ) async {
    if (tenant == null) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _TaxDialog(tenantId: tenant.id, existing: tax),
    );
    if (saved == true && context.mounted) {
      showToast(context, 'Tax rule saved.', tone: StatusTone.green);
    }
  }

  Future<void> _defaultTax(BuildContext context, TaxRule tax) async {
    try {
      await ref.read(databaseProvider).metaDao.saveTaxRule(
            id: tax.id,
            tenantId: tax.tenantId,
            code: tax.code,
            name: tax.name,
            ratePercent: tax.ratePercent,
            isInclusive: tax.isInclusive,
            efrisCode: tax.efrisCode,
            isDefault: true,
          );
      if (!context.mounted) return;
      showToast(context, '${tax.name} is now the default tax rule.',
          tone: StatusTone.green);
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, _friendly(error), tone: StatusTone.red);
    }
  }

  Future<void> _deleteTax(BuildContext context, TaxRule tax) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete ${tax.name}?',
      message:
          'Historical sales keep the tax they were charged. This rule stops '
          'being applied to new lines.',
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(databaseProvider).metaDao.deleteTaxRule(tax.id);
      if (!context.mounted) return;
      showToast(context, 'Tax rule deleted.', tone: StatusTone.green);
    } catch (error) {
      if (!context.mounted) return;
      showToast(context, _friendly(error), tone: StatusTone.red);
    }
  }

  static String _friendly(Object error) {
    final message = error
        .toString()
        .replaceFirst('Bad state: ', '')
        .replaceFirst('Invalid argument(s): ', '');
    return message.isEmpty ? 'The change could not be saved.' : message;
  }
}

class _PaymentSection extends StatelessWidget {
  const _PaymentSection({
    super.key,
    required this.payments,
    required this.onEdit,
    required this.onDelete,
  });

  final List<PaymentMethod> payments;
  final void Function(PaymentMethod) onEdit;
  final void Function(PaymentMethod) onDelete;

  @override
  Widget build(BuildContext context) {
    if (payments.isEmpty) {
      return const EmptyState(
        icon: Icons.payments_outlined,
        title: 'No payment methods',
        message:
            'Add cash, mobile money or any other tender and map it to a '
            'ledger account.',
      );
    }
    return Column(
      children: [
        for (var index = 0; index < payments.length; index++) ...[
          SurfaceCard(
            onTap: () => onEdit(payments[index]),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                IconBadge(
                  icon: paymentTypeIcon(payments[index].methodType),
                  size: 42,
                ),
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
                            payments[index].name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (payments[index].requiresReference)
                            const StatusPill(
                              label: 'Reference required',
                              tone: StatusTone.amber,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${paymentTypeLabel(payments[index].methodType)}  ·  '
                        'Ledger ${payments[index].ledgerAccountCode}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Delete',
                  onPressed: () => onDelete(payments[index]),
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (index != payments.length - 1) const SizedBox(height: 9),
        ],
      ],
    );
  }
}

class _TierSection extends StatelessWidget {
  const _TierSection({
    super.key,
    required this.tiers,
    required this.onEdit,
    required this.onSetDefault,
    required this.onDelete,
  });

  final List<PriceTier> tiers;
  final void Function(PriceTier) onEdit;
  final void Function(PriceTier) onSetDefault;
  final void Function(PriceTier) onDelete;

  @override
  Widget build(BuildContext context) {
    if (tiers.isEmpty) {
      return const EmptyState(
        icon: Icons.sell_outlined,
        title: 'No price tiers',
        message:
            'Create retail and wholesale tiers, or any names that fit your '
            'business.',
      );
    }
    return Column(
      children: [
        for (var index = 0; index < tiers.length; index++) ...[
          SurfaceCard(
            onTap: () => onEdit(tiers[index]),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                const IconBadge(icon: Icons.sell_outlined, size: 42),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 7,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            tiers[index].name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (tiers[index].isDefault)
                            const StatusPill(
                              label: 'Default',
                              tone: StatusTone.green,
                              icon: Icons.check,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'code: ${tiers[index].code}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!tiers[index].isDefault)
                  TextButton(
                    onPressed: () => onSetDefault(tiers[index]),
                    child: const Text('Set default'),
                  ),
                IconButton(
                  tooltip: 'Delete',
                  onPressed: tiers[index].isDefault
                      ? null
                      : () => onDelete(tiers[index]),
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: tiers[index].isDefault
                        ? AppColors.border
                        : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (index != tiers.length - 1) const SizedBox(height: 9),
        ],
      ],
    );
  }
}

class _TaxSection extends StatelessWidget {
  const _TaxSection({
    super.key,
    required this.taxes,
    required this.onEdit,
    required this.onSetDefault,
    required this.onDelete,
  });

  final List<TaxRule> taxes;
  final void Function(TaxRule) onEdit;
  final void Function(TaxRule) onSetDefault;
  final void Function(TaxRule) onDelete;

  @override
  Widget build(BuildContext context) {
    if (taxes.isEmpty) {
      return const EmptyState(
        icon: Icons.percent_outlined,
        title: 'No tax rules',
        message:
            'Add VAT or any other rate, inclusive or exclusive, with an '
            'optional EFRIS code.',
      );
    }
    return Column(
      children: [
        for (var index = 0; index < taxes.length; index++) ...[
          SurfaceCard(
            onTap: () => onEdit(taxes[index]),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                IconBadge(
                  icon: Icons.percent_outlined,
                  size: 42,
                  background: AppColors.amberTint,
                  foreground: AppColors.amberInk,
                ),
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
                            taxes[index].name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          StatusPill(
                            label: _rateLabel(taxes[index].ratePercent),
                            tone: StatusTone.amber,
                          ),
                          if (taxes[index].isDefault)
                            const StatusPill(
                              label: 'Default',
                              tone: StatusTone.green,
                              icon: Icons.check,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          taxes[index].isInclusive ? 'Inclusive' : 'Exclusive',
                          if ((taxes[index].efrisCode ?? '').isNotEmpty)
                            'EFRIS ${taxes[index].efrisCode}',
                          'code: ${taxes[index].code}',
                        ].join('  ·  '),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!taxes[index].isDefault)
                  TextButton(
                    onPressed: () => onSetDefault(taxes[index]),
                    child: const Text('Set default'),
                  ),
                IconButton(
                  tooltip: 'Delete',
                  onPressed: taxes[index].isDefault
                      ? null
                      : () => onDelete(taxes[index]),
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: taxes[index].isDefault
                        ? AppColors.border
                        : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (index != taxes.length - 1) const SizedBox(height: 9),
        ],
      ],
    );
  }

  static String _rateLabel(double rate) {
    final rounded = rate.roundToDouble();
    final text = rate == rounded
        ? rounded.toStringAsFixed(0)
        : rate.toStringAsFixed(2);
    return '$text%';
  }
}

class _PaymentDialog extends ConsumerStatefulWidget {
  const _PaymentDialog({
    required this.tenantId,
    required this.nextSortOrder,
    this.existing,
  });

  final String tenantId;
  final int nextSortOrder;
  final PaymentMethod? existing;

  @override
  ConsumerState<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends ConsumerState<_PaymentDialog> {
  late final TextEditingController _name;
  late final TextEditingController _code;
  late String _type;
  late bool _requiresReference;
  String? _accountCode;
  bool _codeTouched = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _code = TextEditingController(text: existing?.code ?? '');
    _type = existing?.methodType ?? kPaymentMethodTypes.first;
    _requiresReference = existing?.requiresReference ?? false;
    _accountCode = existing?.ledgerAccountCode;
    _codeTouched = existing != null;
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(ledgerAccountsProvider).valueOrNull ??
        const <LedgerAccount>[];
    if (_accountCode == null && accounts.isNotEmpty) {
      _accountCode = accounts.first.code;
    }
    final editing = widget.existing != null;

    return _EditorDialogShell(
      title: editing ? 'Edit payment method' : 'Add payment method',
      onClose: _saving ? null : () => Navigator.of(context).pop(false),
      error: _error,
      children: [
        const FormFieldLabel('Name', required: true),
        TextFormField(
          controller: _name,
          onChanged: (value) {
            if (!_codeTouched) _code.text = _slug(value);
          },
          decoration: const InputDecoration(hintText: 'e.g. MTN Mobile Money'),
        ),
        const SizedBox(height: 12),
        const FormFieldLabel('Code', required: true),
        TextFormField(
          controller: _code,
          readOnly: editing,
          onChanged: (_) => _codeTouched = true,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          decoration: const InputDecoration(hintText: 'mtn_momo'),
        ),
        const SizedBox(height: 12),
        const FormFieldLabel('Tender type'),
        DropdownButtonFormField<String>(
          value: _type,
          items: kPaymentMethodTypes
              .map((type) => DropdownMenuItem<String>(
                    value: type,
                    child: Text(paymentTypeLabel(type)),
                  ))
              .toList(growable: false),
          onChanged: (value) {
            if (value == null) return;
            setState(() => _type = value);
          },
          decoration: const InputDecoration(),
        ),
        const SizedBox(height: 12),
        const FormFieldLabel('Ledger account'),
        DropdownButtonFormField<String>(
          value: accounts.any((account) => account.code == _accountCode)
              ? _accountCode
              : null,
          items: accounts
              .map((account) => DropdownMenuItem<String>(
                    value: account.code,
                    child: Text('${account.code} · ${account.name}'),
                  ))
              .toList(growable: false),
          onChanged: (value) => setState(() => _accountCode = value),
          decoration: const InputDecoration(hintText: 'Choose an account'),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: AppColors.slateTint,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SwitchListTile.adaptive(
            value: _requiresReference,
            onChanged: (value) => setState(() => _requiresReference = value),
            title: const Text(
              'Requires a reference',
              style: TextStyle(fontSize: 13.5),
            ),
            subtitle: const Text(
              'Ask for the mobile money or card transaction code at payment.',
              style: TextStyle(color: AppColors.muted, fontSize: 11.5),
            ),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          ),
        ),
        const SizedBox(height: 14),
        _SaveRow(
          saving: _saving,
          label: editing ? 'Save changes' : 'Add method',
          onCancel: _saving ? null : () => Navigator.of(context).pop(false),
          onSave: _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final code = _code.text.trim();
    if (name.isEmpty || code.isEmpty) {
      setState(() => _error = 'A name and a code are required.');
      return;
    }
    if (_accountCode == null) {
      setState(() => _error = 'Choose the ledger account this tender posts to.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(databaseProvider).metaDao.savePaymentMethod(
            id: widget.existing?.id,
            tenantId: widget.tenantId,
            code: code,
            name: name,
            methodType: _type,
            requiresReference: _requiresReference,
            ledgerAccountCode: _accountCode!,
            icon: widget.existing?.icon ?? _iconToken(_type),
            sortOrder: widget.nextSortOrder,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _friendly(error);
      });
    }
  }

  static String _slug(String value) {
    final slug = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return slug.isEmpty ? 'payment' : slug;
  }
}

class _TierDialog extends ConsumerStatefulWidget {
  const _TierDialog({required this.tenantId, this.existing});

  final String tenantId;
  final PriceTier? existing;

  @override
  ConsumerState<_TierDialog> createState() => _TierDialogState();
}

class _TierDialogState extends ConsumerState<_TierDialog> {
  late final TextEditingController _name;
  late final TextEditingController _code;
  late bool _isDefault;
  bool _codeTouched = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _code = TextEditingController(text: existing?.code ?? '');
    _isDefault = existing?.isDefault ?? false;
    _codeTouched = existing != null;
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return _EditorDialogShell(
      title: editing ? 'Edit price tier' : 'Add price tier',
      onClose: _saving ? null : () => Navigator.of(context).pop(false),
      error: _error,
      children: [
        const FormFieldLabel('Name', required: true),
        TextFormField(
          controller: _name,
          onChanged: (value) {
            if (!_codeTouched) _code.text = _slug(value);
          },
          decoration: const InputDecoration(hintText: 'e.g. Wholesale'),
        ),
        const SizedBox(height: 12),
        const FormFieldLabel('Code', required: true),
        TextFormField(
          controller: _code,
          readOnly: editing,
          onChanged: (_) => _codeTouched = true,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          decoration: const InputDecoration(hintText: 'wholesale'),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: AppColors.slateTint,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SwitchListTile.adaptive(
            value: _isDefault,
            onChanged: (value) => setState(() => _isDefault = value),
            title: const Text(
              'Default tier',
              style: TextStyle(fontSize: 13.5),
            ),
            subtitle: const Text(
              'Used for new products and walk-in customers.',
              style: TextStyle(color: AppColors.muted, fontSize: 11.5),
            ),
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          ),
        ),
        const SizedBox(height: 14),
        _SaveRow(
          saving: _saving,
          label: editing ? 'Save changes' : 'Add tier',
          onCancel: _saving ? null : () => Navigator.of(context).pop(false),
          onSave: _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final code = _code.text.trim();
    if (name.isEmpty || code.isEmpty) {
      setState(() => _error = 'A name and a code are required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(databaseProvider).metaDao.savePriceTier(
            id: widget.existing?.id,
            tenantId: widget.tenantId,
            code: code,
            name: name,
            isDefault: _isDefault,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _friendly(error);
      });
    }
  }

  static String _slug(String value) {
    final slug = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return slug.isEmpty ? 'tier' : slug;
  }
}

class _TaxDialog extends ConsumerStatefulWidget {
  const _TaxDialog({required this.tenantId, this.existing});

  final String tenantId;
  final TaxRule? existing;

  @override
  ConsumerState<_TaxDialog> createState() => _TaxDialogState();
}

class _TaxDialogState extends ConsumerState<_TaxDialog> {
  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _rate;
  late final TextEditingController _efris;
  late bool _isInclusive;
  late bool _isDefault;
  bool _codeTouched = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _code = TextEditingController(text: existing?.code ?? '');
    _rate = TextEditingController(
      text: existing == null ? '18' : _formatRate(existing.ratePercent),
    );
    _efris = TextEditingController(text: existing?.efrisCode ?? '');
    _isInclusive = existing?.isInclusive ?? false;
    _isDefault = existing?.isDefault ?? false;
    _codeTouched = existing != null;
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _rate.dispose();
    _efris.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return _EditorDialogShell(
      title: editing ? 'Edit tax rule' : 'Add tax rule',
      onClose: _saving ? null : () => Navigator.of(context).pop(false),
      error: _error,
      children: [
        const FormFieldLabel('Name', required: true),
        TextFormField(
          controller: _name,
          onChanged: (value) {
            if (!_codeTouched) _code.text = _slug(value);
          },
          decoration: const InputDecoration(hintText: 'e.g. VAT'),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FormFieldLabel('Code', required: true),
                  TextFormField(
                    controller: _code,
                    readOnly: editing,
                    onChanged: (_) => _codeTouched = true,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                    decoration: const InputDecoration(hintText: 'VAT'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 120,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FormFieldLabel('Rate %', required: true),
                  TextFormField(
                    controller: _rate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(hintText: '18'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const FormFieldLabel('EFRIS code'),
        TextFormField(
          controller: _efris,
          decoration: const InputDecoration(
            hintText: 'Optional URA classification code',
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: AppColors.slateTint,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              SwitchListTile.adaptive(
                value: _isInclusive,
                onChanged: (value) => setState(() => _isInclusive = value),
                title: const Text(
                  'Prices include this tax',
                  style: TextStyle(fontSize: 13.5),
                ),
                subtitle: const Text(
                  'Turn off when the tax is added on top of the selling price.',
                  style: TextStyle(color: AppColors.muted, fontSize: 11.5),
                ),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              const Divider(height: 1, indent: 14, endIndent: 14),
              SwitchListTile.adaptive(
                value: _isDefault,
                onChanged: (value) => setState(() => _isDefault = value),
                title: const Text(
                  'Default tax rule',
                  style: TextStyle(fontSize: 13.5),
                ),
                subtitle: const Text(
                  'Applied to new products unless another rule is chosen.',
                  style: TextStyle(color: AppColors.muted, fontSize: 11.5),
                ),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _SaveRow(
          saving: _saving,
          label: editing ? 'Save changes' : 'Add tax rule',
          onCancel: _saving ? null : () => Navigator.of(context).pop(false),
          onSave: _save,
        ),
      ],
    );
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final code = _code.text.trim();
    final rate = double.tryParse(_rate.text.trim());
    if (name.isEmpty || code.isEmpty) {
      setState(() => _error = 'A name and a code are required.');
      return;
    }
    if (rate == null || rate < 0 || rate > 100) {
      setState(() => _error = 'Enter a rate between 0 and 100.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(databaseProvider).metaDao.saveTaxRule(
            id: widget.existing?.id,
            tenantId: widget.tenantId,
            code: code,
            name: name,
            ratePercent: rate,
            isInclusive: _isInclusive,
            efrisCode: _efris.text.trim().isEmpty ? null : _efris.text.trim(),
            isDefault: _isDefault,
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _friendly(error);
      });
    }
  }

  static String _formatRate(double rate) {
    final rounded = rate.roundToDouble();
    return rate == rounded
        ? rounded.toStringAsFixed(0)
        : rate.toStringAsFixed(2);
  }

  static String _slug(String value) {
    final slug = value
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return slug.isEmpty ? 'TAX' : slug;
  }
}

class _EditorDialogShell extends StatelessWidget {
  const _EditorDialogShell({
    required this.title,
    required this.onClose,
    required this.error,
    required this.children,
  });

  final String title;
  final VoidCallback? onClose;
  final String? error;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onClose,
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
                      if (error != null) ...[
                        Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: AppColors.redTint,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            error!,
                            style: const TextStyle(
                              color: AppColors.redInk,
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      ...children,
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

class _SaveRow extends StatelessWidget {
  const _SaveRow({
    required this.saving,
    required this.label,
    required this.onCancel,
    required this.onSave,
  });

  final bool saving;
  final String label;
  final VoidCallback? onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: onCancel,
            child: const Text('Cancel'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            onPressed: saving ? null : onSave,
            child: saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(label),
          ),
        ),
      ],
    );
  }
}

String _friendly(Object error) {
  final message = error
      .toString()
      .replaceFirst('Bad state: ', '')
      .replaceFirst('Invalid argument(s): ', '');
  return message.isEmpty ? 'The change could not be saved.' : message;
}

String _iconToken(String methodType) {
  switch (methodType) {
    case 'cash':
      return 'payments';
    case 'mobile_money':
      return 'smartphone';
    case 'card':
      return 'credit_card';
    case 'credit':
      return 'receipt_long';
    case 'loyalty':
      return 'stars';
    default:
      return 'wallet';
  }
}
