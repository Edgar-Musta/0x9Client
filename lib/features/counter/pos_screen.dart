import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/domain/barcode_buffer.dart';
import '../../core/domain/cart_models.dart';
import '../../core/domain/pos_catalog.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../core/services/checkout_service.dart';
import '../../core/sync/sync_controller.dart';
import '../../shared/format/money.dart';
import '../../shared/forms/dynamic_form_builder.dart';
import '../../shared/ui/category_visuals.dart';
import '../../shared/ui/widgets.dart';
import '../orders/document_actions.dart';
import '../shifts/shift_dialogs.dart';
import 'add_line_sheet.dart';
import 'camera_scanner.dart';
import 'customer_picker.dart';
import 'holds_sheet.dart';
import 'payment_sheet.dart';
import 'user_switch.dart';

class CounterScreen extends ConsumerStatefulWidget {
  const CounterScreen({super.key});

  @override
  ConsumerState<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends ConsumerState<CounterScreen> {
  final TextEditingController _search = TextEditingController();
  final FocusNode _scanFocus = FocusNode();
  final BarcodeBuffer _buffer = BarcodeBuffer(minLength: 5);
  String? _categoryId;

  @override
  void dispose() {
    _search.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  List<WorkflowStage> get _stages {
    final rows = ref
            .read(workflowStagesProvider)
            .valueOrNull ??
        const <WorkflowStage>[];
    final active = rows
        .where((stage) => stage.isActive && stage.deletedAt == null)
        .toList(growable: false)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return active;
  }

  WorkflowStage? _initialStage() {
    for (final stage in _stages) {
      if (stage.isInitial) return stage;
    }
    return _stages.isEmpty ? null : _stages.first;
  }

  WorkflowStage? _paidStage() {
    for (final stage in _stages) {
      if (stage.isTerminalPaid) return stage;
    }
    return null;
  }

  void _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    if (FocusManager.instance.primaryFocus != _scanFocus) return;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final completed = _buffer.add('\n');
      if (completed != null) _handleCode(completed);
      return;
    }
    final character = event.character;
    if (character == null || character.length != 1) return;
    final completed = _buffer.add(character);
    if (completed != null) _handleCode(completed);
  }

  Future<void> _handleCode(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    final dao = ref.read(catalogDaoProvider);
    var match = await dao.findByBarcode(code);
    ProductSerial? serial;
    if (match == null) {
      serial = await dao.findSerialByCode(code);
      if (serial != null) {
        match = await dao.findByBarcode(serial.serialNumber);
      }
    }
    if (match == null && serial == null) {
      if (!mounted) return;
      showToast(context, 'No product matches “$code”.', tone: StatusTone.amber);
      return;
    }
    final products = ref.read(posProductsProvider).valueOrNull ?? const <PosProduct>[];
    PosProduct? item;
    if (match != null) {
      for (final candidate in products) {
        if (candidate.id == match.product.id) {
          item = candidate;
          break;
        }
      }
    } else if (serial != null) {
      for (final candidate in products) {
        if (candidate.id == serial.productId) {
          item = candidate;
          break;
        }
      }
    }
    if (item == null) {
      if (!mounted) return;
      showToast(context, 'That item is not active on this till.',
          tone: StatusTone.amber);
      return;
    }
    final fields = ref.read(customFieldsProvider('order_item')).valueOrNull ??
        const <CustomFieldDefinition>[];
    final simple = item.variants.length <= 1 &&
        item.units.where((unit) => !unit.isBase).isEmpty &&
        !item.product.hasBatches &&
        !item.product.hasSerials &&
        fields.isEmpty;
    final variant = match?.variant ??
        (item.variants.length == 1 ? item.variants.first : null);
    if (simple) {
      final tier = ref.read(cartProvider).tier;
      ref.read(cartProvider.notifier).addLine(
            CartLine(
              product: item.product,
              variant: variant,
              unit: item.baseUnit,
              quantity: 1,
              unitPrice: item.priceFor(tierId: tier?.id, variant: variant),
              taxRule: item.taxRule,
            ),
          );
      if (mounted) {
        showToast(context, '${item.name} added.', tone: StatusTone.green);
      }
      return;
    }
    if (!mounted) return;
    final line = await showAddLineSheet(
      context,
      item: item,
      tier: ref.read(cartProvider).tier,
      scannedVariant: variant,
      scannedSerial: serial,
    );
    if (line != null) {
      ref.read(cartProvider.notifier).addLine(line);
    }
  }

  Future<void> _scanWithCamera() async {
    final code = await showCameraScanner(context);
    if (code == null) return;
    await _handleCode(code);
  }

  Future<void> _openProduct(PosProduct item) async {
    final line = await showAddLineSheet(
      context,
      item: item,
      tier: ref.read(cartProvider).tier,
    );
    if (line == null) return;
    ref.read(cartProvider.notifier).addLine(line);
  }

  Future<void> _editLine(CartLine line) async {
    final products =
        ref.read(posProductsProvider).valueOrNull ?? const <PosProduct>[];
    PosProduct? item;
    for (final candidate in products) {
      if (candidate.id == line.product.id) {
        item = candidate;
        break;
      }
    }
    if (item == null) {
      if (mounted) {
        showToast(context, 'That product is no longer on this till.',
            tone: StatusTone.red);
      }
      return;
    }
    final updated = await showAddLineSheet(
      context,
      item: item,
      tier: ref.read(cartProvider).tier,
      existing: line,
    );
    if (updated != null) {
      ref.read(cartProvider.notifier).replaceLine(updated);
    }
  }

  Future<void> _chooseCustomer() async {
    final selection = await showCustomerPicker(
      context,
      ref,
      current: ref.read(cartProvider).customer,
    );
    if (!selection.confirmed) return;
    ref.read(cartProvider.notifier).setCustomer(selection.customer);
  }

  Future<void> _hold() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    final shift = await ensureOpenShift(context, ref);
    if (shift == null) return;
    final user = ref.read(currentUserProvider);
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    if (user == null || tenant == null) return;
    try {
      final result = await ref.read(checkoutServiceProvider).holdCart(
            cart: cart,
            shift: shift,
            user: user,
            tenant: tenant,
          );
      if (!mounted) return;
      ref.read(cartProvider.notifier).clear();
      showToast(context, 'Basket ${result.orderNumber} held.',
          tone: StatusTone.green);
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    }
  }

  Future<void> _sendToPipeline() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    final stages = _stages
        .where((stage) => !stage.isTerminalPaid)
        .toList(growable: false);
    if (stages.isEmpty) {
      showToast(context, 'Configure a workflow stage first.',
          tone: StatusTone.red);
      return;
    }
    final stage = await _pickStage(stages, title: 'Send to the pipeline');
    if (stage == null) return;
    final shift = await ensureOpenShift(context, ref);
    if (shift == null) return;
    final user = ref.read(currentUserProvider);
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    if (user == null || tenant == null) return;
    try {
      final result = await ref.read(checkoutServiceProvider).sendToPipeline(
            cart: cart,
            shift: shift,
            user: user,
            tenant: tenant,
            stage: stage,
            allowNegativeStock: ref.read(tenantSettingsProvider).allowNegativeStock,
            isInitialStage: stage.isInitial,
          );
      if (!mounted) return;
      ref.read(cartProvider.notifier).clear();
      showToast(context, '${result.orderNumber} moved to ${stage.name}.',
          tone: StatusTone.green);
      if (result.printTicket) {
        await printKitchenTicket(context, ref, orderId: result.orderId);
      }
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    }
  }

  Future<void> _charge() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    if (cart.isQuotation) {
      await _saveQuotation();
      return;
    }
    final user = ref.read(currentUserProvider);
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final initial = _initialStage();
    final paid = _paidStage();
    if (user == null || tenant == null) return;
    if (initial == null || paid == null) {
      showToast(
        context,
        'Add an initial and a paid stage in Settings → Workflow before selling.',
        tone: StatusTone.red,
      );
      return;
    }
    final shift = await ensureOpenShift(context, ref);
    if (shift == null) return;
    final tenders = await showPaymentSheet(
      context,
      ref,
      due: cart.pricing.total,
      customer: cart.customer,
    );
    if (tenders == null || !mounted) return;
    try {
      final settings = ref.read(tenantSettingsProvider);
      final result = await ref.read(checkoutServiceProvider).checkout(
            cart: cart,
            shift: shift,
            user: user,
            tenant: tenant,
            initialStage: initial,
            paidStage: paid,
            tenders: tenders,
            allowNegativeStock: settings.allowNegativeStock,
            loyaltyPointValue: settings.loyaltyPointValue,
          );
      if (!mounted) return;
      ref.read(cartProvider.notifier).clear();
      if (settings.autoPrintReceipt) {
        await printDefaultReceipt(context, ref, orderId: result.orderId);
      }
      if (result.printTicket) {
        await printKitchenTicket(context, ref, orderId: result.orderId);
      }
      if (mounted) await _showSaleComplete(result);
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    }
  }

  Future<void> _saveQuotation() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    final user = ref.read(currentUserProvider);
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    final branch = ref.read(activeBranchProvider);
    final initial = _initialStage();
    if (user == null || tenant == null || branch == null) return;
    if (initial == null) {
      showToast(context, 'Configure an initial workflow stage first.',
          tone: StatusTone.red);
      return;
    }
    try {
      final result = await ref.read(checkoutServiceProvider).saveQuotation(
            cart: cart,
            user: user,
            tenant: tenant,
            branch: branch,
            initialStage: initial,
          );
      if (!mounted) return;
      ref.read(cartProvider.notifier).clear();
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Quotation saved'),
          content: Text(
            '${result.orderNumber} · ${formatUgx(result.total)}\n\n'
            'No stock moved and no payment was taken.',
            style: const TextStyle(color: AppColors.inkSoft, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
                printOrderDocument(
                  context,
                  ref,
                  orderId: result.orderId,
                  kind: 'quotation_a4',
                );
              },
              child: const Text('Print quotation'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    }
  }

  Future<void> _showSaleComplete(CheckoutResult result) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: AppColors.greenInk),
            SizedBox(width: 8),
            Text('Sale complete'),
          ],
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                result.orderNumber,
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                formatUgx(result.total),
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              if (result.changeDue > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.greenTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.currency_exchange,
                          size: 18, color: AppColors.greenInk),
                      const SizedBox(width: 8),
                      Text(
                        'Change ${formatUgx(result.changeDue)}',
                        style: const TextStyle(
                          color: AppColors.greenInk,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (result.balanceDue > 0) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.amberTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${formatUgx(result.balanceDue)} remains on the customer account.',
                    style: const TextStyle(
                      color: AppColors.amberInk,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('New sale'),
          ),
          OutlinedButton(
            onPressed: () {
              Navigator.of(context).pop();
              showDocumentActions(
                context,
                ref,
                orderId: result.orderId,
                orderType: 'sale',
              );
            },
            child: const Text('Documents'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              printDefaultReceipt(context, ref, orderId: result.orderId);
            },
            child: const Text('Print receipt'),
          ),
        ],
      ),
    );
  }

  Future<WorkflowStage?> _pickStage(
    List<WorkflowStage> stages, {
    required String title,
  }) {
    return showDialog<WorkflowStage>(
      context: context,
      builder: (context) => SimpleDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(title),
        children: [
          for (final stage in stages)
            ListTile(
              leading: IconBadge(
                icon: Icons.account_tree_outlined,
                background: ToneColors.of(toneForStageColor(stage.color)).background,
                foreground: ToneColors.of(toneForStageColor(stage.color)).foreground,
                size: 38,
              ),
              title: Text(stage.name),
              subtitle: stage.isInitial ? const Text('Starting stage') : null,
              onTap: () => Navigator.of(context).pop(stage),
            ),
        ],
      ),
    );
  }

  Future<void> _clearCart() async {
    if (ref.read(cartProvider).isEmpty) return;
    final confirmed = await confirmAction(
      context,
      title: 'Clear this sale?',
      message: 'Every line in the current basket will be removed.',
      confirmLabel: 'Clear',
    );
    if (confirmed) ref.read(cartProvider.notifier).clear();
  }

  Future<void> _switchBranch(String id) async {
    final cart = ref.read(cartProvider);
    if (!cart.isEmpty) {
      final confirmed = await confirmAction(
        context,
        title: 'Change branch?',
        message:
            'The current basket belongs to the branch you leave. It will be cleared.',
        confirmLabel: 'Change branch',
        destructive: false,
      );
      if (!confirmed) return;
      ref.read(cartProvider.notifier).clear();
    }
    ref.read(selectedBranchIdProvider.notifier).state = id;
  }

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    final branches = ref.watch(branchesProvider).valueOrNull ?? const <Branch>[];
    final branch = ref.watch(activeBranchProvider);
    final cart = ref.watch(cartProvider);
    final products = ref.watch(posProductsProvider);
    final categories = ref.watch(categoriesProvider).valueOrNull ?? const <ProductCategory>[];
    final shift = ref.watch(openShiftProvider).valueOrNull;
    final user = ref.watch(currentUserProvider);
    final tier = cart.tier ??
        ref.watch(defaultPriceTierProvider) ??
        (ref.watch(priceTiersProvider).valueOrNull?.isEmpty ?? true
            ? null
            : ref.watch(priceTiersProvider).valueOrNull!.first);
    final tiers = ref.watch(priceTiersProvider).valueOrNull ?? const <PriceTier>[];
    final productTerm = ref.watch(termProvider('product')).toLowerCase();

    if (cart.tier == null && tier != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(cartProvider.notifier).setTier(tier);
      });
    }

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 66,
        titleSpacing: 16,
        title: Row(
          children: [
            const BrandMark(size: 30),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    tenant?.name ?? '0x9POS',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15.5),
                  ),
                  if (branches.length > 1)
                    DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: branch?.id,
                        isDense: true,
                        isExpanded: true,
                        icon: const Icon(Icons.expand_more, size: 15),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                        items: [
                          for (final option in branches)
                            DropdownMenuItem(
                              value: option.id,
                              child: Text(option.name,
                                  overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) _switchBranch(value);
                        },
                      ),
                    )
                  else
                    Text(
                      branch?.name ?? '',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          _SyncPill(),
          const SizedBox(width: 4),
          TextButton.icon(
            onPressed: () async {
              final current = ref.read(openShiftProvider).valueOrNull;
              if (current == null) {
                await ensureOpenShift(context, ref);
              } else {
                await showShiftReport(context, ref, current);
              }
            },
            icon: Icon(
              shift == null ? Icons.play_circle_outline : Icons.point_of_sale_outlined,
              size: 18,
              color: shift == null ? AppColors.amberInk : AppColors.greenInk,
            ),
            label: Text(
              shift == null ? 'Open till' : 'Shift open',
              style: TextStyle(
                color: shift == null ? AppColors.amberInk : AppColors.greenInk,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () => showUserSwitch(context, ref),
            icon: const Icon(Icons.badge_outlined, size: 18),
            label: Text(
              user?.name.split(' ').first ?? 'User',
              style: const TextStyle(fontSize: 12),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: KeyboardListener(
        focusNode: _scanFocus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 980;
              final catalog = _CatalogPane(
                products: products,
                categories: categories,
                categoryId: _categoryId,
                search: _search,
                productTerm: productTerm,
                stock: ref.watch(stockIndexProvider),
                tier: tier,
                onCategory: (id) => setState(() => _categoryId = id),
                onSearch: () => setState(() {}),
                onBarcode: _handleCode,
                onCamera: cameraScanningSupported ? _scanWithCamera : null,
                onProduct: _openProduct,
              );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: catalog),
                    Container(
                      width: 420,
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        border: Border(left: BorderSide(color: AppColors.border)),
                      ),
                      child: _CartPane(
                        tiers: tiers,
                        onCustomer: _chooseCustomer,
                        onEdit: _editLine,
                        onHold: _hold,
                        onSend: _sendToPipeline,
                        onCharge: _charge,
                        onQuotation: _saveQuotation,
                        onClear: _clearCart,
                        onHolds: () => showHeldOrders(context, ref),
                      ),
                    ),
                  ],
                );
              }
              return Stack(
                children: [
                  catalog,
                  if (!cart.isEmpty)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: _CartSummaryBar(
                        cart: cart,
                        onOpen: () => _openCartSheet(context),
                        onCharge: _charge,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _openCartSheet(BuildContext context) {
    final tiers = ref.read(priceTiersProvider).valueOrNull ?? const <PriceTier>[];
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.9,
        child: _CartPane(
          tiers: tiers,
          compact: true,
          onCustomer: _chooseCustomer,
          onEdit: _editLine,
          onHold: _hold,
          onSend: _sendToPipeline,
          onCharge: _charge,
          onQuotation: _saveQuotation,
          onClear: _clearCart,
          onHolds: () => showHeldOrders(context, ref),
        ),
      ),
    );
  }
}

class _CatalogPane extends ConsumerWidget {
  const _CatalogPane({
    required this.products,
    required this.categories,
    required this.categoryId,
    required this.search,
    required this.productTerm,
    required this.stock,
    required this.tier,
    required this.onCategory,
    required this.onSearch,
    required this.onBarcode,
    required this.onCamera,
    required this.onProduct,
  });

  final AsyncValue<List<PosProduct>> products;
  final List<ProductCategory> categories;
  final String? categoryId;
  final TextEditingController search;
  final String productTerm;
  final StockIndex stock;
  final PriceTier? tier;
  final ValueChanged<String?> onCategory;
  final VoidCallback onSearch;
  final ValueChanged<String> onBarcode;
  final VoidCallback? onCamera;
  final ValueChanged<PosProduct> onProduct;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = search.text.trim().toLowerCase();
    final all = products.valueOrNull ?? const <PosProduct>[];
    final filtered = all.where((item) {
      if (categoryId != null && item.product.categoryId != categoryId) {
        return false;
      }
      if (query.isEmpty) return true;
      if (item.name.toLowerCase().contains(query) ||
          item.product.sku.toLowerCase().contains(query) ||
          (item.product.barcode ?? '').toLowerCase().contains(query)) {
        return true;
      }
      for (final variant in item.variants) {
        if (variant.name.toLowerCase().contains(query) ||
            variant.sku.toLowerCase().contains(query) ||
            (variant.barcode ?? '').toLowerCase().contains(query)) {
          return true;
        }
      }
      return false;
    }).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: search,
                  onChanged: (_) => onSearch(),
                  onSubmitted: (value) {
                    if (value.trim().length >= 5) onBarcode(value.trim());
                  },
                  decoration: InputDecoration(
                    hintText: 'Search $productTerm, SKU or scan a barcode',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (search.text.isNotEmpty)
                          IconButton(
                            onPressed: () {
                              search.clear();
                              onSearch();
                            },
                            icon: const Icon(Icons.close, size: 18),
                            tooltip: 'Clear',
                          ),
                        if (onCamera != null)
                          IconButton(
                            onPressed: onCamera,
                            icon: const Icon(Icons.qr_code_scanner_outlined,
                                size: 20),
                            tooltip: 'Scan with the camera',
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _CategoryChip(
                label: 'All',
                selected: categoryId == null,
                onTap: () => onCategory(null),
              ),
              for (final category in categories)
                _CategoryChip(
                  label: category.name,
                  selected: categoryId == category.id,
                  color: category.color == null
                      ? null
                      : colorFromHex(category.color!, fallback: AppColors.ink),
                  onTap: () => onCategory(category.id),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: products.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stack) => Padding(
              padding: const EdgeInsets.all(20),
              child: EmptyState(
                icon: Icons.inventory_2_outlined,
                title: 'The catalog is not ready',
                message: '$error',
              ),
            ),
            data: (_) => filtered.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: EmptyState(
                      icon: Icons.search_off_outlined,
                      title: 'Nothing matches',
                      message:
                          'Try another search, or add products in the Catalog tab.',
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 210,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.08,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      return _ProductTile(
                        item: item,
                        stock: stock.forProduct(item.id),
                        price: item.priceFor(tierId: tier?.id),
                        onTap: () => onProduct(item),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: AppColors.ink,
        backgroundColor: AppColors.surface,
        side: BorderSide(color: selected ? AppColors.ink : AppColors.border),
        labelStyle: TextStyle(
          color: selected ? Colors.white : AppColors.inkSoft,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        avatar: color == null
            ? null
            : CircleAvatar(backgroundColor: color, radius: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.item,
    required this.stock,
    required this.price,
    required this.onTap,
  });

  final PosProduct item;
  final double stock;
  final int price;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final low = item.product.trackInventory && stock <= item.product.reorderLevel;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: AppColors.slateTint,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      categoryIcon(item.product.productType),
                      size: 17,
                      color: AppColors.inkSoft,
                    ),
                  ),
                  const Spacer(),
                  if (item.product.trackInventory)
                    StatusPill(
                      label: '${formatQuantity(stock)} ${item.product.baseUnit}',
                      tone: stock <= 0
                          ? StatusTone.red
                          : low
                              ? StatusTone.amber
                              : StatusTone.neutral,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                formatUgx(price),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartPane extends ConsumerWidget {
  const _CartPane({
    required this.tiers,
    required this.onCustomer,
    required this.onEdit,
    required this.onHold,
    required this.onSend,
    required this.onCharge,
    required this.onQuotation,
    required this.onClear,
    required this.onHolds,
    this.compact = false,
  });

  final List<PriceTier> tiers;
  final VoidCallback onCustomer;
  final ValueChanged<CartLine> onEdit;
  final VoidCallback onHold;
  final VoidCallback onSend;
  final VoidCallback onCharge;
  final VoidCallback onQuotation;
  final VoidCallback onClear;
  final VoidCallback onHolds;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final pricing = cart.pricing;
    final fields = ref.watch(customFieldsProvider('order')).valueOrNull ??
        const <CustomFieldDefinition>[];
    final activeFields = fields
        .where((field) => field.isActive && field.deletedAt == null)
        .toList(growable: false)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final unitSpaceTerm = ref.watch(termProvider('unit_space'));
    final held = ref.watch(heldOrdersProvider).valueOrNull?.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cart.isQuotation ? 'New quotation' : 'Current sale',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      '${pricing.itemCount} line${pricing.itemCount == 1 ? '' : 's'} · '
                      '${formatQuantity(pricing.quantityTotal)} units',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (held > 0)
                TextButton.icon(
                  onPressed: onHolds,
                  icon: const Icon(Icons.pause_circle_outline, size: 17),
                  label: Text('$held held'),
                ),
              IconButton(
                onPressed: onClear,
                icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                tooltip: 'Clear sale',
              ),
              if (compact)
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                  tooltip: 'Close',
                ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              _CustomerRow(customer: cart.customer, onTap: onCustomer),
              const SizedBox(height: 10),
              if (tiers.isNotEmpty)
                Row(
                  children: [
                    const Text(
                      'Price tier',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: cart.tier?.id,
                        isDense: true,
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        items: [
                          for (final tier in tiers)
                            DropdownMenuItem(
                              value: tier.id,
                              child: Text(tier.name),
                            ),
                        ],
                        onChanged: (value) {
                          PriceTier? chosen;
                          for (final tier in tiers) {
                            if (tier.id == value) chosen = tier;
                          }
                          ref.read(cartProvider.notifier).setTier(chosen);
                        },
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 6),
              if (pricing.lines.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 30),
                  child: Column(
                    children: [
                      Icon(
                        Icons.shopping_bag_outlined,
                        size: 34,
                        color: AppColors.borderStrong,
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Tap a product to start this sale',
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final line in pricing.lines) ...[
                  _CartLineTile(
                    line: line,
                    onEdit: () => onEdit(line.line),
                    onRemove: () =>
                        ref.read(cartProvider.notifier).removeLine(line.line.key),
                    onQuantity: (quantity) => ref
                        .read(cartProvider.notifier)
                        .setQuantity(line.line.key, quantity),
                  ),
                  const SizedBox(height: 8),
                ],
              const SizedBox(height: 6),
              _OrderExtras(
                key: ValueKey('extras-${cart.heldOrderId ?? 'new'}'),
                cart: cart,
                fields: activeFields,
                unitSpaceLabel: unitSpaceTerm,
              ),
              const SizedBox(height: 10),
              _Totals(pricing: pricing, orderDiscount: cart.orderDiscount,
                  onOrderDiscount: (value) =>
                      ref.read(cartProvider.notifier).setOrderDiscount(value)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: pricing.lines.isEmpty ? null : onHold,
                      icon: const Icon(Icons.pause_circle_outline, size: 18),
                      label: const Text('Hold'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: pricing.lines.isEmpty ? null : onSend,
                      icon: const Icon(Icons.alt_route_outlined, size: 18),
                      label: const Text('Pipeline'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: pricing.lines.isEmpty ? null : onCharge,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      cart.isQuotation
                          ? Icons.description_outlined
                          : Icons.payments_outlined,
                      size: 19,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      cart.isQuotation
                          ? 'Save quotation'
                          : 'Charge ${formatUgx(pricing.total)}',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: pricing.lines.isEmpty ? null : onQuotation,
                    icon: const Icon(Icons.description_outlined, size: 16),
                    label: const Text('Quote instead'),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    onPressed:
                        pricing.lines.isEmpty ? null : () => onHolds(),
                    icon: const Icon(Icons.inventory_2_outlined, size: 16),
                    label: const Text('Held'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CustomerRow extends StatelessWidget {
  const _CustomerRow({required this.customer, required this.onTap});

  final Customer? customer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.slateTint,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.person_outline, size: 18, color: AppColors.inkSoft),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  customer?.name ?? 'Walk-in customer',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (customer != null)
                Text(
                  '${formatPoints(customer!.loyaltyPoints)} pts',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11,
                  ),
                ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  const _CartLineTile({
    required this.line,
    required this.onEdit,
    required this.onRemove,
    required this.onQuantity,
  });

  final PricedLine line;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final ValueChanged<double> onQuantity;

  @override
  Widget build(BuildContext context) {
    final cartLine = line.line;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cartLine.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatQuantity(cartLine.quantity)} ${cartLine.unitName}'
                      ' × ${formatUgx(cartLine.unitPrice)}'
                      '${cartLine.batchNumber == null ? '' : ' · ${cartLine.batchNumber}'}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatUgx(line.lineTotal),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _MiniIconButton(
                icon: Icons.remove,
                onTap: () => onQuantity(
                  (cartLine.quantity - 1).clamp(0, double.infinity).toDouble(),
                ),
              ),
              Expanded(
                child: Text(
                  formatQuantity(cartLine.quantity),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _MiniIconButton(
                icon: Icons.add,
                onTap: () => onQuantity(cartLine.quantity + 1),
              ),
              const SizedBox(width: 6),
              TextButton(
                onPressed: onEdit,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Text('Edit', style: TextStyle(fontSize: 11.5)),
              ),
              IconButton(
                onPressed: onRemove,
                icon: const Icon(Icons.close, size: 16),
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: AppColors.slateTint,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Icon(icon, size: 16),
      ),
    );
  }
}

class _OrderExtras extends ConsumerWidget {
  const _OrderExtras({
    super.key,
    required this.cart,
    required this.fields,
    required this.unitSpaceLabel,
  });

  final CartState cart;
  final List<CustomFieldDefinition> fields;
  final String unitSpaceLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        leading: const Icon(Icons.tune_outlined, size: 19),
        title: const Text(
          'Sale details',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FormFieldLabel(unitSpaceLabel),
                    TextFormField(
                      initialValue: cart.unitSpace ?? '',
                      onChanged: (value) => ref
                          .read(cartProvider.notifier)
                          .setUnitSpace(value.trim().isEmpty ? null : value),
                      decoration: const InputDecoration(hintText: 'Optional'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const FormFieldLabel('Reference / notes'),
                    TextFormField(
                      initialValue: cart.notes,
                      onChanged: (value) =>
                          ref.read(cartProvider.notifier).setNotes(value),
                      decoration: const InputDecoration(hintText: 'Optional'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (fields.isNotEmpty) ...[
            const SizedBox(height: 12),
            DynamicFormBuilder(
              fields: fields,
              initialValues: cart.customData,
              showSubmit: false,
              onSubmit: (_) {},
              onChanged: (values) =>
                  ref.read(cartProvider.notifier).setCustomData(values),
            ),
          ],
        ],
      ),
    );
  }
}

class _Totals extends StatefulWidget {
  const _Totals({
    required this.pricing,
    required this.orderDiscount,
    required this.onOrderDiscount,
  });

  final CartPricing pricing;
  final int orderDiscount;
  final ValueChanged<int> onOrderDiscount;

  @override
  State<_Totals> createState() => _TotalsState();
}

class _TotalsState extends State<_Totals> {
  late final TextEditingController _discount =
      TextEditingController(text: _text(widget.orderDiscount));
  final FocusNode _focus = FocusNode();

  static String _text(int value) => value == 0 ? '' : '$value';

  @override
  void didUpdateWidget(covariant _Totals oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.orderDiscount != oldWidget.orderDiscount && !_focus.hasFocus) {
      _discount.text = _text(widget.orderDiscount);
    }
  }

  @override
  void dispose() {
    _discount.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pricing = widget.pricing;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.slateTint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          _TotalLine(label: 'Subtotal', value: formatUgx(pricing.subtotal)),
          if (pricing.discountTotal > 0)
            _TotalLine(
              label: 'Discount',
              value: '− ${formatUgx(pricing.discountTotal)}',
              color: AppColors.redInk,
            ),
          _TotalLine(label: 'Tax', value: formatUgx(pricing.taxTotal)),
          const Divider(height: 18),
          Row(
            children: [
              const Text(
                'Order discount',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _discount,
                  focusNode: _focus,
                  textAlign: TextAlign.right,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  onChanged: (value) =>
                      widget.onOrderDiscount(parseMoney(value) ?? 0),
                  decoration: const InputDecoration(
                    prefixText: 'UGX ',
                    hintText: '0',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Text(
                'Total',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                formatUgx(pricing.total),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.7,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TotalLine extends StatelessWidget {
  const _TotalLine({
    required this.label,
    required this.value,
    this.color,
  });

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: color ?? AppColors.ink,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _CartSummaryBar extends StatelessWidget {
  const _CartSummaryBar({
    required this.cart,
    required this.onOpen,
    required this.onCharge,
  });

  final CartState cart;
  final VoidCallback onOpen;
  final VoidCallback onCharge;

  @override
  Widget build(BuildContext context) {
    final pricing = cart.pricing;
    return Material(
      color: AppColors.ink,
      borderRadius: BorderRadius.circular(16),
      elevation: 8,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(26),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${pricing.itemCount}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatUgx(pricing.total),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Text(
                      'Tap to review the basket',
                      style: TextStyle(
                        color: Color(0xFFB8C0CC),
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: onCharge,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.green,
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                child: const Text('Charge'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SyncPill extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncControllerProvider);
    if (!sync.enrolled) return const SizedBox.shrink();
    final tone = sync.conflicts > 0
        ? StatusTone.red
        : sync.pending > 0
            ? StatusTone.amber
            : StatusTone.green;
    final label = sync.conflicts > 0
        ? '${sync.conflicts} conflict${sync.conflicts == 1 ? '' : 's'}'
        : sync.pending > 0
            ? '${sync.pending} pending'
            : 'Synced';
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: StatusPill(
        label: label,
        tone: tone,
        icon: sync.isSyncing ? Icons.sync : Icons.cloud_done_outlined,
      ),
    );
  }
}
