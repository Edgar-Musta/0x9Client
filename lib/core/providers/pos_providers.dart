import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/app_database.dart';
import '../documents/document_service.dart';
import '../documents/print_service.dart';
import '../domain/cart_models.dart';
import '../domain/pos_catalog.dart';
import '../domain/tenant_settings.dart';
import '../security/local_credentials.dart';
import '../services/checkout_service.dart';
import '../services/pipeline_service.dart';
import '../services/stock_service.dart';
import 'app_providers.dart';

final catalogDaoProvider = Provider<CatalogDao>(
  (ref) => ref.watch(databaseProvider).catalogDao,
);

final salesDaoProvider = Provider<SalesDao>(
  (ref) => ref.watch(databaseProvider).salesDao,
);

final stockServiceProvider = Provider<StockService>(
  (ref) => StockService(ref.watch(databaseProvider)),
);

final checkoutServiceProvider = Provider<CheckoutService>(
  (ref) => CheckoutService(ref.watch(databaseProvider)),
);

final pipelineServiceProvider = Provider<PipelineService>(
  (ref) => PipelineService(ref.watch(databaseProvider)),
);

final documentServiceProvider = Provider<DocumentService>(
  (ref) => DocumentService(ref.watch(databaseProvider)),
);

final printServiceProvider = Provider<PrintService>(
  (ref) => const PrintService(),
);

final tenantSettingsProvider = Provider<TenantSettings>((ref) {
  return TenantSettings.fromTenant(
    ref.watch(currentTenantProvider).valueOrNull,
  );
});

// ------------------------------------------------------------------- session

/// The signed-in till user. Starts as the owner so a fresh install can trade
/// immediately; a PIN switch verifies against the stored PBKDF2 hash.
final sessionProvider =
    StateNotifierProvider<SessionController, AsyncValue<AppUser?>>((ref) {
  return SessionController(ref.watch(databaseProvider))..load();
});

final currentUserProvider = Provider<AppUser?>(
  (ref) => ref.watch(sessionProvider).valueOrNull,
);

class SessionController extends StateNotifier<AsyncValue<AppUser?>> {
  SessionController(this._db) : super(const AsyncLoading());

  final AppDatabase _db;

  Future<void> load() async {
    try {
      final user = await _db.tenancyDao.getOwner();
      if (mounted) state = AsyncData(user);
    } catch (error, stack) {
      if (mounted) state = AsyncError(error, stack);
    }
  }

  void switchTo(AppUser user) {
    state = AsyncData(user);
  }

  /// Returns true when [pin] matches an active user, and switches to them.
  Future<bool> switchWithPin(String pin) async {
    final trimmed = pin.trim();
    if (trimmed.isEmpty) return false;
    final users = await (_db.select(_db.users)
          ..where((u) => u.deletedAt.isNull() & u.isActive.equals(true)))
        .get();
    for (final user in users) {
      final hash = user.pinHash;
      if (hash == null || hash.isEmpty) continue;
      if (await LocalCredentials.verifySecret(trimmed, hash)) {
        state = AsyncData(user);
        return true;
      }
    }
    return false;
  }
}

// -------------------------------------------------------------------- branch

final selectedBranchIdProvider = StateProvider<String?>((ref) => null);

final activeBranchProvider = Provider<Branch?>((ref) {
  final branches = ref.watch(branchesProvider).valueOrNull ?? const <Branch>[];
  final selectedId = ref.watch(selectedBranchIdProvider);
  if (selectedId != null) {
    for (final branch in branches) {
      if (branch.id == selectedId) return branch;
    }
  }
  for (final branch in branches) {
    if (branch.isMain) return branch;
  }
  return branches.isEmpty ? null : branches.first;
});

// ------------------------------------------------------------------- catalog

final categoriesProvider = StreamProvider<List<ProductCategory>>(
  (ref) => ref.watch(catalogDaoProvider).watchCategories(),
);

final productsProvider = StreamProvider<List<Product>>(
  (ref) => ref.watch(catalogDaoProvider).watchProducts(),
);

final allVariantsProvider = StreamProvider<List<ProductVariant>>(
  (ref) => ref.watch(catalogDaoProvider).watchAllVariants(),
);

final allUnitsProvider = StreamProvider<List<ProductUnit>>(
  (ref) => ref.watch(catalogDaoProvider).watchAllUnits(),
);

final allPricesProvider = StreamProvider<List<ProductPrice>>(
  (ref) => ref.watch(catalogDaoProvider).watchAllPrices(),
);

final customersProvider = StreamProvider<List<Customer>>(
  (ref) => ref.watch(catalogDaoProvider).watchCustomers(),
);

final branchStockProvider = StreamProvider<List<StockBalance>>((ref) {
  final branch = ref.watch(activeBranchProvider);
  if (branch == null) return Stream<List<StockBalance>>.value(const []);
  return ref.watch(catalogDaoProvider).watchStockBalances(branch.id);
});

final stockIndexProvider = Provider<StockIndex>((ref) {
  final rows = ref.watch(branchStockProvider).valueOrNull ?? const <StockBalance>[];
  return StockIndex.from(rows);
});

final defaultTaxRuleProvider = Provider<TaxRule?>((ref) {
  final rules = ref.watch(taxRulesProvider).valueOrNull ?? const <TaxRule>[];
  for (final rule in rules) {
    if (rule.isDefault) return rule;
  }
  return rules.isEmpty ? null : rules.first;
});

final defaultPriceTierProvider = Provider<PriceTier?>((ref) {
  final tiers = ref.watch(priceTiersProvider).valueOrNull ?? const <PriceTier>[];
  for (final tier in tiers) {
    if (tier.isDefault) return tier;
  }
  return tiers.isEmpty ? null : tiers.first;
});

/// The joined catalog the POS grid renders. It waits for every meta-engine
/// stream so a product never appears with a stale price or tax rule.
final posProductsProvider = Provider<AsyncValue<List<PosProduct>>>((ref) {
  final products = ref.watch(productsProvider);
  final variants = ref.watch(allVariantsProvider);
  final units = ref.watch(allUnitsProvider);
  final prices = ref.watch(allPricesProvider);
  final taxes = ref.watch(taxRulesProvider);

  for (final value in <AsyncValue<Object?>>[
    products,
    variants,
    units,
    prices,
    taxes,
  ]) {
    if (value.hasError) {
      return AsyncError(
        value.error ?? StateError('Catalog could not be loaded.'),
        value.stackTrace ?? StackTrace.current,
      );
    }
  }
  if (products.isLoading ||
      variants.isLoading ||
      units.isLoading ||
      prices.isLoading ||
      taxes.isLoading) {
    return const AsyncLoading();
  }
  final rules = taxes.valueOrNull ?? const <TaxRule>[];
  TaxRule? fallback;
  for (final rule in rules) {
    if (rule.isDefault) {
      fallback = rule;
      break;
    }
  }
  fallback ??= rules.isEmpty ? null : rules.first;
  if (fallback == null) {
    return AsyncError(
      StateError('Add a tax rule in Settings before selling.'),
      StackTrace.current,
    );
  }

  final variantsByProduct = <String, List<ProductVariant>>{};
  for (final variant in variants.valueOrNull ?? const <ProductVariant>[]) {
    variantsByProduct.putIfAbsent(variant.productId, () => []).add(variant);
  }
  final unitsByProduct = <String, List<ProductUnit>>{};
  for (final unit in units.valueOrNull ?? const <ProductUnit>[]) {
    unitsByProduct.putIfAbsent(unit.productId, () => []).add(unit);
  }
  final pricesByProduct = <String, List<ProductPrice>>{};
  for (final price in prices.valueOrNull ?? const <ProductPrice>[]) {
    pricesByProduct.putIfAbsent(price.productId, () => []).add(price);
  }
  final rulesById = {for (final rule in rules) rule.id: rule};

  final result = <PosProduct>[];
  for (final product in products.valueOrNull ?? const <Product>[]) {
    final tax = product.taxRuleId == null
        ? fallback
        : (rulesById[product.taxRuleId] ?? fallback);
    result.add(PosProduct(
      product: product,
      variants: variantsByProduct[product.id] ?? const <ProductVariant>[],
      units: unitsByProduct[product.id] ?? const <ProductUnit>[],
      prices: pricesByProduct[product.id] ?? const <ProductPrice>[],
      taxRule: tax,
    ));
  }
  result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return AsyncData(result);
});

// ------------------------------------------------------------------- shifts

final openShiftProvider = StreamProvider<RegisterShift?>((ref) {
  final user = ref.watch(currentUserProvider);
  final branch = ref.watch(activeBranchProvider);
  if (user == null || branch == null) {
    return Stream<RegisterShift?>.value(null);
  }
  return ref.watch(salesDaoProvider).watchShifts(branchId: branch.id).map((rows) {
    for (final shift in rows) {
      if (shift.userId == user.id && shift.status == 'open') return shift;
    }
    return null;
  });
});

final shiftsProvider = StreamProvider<List<RegisterShift>>((ref) {
  final branch = ref.watch(activeBranchProvider);
  return ref
      .watch(salesDaoProvider)
      .watchShifts(branchId: branch?.id);
});

// ---------------------------------------------------------------- order views

final pipelineOrdersProvider = StreamProvider<List<PosOrder>>((ref) {
  final branch = ref.watch(activeBranchProvider);
  return ref
      .watch(salesDaoProvider)
      .watchPipelineOrders(branchId: branch?.id);
});

final heldOrdersProvider = StreamProvider<List<PosOrder>>((ref) {
  final branch = ref.watch(activeBranchProvider);
  return ref.watch(salesDaoProvider).watchHeldOrders(branchId: branch?.id);
});

final salesHistoryProvider = StreamProvider<List<PosOrder>>((ref) {
  final branch = ref.watch(activeBranchProvider);
  return ref
      .watch(salesDaoProvider)
      .watchOrders(branchId: branch?.id, limit: 300);
});

final orderProvider = FutureProvider.family<PosOrder?, String>((ref, id) {
  return ref.watch(salesDaoProvider).getOrder(id);
});

final orderItemsProvider =
    StreamProvider.family<List<OrderItem>, String>((ref, orderId) {
  return ref.watch(salesDaoProvider).watchOrderItems(orderId);
});

final orderPaymentsProvider =
    StreamProvider.family<List<OrderPayment>, String>((ref, orderId) {
  return ref.watch(salesDaoProvider).watchOrderPayments(orderId);
});

final shiftTotalsProvider =
    FutureProvider.family<ShiftTotals, String>((ref, shiftId) {
  return ref.watch(salesDaoProvider).shiftTotals(shiftId);
});

final documentTemplatesForKindProvider =
    Provider.family<List<DocumentTemplate>, String>((ref, kind) {
  final templates = ref.watch(documentTemplatesProvider).valueOrNull ??
      const <DocumentTemplate>[];
  return templates.where((template) => template.kind == kind).toList(growable: false);
});

// --------------------------------------------------------------------- cart

final cartProvider = StateNotifierProvider<CartController, CartState>(
  (ref) => CartController(),
);

class CartController extends StateNotifier<CartState> {
  CartController() : super(const CartState());

  void addLine(CartLine line) {
    final lines = <CartLine>[];
    var merged = false;
    for (final existing in state.lines) {
      final canMerge = !merged &&
          existing.product.id == line.product.id &&
          existing.variant?.id == line.variant?.id &&
          existing.unit?.id == line.unit?.id &&
          existing.batchId == line.batchId &&
          existing.unitPrice == line.unitPrice &&
          existing.taxRule.id == line.taxRule.id &&
          existing.discount == 0 &&
          line.discount == 0 &&
          existing.serials.isEmpty &&
          line.serials.isEmpty;
      if (canMerge) {
        lines.add(existing.copyWith(quantity: existing.quantity + line.quantity));
        merged = true;
      } else {
        lines.add(existing);
      }
    }
    if (!merged) lines.add(line);
    state = state.copyWith(lines: lines);
  }

  void replaceLine(CartLine line) {
    state = state.copyWith(
      lines: [
        for (final existing in state.lines)
          existing.key == line.key ? line : existing,
      ],
    );
  }

  void setQuantity(String key, double quantity) {
    if (quantity <= 0) {
      removeLine(key);
      return;
    }
    state = state.copyWith(
      lines: [
        for (final existing in state.lines)
          existing.key == key
              ? existing.copyWith(quantity: quantity)
              : existing,
      ],
    );
  }

  void removeLine(String key) {
    state = state.copyWith(
      lines: state.lines.where((line) => line.key != key).toList(growable: false),
    );
  }

  void setCustomer(Customer? customer) {
    state = state.copyWith(customer: customer);
  }

  void setTier(PriceTier? tier) {
    state = state.copyWith(tier: tier);
  }

  void setOrderDiscount(int discount) {
    state = state.copyWith(orderDiscount: discount < 0 ? 0 : discount);
  }

  void setNotes(String notes) {
    state = state.copyWith(notes: notes);
  }

  void setUnitSpace(String? unitSpace) {
    state = state.copyWith(unitSpace: unitSpace);
  }

  void setCustomData(Map<String, dynamic> data) {
    state = state.copyWith(customData: data);
  }

  void setQuotation(bool value) {
    state = state.copyWith(isQuotation: value);
  }

  void load({
    required List<CartLine> lines,
    Customer? customer,
    PriceTier? tier,
    String? heldOrderId,
    int orderDiscount = 0,
    String notes = '',
    String? unitSpace,
    Map<String, dynamic> customData = const <String, dynamic>{},
    bool isQuotation = false,
  }) {
    state = CartState(
      lines: lines,
      customer: customer,
      tier: tier,
      orderDiscount: orderDiscount,
      notes: notes,
      unitSpace: unitSpace,
      customData: customData,
      heldOrderId: heldOrderId,
      isQuotation: isQuotation,
    );
  }

  void clear({bool keepCustomer = false, bool keepTier = true}) {
    state = CartState(
      customer: keepCustomer ? state.customer : null,
      tier: keepTier ? state.tier : null,
    );
  }
}
