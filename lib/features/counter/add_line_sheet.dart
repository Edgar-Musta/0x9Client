import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/domain/cart_models.dart';
import '../../core/domain/pos_catalog.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/forms/dynamic_form_builder.dart';
import '../../shared/ui/widgets.dart';
import 'scale_dialog.dart';

/// Collects the full line configuration — variant, unit, quantity, price,
/// batch, serials and tenant-defined fields — before anything reaches the cart.
Future<CartLine?> showAddLineSheet(
  BuildContext context, {
  required PosProduct item,
  required PriceTier? tier,
  CartLine? existing,
  ProductVariant? scannedVariant,
  ProductSerial? scannedSerial,
}) {
  return showModalBottomSheet<CartLine>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (context) => _AddLineSheet(
      item: item,
      tier: tier,
      existing: existing,
      scannedVariant: scannedVariant,
      scannedSerial: scannedSerial,
    ),
  );
}

class _AddLineSheet extends ConsumerStatefulWidget {
  const _AddLineSheet({
    required this.item,
    required this.tier,
    this.existing,
    this.scannedVariant,
    this.scannedSerial,
  });

  final PosProduct item;
  final PriceTier? tier;
  final CartLine? existing;
  final ProductVariant? scannedVariant;
  final ProductSerial? scannedSerial;

  @override
  ConsumerState<_AddLineSheet> createState() => _AddLineSheetState();
}

class _AddLineSheetState extends ConsumerState<_AddLineSheet> {
  final TextEditingController _quantity = TextEditingController();
  final TextEditingController _price = TextEditingController();
  final TextEditingController _discount = TextEditingController();

  ProductVariant? _variant;
  ProductUnit? _unit;
  String? _batchId;
  String? _batchNumber;
  final List<ProductSerial> _serials = <ProductSerial>[];
  Map<String, dynamic> _custom = <String, dynamic>{};
  List<ProductBatch> _batches = const <ProductBatch>[];
  List<ProductSerial> _availableSerials = const <ProductSerial>[];
  bool _loading = true;

  PosProduct get _item => widget.item;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _variant = existing?.variant ??
        widget.scannedVariant ??
        (_item.variants.length == 1 ? _item.variants.first : null);
    _unit = existing?.unit ?? _item.baseUnit;
    _quantity.text = formatQuantity(existing?.quantity ?? 1);
    _price.text = (existing?.unitPrice ??
            _item.priceFor(tierId: widget.tier?.id, variant: _variant))
        .toString();
    _discount.text =
        existing == null || existing.discount == 0 ? '' : '${existing.discount}';
    _batchId = existing?.batchId;
    _batchNumber = existing?.batchNumber;
    _custom = existing?.customData ?? const <String, dynamic>{};
    if (existing != null) _serials.addAll(existing.serials);
    if (widget.scannedSerial != null &&
        !_serials.any((row) => row.id == widget.scannedSerial!.id)) {
      _serials.add(widget.scannedSerial!);
      _quantity.text = '${_serials.length}';
    }
    _loadOptions();
  }

  @override
  void dispose() {
    _quantity.dispose();
    _price.dispose();
    _discount.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final branch = ref.read(activeBranchProvider);
    if (branch == null) {
      setState(() => _loading = false);
      return;
    }
    final dao = ref.read(catalogDaoProvider);
    final batches = _item.product.hasBatches
        ? await dao.getBatches(_item.id, branch.id)
        : const <ProductBatch>[];
    final serials = _item.product.hasSerials
        ? await dao.getSerials(_item.id, branch.id, status: 'in_stock')
        : const <ProductSerial>[];
    if (!mounted) return;
    setState(() {
      _batches = batches;
      _availableSerials = serials;
      _loading = false;
    });
  }

  void _selectVariant(ProductVariant? variant) {
    setState(() {
      _variant = variant;
      final chosen = parseMoney(_price.text);
      if (widget.existing == null || chosen == null || chosen == 0) {
        _price.text = _item
            .priceFor(tierId: widget.tier?.id, variant: variant)
            .toString();
      }
    });
  }

  void _toggleSerial(ProductSerial serial) {
    setState(() {
      final index = _serials.indexWhere((row) => row.id == serial.id);
      if (index >= 0) {
        _serials.removeAt(index);
      } else {
        _serials.add(serial);
      }
      _quantity.text = _serials.isEmpty ? '1' : '${_serials.length}';
    });
  }

  Future<void> _readScale() async {
    final unit = _unit?.abbreviation ?? _item.product.baseUnit;
    final reading = await showScaleDialog(context, targetUnit: unit);
    if (reading == null) return;
    final converted = reading.valueIn(unit);
    setState(() {
      _quantity.text = formatQuantity(converted);
    });
  }

  void _submit() {
    final price = parseMoney(_price.text);
    final quantity = parseQuantity(_quantity.text);
    final discount = parseMoney(_discount.text) ?? 0;
    if (price == null) {
      showToast(context, 'Enter a valid unit price.', tone: StatusTone.red);
      return;
    }
    if (quantity == null) {
      showToast(context, 'Enter a quantity greater than zero.', tone: StatusTone.red);
      return;
    }
    if (_item.product.hasSerials) {
      final whole = quantity == quantity.roundToDouble();
      if (!whole || _serials.length != quantity.round()) {
        showToast(
          context,
          'Scan ${quantity.round()} serial number(s) for ${_item.name}.',
          tone: StatusTone.red,
        );
        return;
      }
    }
    if (widget.existing == null && _item.product.trackInventory) {
      final available = ref.read(stockIndexProvider).forProduct(
            _item.id,
            variantId: _variant?.id,
          );
      final base = quantity * (_unit?.conversionFactor ?? 1);
      if (base > available + 0.000001) {
        final allowNegative = ref.read(tenantSettingsProvider).allowNegativeStock;
        if (!allowNegative) {
          showToast(
            context,
            'Only ${formatQuantity(available)} ${_item.baseUnit.name} in stock.',
            tone: StatusTone.red,
          );
          return;
        }
      }
    }
    Navigator.of(context).pop(
      CartLine(
        key: widget.existing?.key,
        product: _item.product,
        variant: _variant,
        unit: _unit,
        quantity: quantity,
        unitPrice: price,
        discount: discount,
        taxRule: _item.taxRule,
        batchId: _batchId,
        batchNumber: _batchNumber,
        serials: List<ProductSerial>.unmodifiable(_serials),
        customData: _custom,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fields = ref.watch(customFieldsProvider('order_item')).valueOrNull ??
        const <CustomFieldDefinition>[];
    final activeFields = fields
        .where((field) => field.isActive && field.deletedAt == null)
        .toList(growable: false)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final stock = ref.watch(stockIndexProvider);
    final unit = _unit;
    final serialUnits = _item.product.hasSerials;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.9,
            maxWidth: 620,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _item.name,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontSize: 20),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${_item.product.sku} · '
                            '${formatQuantity(stock.forProduct(_item.id))} '
                            '${_item.product.baseUnit} in stock',
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                      tooltip: 'Close',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_item.variants.isNotEmpty) ...[
                  const FormFieldLabel('Variant'),
                  DropdownButtonFormField<String>(
                    value: _variant?.id,
                    items: [
                      for (final variant in _item.variants)
                        DropdownMenuItem(
                          value: variant.id,
                          child: Text(
                            '${variant.name} · ${formatUgx(variant.defaultPrice)}',
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      ProductVariant? next;
                      for (final variant in _item.variants) {
                        if (variant.id == value) next = variant;
                      }
                      _selectVariant(next);
                    },
                  ),
                  const SizedBox(height: 14),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const FormFieldLabel('Unit'),
                          DropdownButtonFormField<String>(
                            value: unit?.id ?? 'base',
                            items: [
                              for (final option in _item.units)
                                DropdownMenuItem(
                                  value: option.id,
                                  child: Text(
                                    '${option.name} (×${formatQuantity(option.conversionFactor)})',
                                  ),
                                ),
                              if (_item.units.isEmpty)
                                DropdownMenuItem(
                                  value: 'base',
                                  child: Text(_item.product.baseUnit),
                                ),
                            ],
                            onChanged: (value) {
                              ProductUnit? next;
                              for (final option in _item.units) {
                                if (option.id == value) next = option;
                              }
                              setState(() => _unit = next);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FormFieldLabel(
                            serialUnits ? 'Serial count' : 'Quantity',
                          ),
                          TextField(
                            controller: _quantity,
                            enabled: !serialUnits,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                            ],
                            decoration: const InputDecoration(hintText: '1'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _readScale,
                    icon: const Icon(Icons.scale_outlined, size: 18),
                    label: const Text('Read weighing scale'),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const FormFieldLabel('Unit price'),
                          TextField(
                            controller: _price,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                            ],
                            decoration: const InputDecoration(prefixText: 'UGX '),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const FormFieldLabel('Line discount'),
                          TextField(
                            controller: _discount,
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
                if (_item.product.hasBatches && _batches.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const FormFieldLabel('Batch'),
                  DropdownButtonFormField<String?>(
                    value: _batchId,
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('FEFO — first expiry, first out'),
                      ),
                      for (final batch in _batches)
                        DropdownMenuItem<String?>(
                          value: batch.id,
                          child: Text(
                            '${batch.batchNumber} · '
                            '${formatQuantity(stock.forBatch(batch.id))} left'
                            '${batch.expiryDate == null ? '' : ' · expires ${_date(batch.expiryDate!)}'}',
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      ProductBatch? chosen;
                      for (final batch in _batches) {
                        if (batch.id == value) chosen = batch;
                      }
                      setState(() {
                        _batchId = value;
                        _batchNumber = chosen?.batchNumber;
                      });
                    },
                  ),
                ],
                if (_item.product.hasSerials) ...[
                  const SizedBox(height: 16),
                  SectionHeader(
                    title: 'Serial numbers',
                    subtitle: '${_serials.length} selected of '
                        '${_availableSerials.length} available',
                  ),
                  const SizedBox(height: 8),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: LinearProgressIndicator(minHeight: 2),
                    )
                  else if (_availableSerials.isEmpty)
                    const Text(
                      'No serial numbers are in stock for this item yet.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                    )
                  else
                    Container(
                      constraints: const BoxConstraints(maxHeight: 210),
                      decoration: BoxDecoration(
                        color: AppColors.slateTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final serial in _availableSerials)
                            CheckboxListTile(
                              value: _serials.any((row) => row.id == serial.id),
                              onChanged: (_) => _toggleSerial(serial),
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text(
                                serial.serialNumber,
                                style: const TextStyle(fontSize: 13),
                              ),
                              subtitle: serial.imei == null || serial.imei!.isEmpty
                                  ? null
                                  : Text(
                                      'IMEI ${serial.imei}',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                            ),
                        ],
                      ),
                    ),
                ],
                if (activeFields.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const SectionHeader(
                    title: 'Item details',
                    subtitle: 'Fields your business configured for sold items.',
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
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: _loading ? null : _submit,
                  icon: const Icon(Icons.add_shopping_cart_outlined, size: 19),
                  label: Text(widget.existing == null ? 'Add to sale' : 'Update line'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _date(DateTime value) {
    return '${value.day.toString().padLeft(2, '0')}/'
        '${value.month.toString().padLeft(2, '0')}/${value.year}';
  }
}
