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

class ProductEditorScreen extends ConsumerWidget {
  const ProductEditorScreen({super.key, this.productId});

  final String? productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (productId == null) return const _ProductForm(existing: null);
    return FutureBuilder<Product?>(
      future: ref.read(catalogDaoProvider).getProduct(productId!),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.data == null) {
          return const Scaffold(
            body: EmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'Product not found',
              message: 'It may have been removed on another device.',
            ),
          );
        }
        return _ProductForm(existing: snapshot.data);
      },
    );
  }
}

class _ProductForm extends ConsumerStatefulWidget {
  const _ProductForm({required this.existing});

  final Product? existing;

  @override
  ConsumerState<_ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends ConsumerState<_ProductForm> {
  final _name = TextEditingController();
  final _sku = TextEditingController();
  final _barcode = TextEditingController();
  final _description = TextEditingController();
  final _baseUnit = TextEditingController();
  final _cost = TextEditingController();
  final _price = TextEditingController();
  final _reorder = TextEditingController();
  String? _categoryId;
  String? _taxRuleId;
  bool _trackInventory = true;
  bool _hasBatches = false;
  bool _hasSerials = false;
  bool _active = true;
  Map<String, dynamic> _custom = <String, dynamic>{};
  Map<String, String> _tierPriceInputs = <String, String>{};

  String? _savedId;
  bool _busy = false;
  List<ProductVariant> _variants = const <ProductVariant>[];
  List<ProductUnit> _units = const <ProductUnit>[];
  List<ProductBatch> _batches = const <ProductBatch>[];
  List<ProductSerial> _serials = const <ProductSerial>[];
  List<ProductRecipe> _recipes = const <ProductRecipe>[];
  List<ProductPrice> _prices = const <ProductPrice>[];

  bool get _isNew => _savedId == null;

  @override
  void initState() {
    super.initState();
    final product = widget.existing;
    _savedId = product?.id;
    ref.read(_editorProductIdProvider.notifier).state = _savedId;
    if (product == null) {
      _baseUnit.text = 'pcs';
      _taxRuleId = ref.read(defaultTaxRuleProvider)?.id;
      return;
    }
    _name.text = product.name;
    _sku.text = product.sku;
    _barcode.text = product.barcode ?? '';
    _description.text = product.description ?? '';
    _baseUnit.text = product.baseUnit;
    _cost.text = product.costPrice == 0 ? '' : '${product.costPrice}';
    _price.text =
        product.defaultPrice == 0 ? '' : '${product.defaultPrice}';
    _reorder.text =
        product.reorderLevel == 0 ? '' : formatQuantity(product.reorderLevel);
    _categoryId = product.categoryId;
    _taxRuleId = product.taxRuleId;
    _trackInventory = product.trackInventory;
    _hasBatches = product.hasBatches;
    _hasSerials = product.hasSerials;
    _active = product.isActive;
    _custom = _decode(product.customData);
    Future.microtask(_loadDetails);
  }

  @override
  void dispose() {
    _name.dispose();
    _sku.dispose();
    _barcode.dispose();
    _description.dispose();
    _baseUnit.dispose();
    _cost.dispose();
    _price.dispose();
    _reorder.dispose();
    super.dispose();
  }

  Future<void> _loadDetails() async {
    final id = _savedId;
    final branch = ref.read(activeBranchProvider);
    if (id == null) return;
    final dao = ref.read(catalogDaoProvider);
    try {
      final variants = await dao.getVariants(id);
      final units = await dao.getUnits(id);
      final prices = await dao.getPrices(id);
      final batches =
          branch == null ? <ProductBatch>[] : await dao.getBatches(id, branch.id);
      final serials = branch == null
          ? <ProductSerial>[]
          : await dao.getSerials(id, branch.id);
      final recipes = await dao.getRecipes(id);
      if (!mounted) return;
      setState(() {
        _variants = variants.where((v) => v.deletedAt == null).toList();
        _units = units.where((u) => u.deletedAt == null).toList();
        _prices = prices.where((p) => p.deletedAt == null).toList();
        _batches = batches;
        _serials = serials;
        _recipes = recipes.where((r) => r.deletedAt == null).toList();
        _tierPriceInputs = {
          for (final price in _prices)
            price.priceTierId:
                price.price == 0 ? '' : '${price.price}',
        };
      });
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    if (tenant == null) return;
    if (_name.text.trim().isEmpty || _sku.text.trim().isEmpty) {
      showToast(context, 'A name and SKU are required.', tone: StatusTone.red);
      return;
    }
    setState(() => _busy = true);
    try {
      final dao = ref.read(catalogDaoProvider);
      final defaultTier = ref.read(defaultPriceTierProvider);
      if (_isNew) {
        final id = await dao.createProduct(
          tenantId: tenant.id,
          name: _name.text,
          sku: _sku.text,
          barcode: _barcode.text,
          categoryId: _categoryId,
          description: _description.text,
          baseUnit: _baseUnit.text.trim().isEmpty
              ? 'pcs'
              : _baseUnit.text.trim(),
          costPrice: parseMoney(_cost.text) ?? 0,
          defaultPrice: parseMoney(_price.text) ?? 0,
          taxRuleId: _taxRuleId,
          trackInventory: _trackInventory,
          hasBatches: _hasBatches,
          hasSerials: _hasSerials,
          reorderLevel: parseQuantity(_reorder.text) ?? 0,
          customData: _custom,
          isActive: _active,
          defaultTierId: defaultTier?.id,
        );
        if (!mounted) return;
        ref.read(_editorProductIdProvider.notifier).state = id;
        setState(() => _savedId = id);
        await _loadDetails();
        if (mounted) {
          showToast(context, '${_name.text.trim()} saved.',
              tone: StatusTone.green);
        }
      } else {
        await dao.updateProduct(
          id: _savedId!,
          name: _name.text,
          sku: _sku.text,
          barcode: _barcode.text,
          categoryId: _categoryId,
          description: _description.text,
          baseUnit: _baseUnit.text.trim().isEmpty
              ? 'pcs'
              : _baseUnit.text.trim(),
          costPrice: parseMoney(_cost.text) ?? 0,
          defaultPrice: parseMoney(_price.text) ?? 0,
          taxRuleId: _taxRuleId,
          trackInventory: _trackInventory,
          hasBatches: _hasBatches,
          hasSerials: _hasSerials,
          reorderLevel: parseQuantity(_reorder.text) ?? 0,
          customData: _custom,
          isActive: _active,
        );
        if (mounted) {
          showToast(context, '${_name.text.trim()} updated.',
              tone: StatusTone.green);
        }
      }
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printLabel() async {
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final branch = ref.read(activeBranchProvider);
    final product = _savedId == null
        ? null
        : await ref.read(catalogDaoProvider).getProduct(_savedId!);
    if (product == null || tenant == null || branch == null) {
      if (mounted) {
        showToast(context, 'Save the product before printing a label.',
            tone: StatusTone.amber);
      }
      return;
    }
    try {
      final document = await ref.read(documentServiceProvider).forProductLabel(
            product: product,
            tenantId: tenant.id,
            branchId: branch.id,
          );
      final outcome = await ref.read(printServiceProvider).printDocument(
            document,
            ref.read(tenantSettingsProvider),
          );
      if (!mounted) return;
      showToast(
        context,
        outcome.sentToNetworkPrinter
            ? 'Label sent to the printer.'
            : outcome.fallbackReason ?? 'The print dialog is open.',
        tone: outcome.fallbackReason == null
            ? StatusTone.green
            : StatusTone.amber,
      );
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    final categories =
        ref.watch(categoriesProvider).valueOrNull ?? const <ProductCategory>[];
    final taxRules = ref.watch(taxRulesProvider).valueOrNull ?? const <TaxRule>[];
    final fields = ref.watch(customFieldsProvider('product')).valueOrNull ??
        const <CustomFieldDefinition>[];
    final activeFields = fields
        .where((field) => field.isActive && field.deletedAt == null)
        .toList(growable: false)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: Text(_isNew ? 'New product' : _name.text.trim().isEmpty ? 'Product' : _name.text.trim()),
        actions: [
          if (!_isNew)
            IconButton(
              onPressed: _printLabel,
              icon: const Icon(Icons.print_outlined, size: 20),
              tooltip: 'Print barcode label',
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12, left: 4),
            child: FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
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
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  title: 'Details',
                  subtitle:
                      'What this item is, how it is priced, and whether stock is kept.',
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final two = constraints.maxWidth >= 620;
                    final width = two
                        ? (constraints.maxWidth - 12) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FormFieldLabel('Name'),
                              TextField(
                                controller: _name,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                onChanged: (_) => setState(() {}),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FormFieldLabel('SKU'),
                              TextField(controller: _sku),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FormFieldLabel('Barcode'),
                              TextField(
                                controller: _barcode,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  hintText: 'Scan or type',
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FormFieldLabel('Category'),
                              DropdownButtonFormField<String?>(
                                value: _categoryId,
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('Uncategorised'),
                                  ),
                                  for (final category in categories)
                                    DropdownMenuItem<String?>(
                                      value: category.id,
                                      child: Text(category.name),
                                    ),
                                ],
                                onChanged: (value) =>
                                    setState(() => _categoryId = value),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FormFieldLabel('Cost price (UGX)'),
                              TextField(
                                controller: _cost,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9.,]')),
                                ],
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FormFieldLabel('Selling price (UGX)'),
                              TextField(
                                controller: _price,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                      RegExp(r'[0-9.,]')),
                                ],
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FormFieldLabel('Base unit'),
                              TextField(
                                controller: _baseUnit,
                                decoration: const InputDecoration(
                                  hintText: 'pcs, kg, litre…',
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const FormFieldLabel('Tax rule'),
                              DropdownButtonFormField<String?>(
                                value: _taxRuleId,
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('No tax'),
                                  ),
                                  for (final rule in taxRules)
                                    DropdownMenuItem<String?>(
                                      value: rule.id,
                                      child: Text(
                                        '${rule.name} (${formatQuantity(rule.ratePercent)}%)',
                                      ),
                                    ),
                                ],
                                onChanged: (value) =>
                                    setState(() => _taxRuleId = value),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                const FormFieldLabel('Description'),
                TextField(
                  controller: _description,
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  value: _trackInventory,
                  onChanged: (value) => setState(() => _trackInventory = value),
                  title: const Text('Track inventory'),
                  subtitle: const Text(
                    'Deduct stock on sale and show availability on the till.',
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
                if (_trackInventory)
                  SwitchListTile(
                    value: _hasBatches,
                    onChanged: (value) => setState(() => _hasBatches = value),
                    title: const Text('Batches and expiry'),
                    subtitle: const Text(
                      'Pick batches first-expiry-first-out when selling.',
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                if (_trackInventory)
                  SwitchListTile(
                    value: _hasSerials,
                    onChanged: (value) => setState(() => _hasSerials = value),
                    title: const Text('Serial numbers / IMEI'),
                    subtitle: const Text(
                      'Capture a serial for every unit sold.',
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                SwitchListTile(
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                  title: const Text('Available on the till'),
                  contentPadding: EdgeInsets.zero,
                ),
                if (_trackInventory)
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const FormFieldLabel('Reorder level'),
                            TextField(
                              controller: _reorder,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                hintText: '0',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                if (activeFields.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Divider(),
                  const SizedBox(height: 8),
                  DynamicFormBuilder(
                    fields: activeFields,
                    initialValues: _custom,
                    showSubmit: false,
                    onSubmit: (_) {},
                    onChanged: (values) => _custom = values,
                  ),
                ],
                if (tenant == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'No tenant is active, so the product cannot be saved.',
                      style: TextStyle(color: AppColors.redInk, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          if (!_isNew) ...[
            const SizedBox(height: 14),
            _VariantsCard(
              variants: _variants,
              onChanged: _loadDetails,
            ),
            const SizedBox(height: 14),
            _UnitsCard(units: _units, onChanged: _loadDetails),
            const SizedBox(height: 14),
            _TierPricesCard(
              prices: _tierPriceInputs,
              onChanged: (values) =>
                  setState(() => _tierPriceInputs = values),
              onSave: () async {
                final tenant = ref.read(currentTenantProvider).valueOrNull;
                if (tenant == null) return;
                final map = <String, int>{
                  for (final entry in _tierPriceInputs.entries)
                    if (entry.value.trim().isNotEmpty)
                      entry.key: parseMoney(entry.value) ?? 0,
                };
                try {
                  await ref.read(catalogDaoProvider).saveTierPrices(
                        tenantId: tenant.id,
                        productId: _savedId!,
                        prices: map,
                      );
                  if (mounted) {
                    showToast(context, 'Tier prices saved.',
                        tone: StatusTone.green);
                  }
                } catch (error) {
                  if (mounted) showToast(context, '$error', tone: StatusTone.red);
                }
              },
            ),
            if (_hasBatches) ...[
              const SizedBox(height: 14),
              _BatchesCard(batches: _batches, onChanged: _loadDetails),
            ],
            if (_hasSerials) ...[
              const SizedBox(height: 14),
              _SerialsCard(serials: _serials, onChanged: _loadDetails),
            ],
            const SizedBox(height: 14),
            _RecipesCard(recipes: _recipes, onChanged: _loadDetails),
            const SizedBox(height: 14),
            _StockCard(
              variants: _variants,
              batches: _batches,
              onChanged: _loadDetails,
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------- sections

class _VariantsCard extends ConsumerWidget {
  const _VariantsCard({required this.variants, required this.onChanged});

  final List<ProductVariant> variants;
  final Future<void> Function() onChanged;

  Future<void> _edit(BuildContext context, WidgetRef ref, ProductVariant? row) async {
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final productId = ref.read(_editorProductIdProvider);
    if (tenant == null || productId == null) return;
    final name = TextEditingController(text: row?.name ?? '');
    final sku = TextEditingController(text: row?.sku ?? '');
    final barcode = TextEditingController(text: row?.barcode ?? '');
    final price = TextEditingController(
        text: (row?.defaultPrice ?? 0) == 0 ? '' : '${row!.defaultPrice}');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(row == null ? 'New variant' : 'Edit variant'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FormFieldLabel('Name'),
              TextField(controller: name),
              const SizedBox(height: 10),
              const FormFieldLabel('SKU'),
              TextField(controller: sku),
              const SizedBox(height: 10),
              const FormFieldLabel('Barcode'),
              TextField(controller: barcode),
              const SizedBox(height: 10),
              const FormFieldLabel('Price override (UGX)'),
              TextField(
                controller: price,
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(catalogDaoProvider).saveVariant(
            id: row?.id,
            tenantId: tenant.id,
            productId: productId,
            name: name.text,
            sku: sku.text,
            barcode: barcode.text,
            defaultPrice: parseMoney(price.text) ?? 0,
          );
      await onChanged();
    } catch (error) {
      if (context.mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Variants',
            subtitle: 'Sizes, colours, or any attribute the tenant sells separately.',
            trailing: TextButton.icon(
              onPressed: () => _edit(context, ref, null),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add'),
            ),
          ),
          if (variants.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No variants. This product is sold as one item.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            )
          else
            for (final variant in variants)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(variant.name),
                subtitle: Text(
                  '${variant.sku}${variant.defaultPrice > 0 ? ' · ${formatUgx(variant.defaultPrice)}' : ''}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: () => _edit(context, ref, variant),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                    ),
                    IconButton(
                      onPressed: () async {
                        await ref
                            .read(catalogDaoProvider)
                            .deleteVariant(variant.id);
                        await onChanged();
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _UnitsCard extends ConsumerWidget {
  const _UnitsCard({required this.units, required this.onChanged});

  final List<ProductUnit> units;
  final Future<void> Function() onChanged;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final productId = ref.read(_editorProductIdProvider);
    if (tenant == null || productId == null) return;
    final name = TextEditingController();
    final abbreviation = TextEditingController();
    final factor = TextEditingController(text: '1');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Add a unit'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FormFieldLabel('Unit name'),
              TextField(
                controller: name,
                decoration: const InputDecoration(hintText: 'Box of 12'),
              ),
              const SizedBox(height: 10),
              const FormFieldLabel('Abbreviation'),
              TextField(
                controller: abbreviation,
                decoration: const InputDecoration(hintText: 'box'),
              ),
              const SizedBox(height: 10),
              const FormFieldLabel('Base units in one of this unit'),
              TextField(
                controller: factor,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: '12'),
              ),
              const SizedBox(height: 8),
              const Text(
                'A sale of one unit deducts the conversion factor from stock.',
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(catalogDaoProvider).saveUnit(
            tenantId: tenant.id,
            productId: productId,
            name: name.text,
            abbreviation: abbreviation.text,
            conversionFactor: parseQuantity(factor.text) ?? 1,
            isBase: false,
          );
      await onChanged();
    } catch (error) {
      if (context.mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Units',
            subtitle: 'Pack sizes and weights that convert back to the base unit.',
            trailing: TextButton.icon(
              onPressed: () => _add(context, ref),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add'),
            ),
          ),
          for (final unit in units)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                unit.isBase ? Icons.straighten : Icons.inventory_2_outlined,
                size: 20,
                color: AppColors.muted,
              ),
              title: Text(unit.name),
              subtitle: Text(
                unit.isBase
                    ? 'Base unit (${unit.abbreviation})'
                    : '1 ${unit.abbreviation} = ${formatQuantity(unit.conversionFactor)} ${_baseUnitAbbreviation(units)}',
              ),
              trailing: unit.isBase
                  ? null
                  : IconButton(
                      onPressed: () async {
                        try {
                          await ref
                              .read(catalogDaoProvider)
                              .deleteUnit(unit.id);
                          await onChanged();
                        } catch (error) {
                          if (context.mounted) {
                            showToast(context, '$error',
                                tone: StatusTone.red);
                          }
                        }
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                    ),
            ),
        ],
      ),
    );
  }

  static String _baseUnitAbbreviation(List<ProductUnit> units) {
    for (final unit in units) {
      if (unit.isBase) return unit.abbreviation;
    }
    return 'base units';
  }
}

class _TierPricesCard extends StatelessWidget {
  const _TierPricesCard({
    required this.prices,
    required this.onChanged,
    required this.onSave,
  });

  final Map<String, String> prices;
  final ValueChanged<Map<String, String>> onChanged;
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, child) {
        final tiers =
            ref.watch(priceTiersProvider).valueOrNull ?? const <PriceTier>[];
        return SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Price tiers',
                subtitle:
                    'Leave a tier empty to fall back to the selling price.',
                trailing: TextButton(
                  onPressed: onSave,
                  child: const Text('Save prices'),
                ),
              ),
              for (final tier in tiers)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          tier.name,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: TextFormField(
                          initialValue: prices[tier.id] ?? '',
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.right,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.,]')),
                          ],
                          onChanged: (value) {
                            final next = Map<String, String>.from(prices);
                            next[tier.id] = value;
                            onChanged(next);
                          },
                          decoration: const InputDecoration(
                            prefixText: 'UGX ',
                            hintText: '—',
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _BatchesCard extends ConsumerWidget {
  const _BatchesCard({required this.batches, required this.onChanged});

  final List<ProductBatch> batches;
  final Future<void> Function() onChanged;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final branch = ref.read(activeBranchProvider);
    final productId = ref.read(_editorProductIdProvider);
    if (tenant == null || branch == null || productId == null) return;
    final number = TextEditingController();
    final cost = TextEditingController();
    DateTime? expiry;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Add a batch'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FormFieldLabel('Batch number'),
                TextField(controller: number),
                const SizedBox(height: 10),
                const FormFieldLabel('Cost price (UGX)'),
                TextField(controller: cost, keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                const FormFieldLabel('Expiry date'),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDate: expiry ?? DateTime.now(),
                    );
                    if (picked != null) setDialogState(() => expiry = picked);
                  },
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(
                    expiry == null ? 'No expiry' : _date(expiry!),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(catalogDaoProvider).saveBatch(
            tenantId: tenant.id,
            productId: productId,
            branchId: branch.id,
            batchNumber: number.text,
            expiryDate: expiry,
            costPrice: parseMoney(cost.text) ?? 0,
          );
      await onChanged();
    } catch (error) {
      if (context.mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Batches',
            subtitle: 'Stock is taken from the earliest expiry first.',
            trailing: TextButton.icon(
              onPressed: () => _add(context, ref),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add'),
            ),
          ),
          if (batches.isEmpty)
            const Text(
              'No batches at this branch yet.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            )
          else
            for (final batch in batches)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(batch.batchNumber),
                subtitle: Text(
                  [
                    if (batch.expiryDate != null)
                      'Expires ${_date(batch.expiryDate!)}',
                    if (batch.costPrice > 0)
                      'Cost ${formatUgx(batch.costPrice)}',
                  ].join(' · '),
                ),
                trailing: IconButton(
                  onPressed: () async {
                    await ref
                        .read(catalogDaoProvider)
                        .deleteBatch(batch.id);
                    await onChanged();
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
              ),
        ],
      ),
    );
  }
}

class _SerialsCard extends ConsumerWidget {
  const _SerialsCard({required this.serials, required this.onChanged});

  final List<ProductSerial> serials;
  final Future<void> Function() onChanged;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final branch = ref.read(activeBranchProvider);
    final productId = ref.read(_editorProductIdProvider);
    if (tenant == null || productId == null) return;
    final serial = TextEditingController();
    final imei = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Add a serial'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const FormFieldLabel('Serial number'),
              TextField(controller: serial, autofocus: true),
              const SizedBox(height: 10),
              const FormFieldLabel('IMEI'),
              TextField(controller: imei, keyboardType: TextInputType.number),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(catalogDaoProvider).addSerial(
            tenantId: tenant.id,
            productId: productId,
            branchId: branch?.id,
            serialNumber: serial.text,
            imei: imei.text,
          );
      await onChanged();
    } catch (error) {
      if (context.mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Serial numbers',
            subtitle: 'Every unit is individually tracked.',
            trailing: TextButton.icon(
              onPressed: () => _add(context, ref),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add'),
            ),
          ),
          if (serials.isEmpty)
            const Text(
              'No serial numbers registered yet.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            )
          else
            for (final serial in serials)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(serial.serialNumber),
                subtitle: Text(
                  [
                    if ((serial.imei ?? '').isNotEmpty) 'IMEI ${serial.imei}',
                    serial.status.replaceAll('_', ' '),
                  ].join(' · '),
                ),
                trailing: serial.status == 'in_stock'
                    ? IconButton(
                        onPressed: () async {
                          await ref
                              .read(catalogDaoProvider)
                              .deleteSerial(serial.id);
                          await onChanged();
                        },
                        icon: const Icon(Icons.delete_outline, size: 18),
                      )
                    : null,
              ),
        ],
      ),
    );
  }
}

class _RecipesCard extends ConsumerWidget {
  const _RecipesCard({required this.recipes, required this.onChanged});

  final List<ProductRecipe> recipes;
  final Future<void> Function() onChanged;

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final productId = ref.read(_editorProductIdProvider);
    final products = ref.read(productsProvider).valueOrNull ?? const <Product>[];
    if (tenant == null || productId == null) return;
    final components = products.where((p) => p.id != productId).toList();
    if (components.isEmpty) {
      showToast(context, 'Add another product to use as a component.',
          tone: StatusTone.amber);
      return;
    }
    String componentId = components.first.id;
    final quantity = TextEditingController(text: '1');
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Add a component'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FormFieldLabel('Component product'),
                DropdownButtonFormField<String>(
                  value: componentId,
                  isExpanded: true,
                  items: [
                    for (final product in components)
                      DropdownMenuItem(
                        value: product.id,
                        child: Text(product.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => componentId = value);
                    }
                  },
                ),
                const SizedBox(height: 10),
                const FormFieldLabel('Quantity per one sold'),
                TextField(
                  controller: quantity,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 10),
                const FormFieldLabel('Note'),
                TextField(controller: note),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(catalogDaoProvider).saveRecipe(
            tenantId: tenant.id,
            productId: productId,
            componentProductId: componentId,
            quantity: parseQuantity(quantity.text) ?? 1,
            note: note.text,
          );
      await onChanged();
    } catch (error) {
      if (context.mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(productsProvider).valueOrNull ?? const <Product>[];
    String name(String id) {
      for (final product in products) {
        if (product.id == id) return product.name;
      }
      return 'Component';
    }

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Recipe / bill of materials',
            subtitle:
                'Selling one deducts these components instead of this item’s own stock.',
            trailing: TextButton.icon(
              onPressed: () => _add(context, ref),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Add'),
            ),
          ),
          if (recipes.isEmpty)
            const Text(
              'No components. This item is stocked directly.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            )
          else
            for (final recipe in recipes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(name(recipe.componentProductId)),
                subtitle: Text(
                  '${formatQuantity(recipe.quantity)} per sale'
                  '${(recipe.note ?? '').isEmpty ? '' : ' · ${recipe.note}'}',
                ),
                trailing: IconButton(
                  onPressed: () async {
                    await ref
                        .read(catalogDaoProvider)
                        .deleteRecipe(recipe.id);
                    await onChanged();
                  },
                  icon: const Icon(Icons.delete_outline, size: 18),
                ),
              ),
        ],
      ),
    );
  }
}

class _StockCard extends ConsumerWidget {
  const _StockCard({
    required this.variants,
    required this.batches,
    required this.onChanged,
  });

  final List<ProductVariant> variants;
  final List<ProductBatch> batches;
  final Future<void> Function() onChanged;

  Future<void> _entry(BuildContext context, WidgetRef ref) async {
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final branch = ref.read(activeBranchProvider);
    final productId = ref.read(_editorProductIdProvider);
    final products = ref.read(productsProvider).valueOrNull ?? const <Product>[];
    Product? product;
    for (final row in products) {
      if (row.id == productId) product = row;
    }
    if (tenant == null || branch == null || product == null) return;
    String movement = 'opening_stock';
    String? variantId;
    String? batchId;
    final quantity = TextEditingController();
    final cost = TextEditingController();
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Stock entry'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FormFieldLabel('Movement'),
                DropdownButtonFormField<String>(
                  value: movement,
                  items: const [
                    DropdownMenuItem(
                      value: 'opening_stock',
                      child: Text('Opening stock'),
                    ),
                    DropdownMenuItem(
                      value: 'adjustment',
                      child: Text('Adjustment (+/−)'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => movement = value);
                    }
                  },
                ),
                if (variants.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const FormFieldLabel('Variant'),
                  DropdownButtonFormField<String?>(
                    value: variantId,
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All variants'),
                      ),
                      for (final variant in variants)
                        DropdownMenuItem<String?>(
                          value: variant.id,
                          child: Text(variant.name),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => variantId = value),
                  ),
                ],
                if (batches.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const FormFieldLabel('Batch'),
                  DropdownButtonFormField<String?>(
                    value: batchId,
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('No batch'),
                      ),
                      for (final batch in batches)
                        DropdownMenuItem<String?>(
                          value: batch.id,
                          child: Text(batch.batchNumber),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => batchId = value),
                  ),
                ],
                const SizedBox(height: 10),
                const FormFieldLabel('Quantity in base units'),
                TextField(
                  controller: quantity,
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 10),
                const FormFieldLabel('Unit cost (UGX)'),
                TextField(controller: cost, keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                const FormFieldLabel('Note'),
                TextField(controller: note),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Record'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(stockServiceProvider).recordEntry(
            tenantId: tenant.id,
            branchId: branch.id,
            product: product,
            movementType: movement,
            quantity: parseQuantity(quantity.text) ?? 0,
            variantId: variantId,
            batchId: batchId,
            unitCost: parseMoney(cost.text) ?? 0,
            note: note.text,
            userId: ref.read(currentUserProvider)?.id,
          );
      await onChanged();
      if (context.mounted) {
        showToast(context, 'Stock recorded.', tone: StatusTone.green);
      }
    } catch (error) {
      if (context.mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final branch = ref.watch(activeBranchProvider);
    final balances = branch == null
        ? const <StockBalance>[]
        : (ref.watch(branchStockProvider).valueOrNull ?? const <StockBalance>[])
            .where((row) => row.productId == ref.watch(_editorProductIdProvider))
            .toList(growable: false);
    final total = balances.fold<double>(0, (sum, row) => sum + row.quantity);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Stock at ${branch?.name ?? 'this branch'}',
            subtitle:
                'Opening stock and corrections are written to the stock ledger.',
            trailing: TextButton.icon(
              onPressed: () => _entry(context, ref),
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Entry'),
            ),
          ),
          Text(
            '${formatQuantity(total)} base units on hand',
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          for (final row in balances)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        variants
                            .where((v) => v.id == row.variantId)
                            .map((v) => v.name)
                            .firstOrNull,
                        batches
                            .where((b) => b.id == row.batchId)
                            .map((b) => b.batchNumber)
                            .firstOrNull,
                      ].whereType<String>().join(' · '),
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                  Text(
                    formatQuantity(row.quantity),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------------- helpers

/// The editor's saved product id, available to the section cards without
/// threading a parameter through every callback.
final _editorProductIdProvider = StateProvider<String?>((ref) => null);

String _date(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/'
    '${value.month.toString().padLeft(2, '0')}/${value.year}';

Map<String, dynamic> _decode(String? raw) {
  if (raw == null || raw.isEmpty) return <String, dynamic>{};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    }
  } on FormatException {
    // A malformed blob behaves as no custom data.
  }
  return <String, dynamic>{};
}
