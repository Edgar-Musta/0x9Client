import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/ui/category_visuals.dart';
import '../../shared/ui/widgets.dart';
import 'customer_form.dart';
import 'product_editor_screen.dart';

class CatalogScreen extends ConsumerStatefulWidget {
  const CatalogScreen({super.key});

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  int _tab = 0;
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final branch = ref.watch(activeBranchProvider);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Catalog'),
            Text(
              branch?.name ?? 'This branch',
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: () => _add(context),
              icon: const Icon(Icons.add, size: 18),
              label: Text(
                _tab == 0
                    ? 'Product'
                    : _tab == 1
                        ? 'Category'
                        : 'Customer',
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(92),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: _tab == 0
                        ? 'Search products, SKU or barcode'
                        : _tab == 1
                            ? 'Search categories'
                            : 'Search customers by name or phone',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close, size: 18),
                          ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final entry in const [
                      (0, 'Products'),
                      (1, 'Categories'),
                      (2, 'Customers'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(entry.$2),
                          selected: _tab == entry.$1,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _tab = entry.$1),
                          selectedColor: AppColors.ink,
                          backgroundColor: AppColors.surface,
                          labelStyle: TextStyle(
                            color: _tab == entry.$1
                                ? Colors.white
                                : AppColors.inkSoft,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
      body: switch (_tab) {
        0 => _ProductsTab(query: _search.text.trim().toLowerCase()),
        1 => _CategoriesTab(query: _search.text.trim().toLowerCase()),
        _ => _CustomersTab(query: _search.text.trim().toLowerCase()),
      },
    );
  }

  Future<void> _add(BuildContext context) async {
    switch (_tab) {
      case 0:
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const ProductEditorScreen(),
          ),
        );
        break;
      case 1:
        await _showCategoryDialog(context, ref);
        break;
      default:
        await showCustomerForm(context, ref);
    }
  }
}

// ------------------------------------------------------------------- products

class _ProductsTab extends ConsumerWidget {
  const _ProductsTab({required this.query});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final productsAsync = ref.watch(productsProvider);
    final categories =
        ref.watch(categoriesProvider).valueOrNull ?? const <ProductCategory>[];
    final stock = ref.watch(stockIndexProvider);
    final prices = ref.watch(allPricesProvider).valueOrNull ?? const <ProductPrice>[];
    final defaultTier = ref.watch(defaultPriceTierProvider);

    Map<String, String> categoryNames = {
      for (final category in categories) category.id: category.name,
    };

    return productsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => Padding(
        padding: const EdgeInsets.all(20),
        child: EmptyState(
          icon: Icons.error_outline,
          title: 'The catalog could not load',
          message: '$error',
        ),
      ),
      data: (rows) {
        final filtered = rows.where((product) {
          if (query.isEmpty) return true;
          return product.name.toLowerCase().contains(query) ||
              product.sku.toLowerCase().contains(query) ||
              (product.barcode ?? '').toLowerCase().contains(query);
        }).toList(growable: false);
        if (filtered.isEmpty) {
          return const EmptyState(
            icon: Icons.inventory_2_outlined,
            title: 'No products yet',
            message:
                'Add your first product. Categories, units, batches, serials, '
                'recipes and tier prices all live in the product editor.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: filtered.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final product = filtered[index];
            final onHand = stock.forProduct(product.id);
            final tierPrice = defaultTier == null
                ? null
                : prices
                    .where((row) =>
                        row.productId == product.id &&
                        row.priceTierId == defaultTier.id &&
                        row.deletedAt == null)
                    .firstOrNull
                    ?.price;
            return SurfaceCard(
              padding: const EdgeInsets.all(12),
              child: InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProductEditorScreen(productId: product.id),
                  ),
                ),
                child: Row(
                  children: [
                    IconBadge(
                      icon: categoryIcon(product.productType),
                      background: AppColors.slateTint,
                      foreground: AppColors.inkSoft,
                      size: 44,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  product.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (!product.isActive) ...[
                                const SizedBox(width: 6),
                                const StatusPill(
                                  label: 'Off',
                                  tone: StatusTone.neutral,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              product.sku,
                              if (product.categoryId != null)
                                categoryNames[product.categoryId] ?? '',
                              if (product.hasBatches) 'Batches',
                              if (product.hasSerials) 'Serials',
                            ].where((part) => part.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatUgx(tierPrice ?? product.defaultPrice),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        if (product.trackInventory)
                          Text(
                            '${formatQuantity(onHand)} ${product.baseUnit}',
                            style: TextStyle(
                              color: onHand <= product.reorderLevel
                                  ? AppColors.amberInk
                                  : AppColors.muted,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right,
                        size: 18, color: AppColors.muted),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ----------------------------------------------------------------- categories

class _CategoriesTab extends ConsumerWidget {
  const _CategoriesTab({required this.query});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final products = ref.watch(productsProvider).valueOrNull ?? const <Product>[];
    return categoriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => Padding(
        padding: const EdgeInsets.all(20),
        child: EmptyState(
          icon: Icons.error_outline,
          title: 'Categories could not load',
          message: '$error',
        ),
      ),
      data: (rows) {
        final filtered = rows
            .where((category) =>
                query.isEmpty || category.name.toLowerCase().contains(query))
            .toList(growable: false);
        if (filtered.isEmpty) {
          return const EmptyState(
            icon: Icons.category_outlined,
            title: 'No categories yet',
            message:
                'Categories group products on the till. They are tenant data, '
                'not a fixed list.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: filtered.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final category = filtered[index];
            final count =
                products.where((p) => p.categoryId == category.id).length;
            return SurfaceCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: category.color == null
                          ? AppColors.slateTint
                          : colorFromHex(category.color!,
                                  fallback: AppColors.ink)
                              .withAlpha(28),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.category_outlined,
                      size: 19,
                      color: category.color == null
                          ? AppColors.inkSoft
                          : colorFromHex(category.color!,
                              fallback: AppColors.ink),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          category.name,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [
                            '$count product${count == 1 ? '' : 's'}',
                            if ((category.code ?? '').isNotEmpty)
                              category.code!,
                            if (!category.isActive) 'hidden',
                          ].join(' · '),
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () =>
                        _showCategoryDialog(context, ref, existing: category),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: 'Edit',
                  ),
                  IconButton(
                    onPressed: () async {
                      final confirmed = await confirmAction(
                        context,
                        title: 'Delete ${category.name}?',
                        message:
                            'Products in this category stay in the catalog and '
                            'become uncategorised.',
                        confirmLabel: 'Delete',
                      );
                      if (!confirmed) return;
                      await ref
                          .read(catalogDaoProvider)
                          .deleteCategory(category.id);
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    tooltip: 'Delete',
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

Future<void> _showCategoryDialog(
  BuildContext context,
  WidgetRef ref, {
  ProductCategory? existing,
}) async {
  final tenant = ref.read(currentTenantProvider).valueOrNull;
  if (tenant == null) return;
  final name = TextEditingController(text: existing?.name ?? '');
  final code = TextEditingController(text: existing?.code ?? '');
  final color = TextEditingController(text: existing?.color ?? '');
  final sort = TextEditingController(text: '${existing?.sortOrder ?? 0}');
  var active = existing?.isActive ?? true;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(existing == null ? 'New category' : 'Edit category'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FormFieldLabel('Name'),
                TextField(controller: name, autofocus: true),
                const SizedBox(height: 10),
                const FormFieldLabel('Code'),
                TextField(controller: code),
                const SizedBox(height: 10),
                const FormFieldLabel('Colour (hex)'),
                TextField(
                  controller: color,
                  decoration: const InputDecoration(hintText: '#2E7D32'),
                ),
                const SizedBox(height: 10),
                const FormFieldLabel('Sort order'),
                TextField(
                  controller: sort,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  value: active,
                  onChanged: (value) =>
                      setDialogState(() => active = value),
                  title: const Text('Show on the till'),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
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
    ),
  );
  if (confirmed != true) return;
  try {
    await ref.read(catalogDaoProvider).saveCategory(
          id: existing?.id,
          tenantId: tenant.id,
          name: name.text,
          code: code.text,
          color: color.text.trim().isEmpty ? null : color.text.trim(),
          sortOrder: int.tryParse(sort.text) ?? 0,
          isActive: active,
        );
  } catch (error) {
    if (context.mounted) {
      showToast(context, '$error', tone: StatusTone.red);
    }
  }
}

// ------------------------------------------------------------------ customers

class _CustomersTab extends ConsumerWidget {
  const _CustomersTab({required this.query});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customersAsync = ref.watch(customersProvider);
    return customersAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => Padding(
        padding: const EdgeInsets.all(20),
        child: EmptyState(
          icon: Icons.error_outline,
          title: 'Customers could not load',
          message: '$error',
        ),
      ),
      data: (rows) {
        final filtered = rows.where((customer) {
          if (query.isEmpty) return true;
          return customer.name.toLowerCase().contains(query) ||
              (customer.phone ?? '').toLowerCase().contains(query) ||
              (customer.email ?? '').toLowerCase().contains(query);
        }).toList(growable: false);
        if (filtered.isEmpty) {
          return const EmptyState(
            icon: Icons.people_outline,
            title: 'No customers yet',
            message:
                'Customers are optional for a cash sale, but a credit sale, '
                'loyalty redemption or refund history needs one.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: filtered.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final customer = filtered[index];
            return SurfaceCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 21,
                    backgroundColor: AppColors.slateTint,
                    child: Text(
                      customer.name.isEmpty
                          ? '?'
                          : String.fromCharCode(customer.name.runes.first)
                              .toUpperCase(),
                      style: const TextStyle(
                        color: AppColors.inkSoft,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          customer.name,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [
                            if ((customer.phone ?? '').isNotEmpty)
                              customer.phone!,
                            '${formatPoints(customer.loyaltyPoints)} pts',
                            if (customer.creditLimit > 0)
                              'Limit ${formatUgx(customer.creditLimit)}',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => _adjustPoints(context, ref, customer),
                    icon: const Icon(Icons.stars_outlined, size: 19),
                    tooltip: 'Adjust points',
                  ),
                  IconButton(
                    onPressed: () =>
                        showCustomerForm(context, ref, existing: customer),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: 'Edit',
                  ),
                  IconButton(
                    onPressed: () async {
                      final confirmed = await confirmAction(
                        context,
                        title: 'Delete ${customer.name}?',
                        message:
                            'Past sales keep their record. The customer is hidden '
                            'from the till from now on.',
                        confirmLabel: 'Delete',
                      );
                      if (!confirmed) return;
                      await ref
                          .read(catalogDaoProvider)
                          .deleteCustomer(customer.id);
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    tooltip: 'Delete',
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _adjustPoints(
    BuildContext context,
    WidgetRef ref,
    Customer customer,
  ) async {
    final controller = TextEditingController();
    var add = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Adjust loyalty points'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${customer.name} has ${formatPoints(customer.loyaltyPoints)} points.',
                  style: const TextStyle(
                    color: AppColors.inkSoft,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Add')),
                    ButtonSegment(value: false, label: Text('Remove')),
                  ],
                  selected: {add},
                  onSelectionChanged: (value) =>
                      setDialogState(() => add = value.first),
                ),
                const SizedBox(height: 12),
                const FormFieldLabel('Points'),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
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
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    final points = double.tryParse(controller.text.trim()) ?? 0;
    if (points <= 0) return;
    try {
      await ref.read(catalogDaoProvider).adjustLoyaltyPoints(
            customerId: customer.id,
            points: add ? points : -points,
          );
    } catch (error) {
      if (context.mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }
}
