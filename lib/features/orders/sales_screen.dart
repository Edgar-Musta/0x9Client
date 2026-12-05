import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../core/services/checkout_service.dart';
import '../../shared/format/money.dart';
import '../../shared/ui/widgets.dart';
import '../counter/payment_sheet.dart';
import '../orders/document_actions.dart';
import '../shifts/shift_dialogs.dart';

class SalesScreen extends ConsumerStatefulWidget {
  const SalesScreen({super.key});

  @override
  ConsumerState<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends ConsumerState<SalesScreen> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final branch = ref.watch(activeBranchProvider);
    final rowsAsync = ref.watch(salesHistoryProvider);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sales'),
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
      ),
      body: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: [
                for (final entry in const [
                  ('all', 'Everything'),
                  ('sale', 'Sales'),
                  ('return', 'Returns'),
                  ('quotation', 'Quotations'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(entry.$2),
                      selected: _filter == entry.$1,
                      showCheckmark: false,
                      onSelected: (_) =>
                          setState(() => _filter = entry.$1),
                      selectedColor: AppColors.ink,
                      backgroundColor: AppColors.surface,
                      labelStyle: TextStyle(
                        color: _filter == entry.$1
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
          Expanded(
            child: rowsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => Padding(
                padding: const EdgeInsets.all(20),
                child: EmptyState(
                  icon: Icons.error_outline,
                  title: 'Sales could not load',
                  message: '$error',
                ),
              ),
              data: (rows) {
                final filtered = rows
                    .where((order) =>
                        _filter == 'all' || order.orderType == _filter)
                    .toList(growable: false);
                if (filtered.isEmpty) {
                  return const EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No documents here yet',
                    message:
                        'Completed sales, returns and quotations appear here '
                        'the moment they are committed on this device.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: filtered.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _OrderRow(order: filtered[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order});

  final PosOrder order;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = switch (order) {
      _ when order.cancelledAt != null => ('Cancelled', StatusTone.neutral),
      _ when order.orderType == 'quotation' => ('Quotation', StatusTone.blue),
      _ when order.orderType == 'return' => ('Return', StatusTone.purple),
      _ when order.balanceDue > 0 => (
          '${formatUgx(order.balanceDue)} due',
          StatusTone.amber
        ),
      _ => ('Paid', StatusTone.green),
    };
    return SurfaceCard(
      padding: const EdgeInsets.all(12),
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SaleDetailScreen(orderId: order.id),
          ),
        ),
        child: Row(
          children: [
            IconBadge(
              icon: switch (order.orderType) {
                'return' => Icons.assignment_return_outlined,
                'quotation' => Icons.description_outlined,
                _ => Icons.receipt_long_outlined,
              },
              background: ToneColors.of(tone).background,
              foreground: ToneColors.of(tone).foreground,
              size: 42,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.orderNumber,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    [
                      _dateTime(order.placedAt),
                      if ((order.unitSpace ?? '').isNotEmpty) order.unitSpace!,
                      if ((order.notes ?? '').isNotEmpty) order.notes!,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatUgx(order.total),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                StatusPill(label: label, tone: tone),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class SaleDetailScreen extends ConsumerWidget {
  const SaleDetailScreen({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderAsync = ref.watch(orderProvider(orderId));
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('Document')),
      body: orderAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Padding(
          padding: const EdgeInsets.all(20),
          child: EmptyState(
            icon: Icons.error_outline,
            title: 'This document could not load',
            message: '$error',
          ),
        ),
        data: (order) {
          if (order == null) {
            return const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Document not found',
              message: 'It may have been removed on another device.',
            );
          }
          final items =
              ref.watch(orderItemsProvider(order.id)).valueOrNull ??
                  const <OrderItem>[];
          final payments =
              ref.watch(orderPaymentsProvider(order.id)).valueOrNull ??
                  const <OrderPayment>[];
          final customers =
              ref.watch(customersProvider).valueOrNull ?? const <Customer>[];
          final customer = order.customerId == null
              ? null
              : customers
                  .where((row) => row.id == order.customerId)
                  .firstOrNull;
          final methods =
              ref.watch(paymentMethodsProvider).valueOrNull ??
                  const <PaymentMethod>[];
          final data = _decode(order.customData);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            order.orderNumber,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                        StatusPill(
                          label: switch (order.orderType) {
                            'return' => 'Return',
                            'quotation' => 'Quotation',
                            _ => order.cancelledAt != null
                                ? 'Cancelled'
                                : order.balanceDue > 0
                                    ? 'Part paid'
                                    : 'Paid',
                          },
                          tone: switch (order.orderType) {
                            'return' => StatusTone.purple,
                            'quotation' => StatusTone.blue,
                            _ => order.cancelledAt != null
                                ? StatusTone.neutral
                                : order.balanceDue > 0
                                    ? StatusTone.amber
                                    : StatusTone.green,
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        _dateTime(order.placedAt),
                        if (customer != null) customer.name,
                        if ((order.unitSpace ?? '').isNotEmpty)
                          order.unitSpace!,
                      ].join(' · '),
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11.5,
                      ),
                    ),
                    if (data['original_order_number'] != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Against ${data['original_order_number']}',
                        style: const TextStyle(
                          color: AppColors.purpleInk,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SurfaceCard(
                child: Column(
                  children: [
                    for (final item in items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.description,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${formatQuantity(item.quantity)} '
                                    '${item.unitName ?? ''} × '
                                    '${formatUgx(item.unitPrice)}',
                                    style: const TextStyle(
                                      color: AppColors.muted,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              formatUgx(item.lineTotal),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 20),
                    _AmountRow(
                      label: 'Subtotal',
                      value: formatUgx(order.subtotal),
                    ),
                    if (order.discountTotal > 0)
                      _AmountRow(
                        label: 'Discount',
                        value: '− ${formatUgx(order.discountTotal)}',
                      ),
                    _AmountRow(label: 'Tax', value: formatUgx(order.taxTotal)),
                    _AmountRow(
                      label: 'Total',
                      value: formatUgx(order.total),
                      bold: true,
                    ),
                    if (order.orderType == 'sale') ...[
                      _AmountRow(
                        label: 'Paid',
                        value: formatUgx(order.amountPaid),
                      ),
                      if (order.balanceDue > 0)
                        _AmountRow(
                          label: 'Balance',
                          value: formatUgx(order.balanceDue),
                          color: AppColors.amberInk,
                        ),
                      if (order.changeDue > 0)
                        _AmountRow(
                          label: 'Change',
                          value: formatUgx(order.changeDue),
                          color: AppColors.greenInk,
                        ),
                    ],
                  ],
                ),
              ),
              if (payments.isNotEmpty) ...[
                const SizedBox(height: 12),
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionHeader(title: 'Payments'),
                      for (final payment in payments)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  methods
                                          .where((method) =>
                                              method.id ==
                                              payment.paymentMethodId)
                                          .map((method) => method.name)
                                          .firstOrNull ??
                                      'Payment',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              Text(
                                '${formatUgx(payment.amount)} · ${payment.status}'
                                '${(payment.reference ?? '').isEmpty ? '' : ' · ${payment.reference}'}',
                                style: TextStyle(
                                  color: payment.status == 'completed'
                                      ? AppColors.inkSoft
                                      : AppColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if ((order.notes ?? '').isNotEmpty) ...[
                const SizedBox(height: 12),
                SurfaceCard(
                  child: Text(
                    order.notes!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.inkSoft,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => showDocumentActions(
                      context,
                      ref,
                      orderId: order.id,
                      orderType: order.orderType,
                    ),
                    icon: const Icon(Icons.description_outlined, size: 18),
                    label: const Text('Documents'),
                  ),
                  if (order.orderType == 'sale' &&
                      order.cancelledAt == null &&
                      order.balanceDue > 0)
                    FilledButton.icon(
                      onPressed: () => _collectBalance(context, ref, order),
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: Text('Collect ${formatUgx(order.balanceDue)}'),
                    ),
                  if (order.orderType == 'sale' && order.cancelledAt == null)
                    FilledButton.tonalIcon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ReturnScreen(orderId: order.id),
                        ),
                      ),
                      icon: const Icon(Icons.assignment_return_outlined,
                          size: 18),
                      label: const Text('Return items'),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _collectBalance(
    BuildContext context,
    WidgetRef ref,
    PosOrder order,
  ) async {
    final customer = order.customerId == null
        ? null
        : await ref.read(catalogDaoProvider).getCustomer(order.customerId!);
    if (!context.mounted) return;
    final tenders = await showPaymentSheet(
      context,
      ref,
      due: order.balanceDue,
      customer: customer,
    );
    if (tenders == null) return;
    if (tenders.any((tender) => tender.isCredit)) {
      if (context.mounted) {
        showToast(
          context,
          'Choose the method the customer is paying with, not credit.',
          tone: StatusTone.amber,
        );
      }
      return;
    }
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    try {
      for (final tender in tenders) {
        await ref.read(checkoutServiceProvider).collectBalance(
              orderId: order.id,
              user: user,
              tender: tender,
              loyaltyPointValue:
                  ref.read(tenantSettingsProvider).loyaltyPointValue,
            );
      }
      if (context.mounted) {
        ref.invalidate(orderProvider(order.id));
        showToast(context, 'Payment recorded.', tone: StatusTone.green);
      }
    } catch (error) {
      if (context.mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    }
  }
}

class ReturnScreen extends ConsumerWidget {
  const ReturnScreen({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderAsync = ref.watch(orderProvider(orderId));
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('Return items')),
      body: orderAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stack) => Padding(
          padding: const EdgeInsets.all(20),
          child: EmptyState(
            icon: Icons.error_outline,
            title: 'This sale could not load',
            message: '$error',
          ),
        ),
        data: (order) {
          if (order == null || order.orderType != 'sale') {
            return const EmptyState(
              icon: Icons.assignment_return_outlined,
              title: 'Only a sale can be returned',
              message: 'Open a completed sale from the list and try again.',
            );
          }
          return FutureBuilder<List<OrderItem>>(
            future: ref.read(salesDaoProvider).getOrderItems(orderId),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final items = snapshot.data ?? const <OrderItem>[];
              return _ReturnForm(order: order, items: items);
            },
          );
        },
      ),
    );
  }
}

class _ReturnForm extends ConsumerStatefulWidget {
  const _ReturnForm({required this.order, required this.items});

  final PosOrder order;
  final List<OrderItem> items;

  @override
  ConsumerState<_ReturnForm> createState() => _ReturnFormState();
}

class _ReturnFormState extends ConsumerState<_ReturnForm> {
  final Map<String, TextEditingController> _quantities =
      <String, TextEditingController>{};
  final Map<String, List<ProductSerial>> _serials =
      <String, List<ProductSerial>>{};
  final Map<String, Set<String>> _selectedSerials = <String, Set<String>>{};
  final TextEditingController _reference = TextEditingController();
  final TextEditingController _notes = TextEditingController();
  Map<String, double> _alreadyReturned = const <String, double>{};
  String? _methodId;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final service = ref.read(checkoutServiceProvider);
    final history = await service.returnHistory(widget.order.id);
    final branch = widget.order.branchId;
    final serialMap = <String, List<ProductSerial>>{};
    for (final item in widget.items) {
      final data = _decode(item.customData);
      final raw = data['serial_ids'];
      if (raw is! List || raw.isEmpty) continue;
      final ids = raw.whereType<String>().toSet();
      final all = await ref
          .read(catalogDaoProvider)
          .getSerials(item.productId, branch);
      serialMap[item.id] =
          all.where((serial) => ids.contains(serial.id)).toList();
    }
    if (!mounted) return;
    setState(() {
      _alreadyReturned = history.quantities;
      _serials
        ..clear()
        ..addAll(serialMap);
      _loading = false;
    });
    final methods = ref.read(paymentMethodsProvider).valueOrNull ??
        const <PaymentMethod>[];
    if (_methodId == null && methods.isNotEmpty) {
      final first = methods
          .where((method) => method.methodType != 'credit')
          .firstOrNull;
      setState(() => _methodId = first?.id);
    }
  }

  double _remaining(OrderItem item) {
    final returned =
        _alreadyReturned['${item.productId}|${item.variantId ?? ''}'] ?? 0;
    return (item.quantity - returned).clamp(0, item.quantity).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final methods = ref.watch(paymentMethodsProvider).valueOrNull ??
        const <PaymentMethod>[];
    final refundMethods = methods
        .where((method) => method.methodType != 'credit')
        .toList(growable: false);
    final products = ref.watch(productsProvider).valueOrNull ?? const <Product>[];

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final selectedMethodId =
        _methodId ?? refundMethods.firstOrNull?.id;
    final chosen = refundMethods
        .where((method) => method.id == selectedMethodId)
        .firstOrNull;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        SurfaceCard(
          child: Row(
            children: [
              const Icon(Icons.assignment_return_outlined,
                  size: 20, color: AppColors.inkSoft),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Return against ${widget.order.orderNumber} · '
                  '${formatUgx(widget.order.total)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final item in widget.items) ...[
          _ReturnItemCard(
            item: item,
            remaining: _remaining(item),
            controller: _quantities.putIfAbsent(
              item.id,
              () => TextEditingController(text: _remaining(item).toString()),
            ),
            serials: _serials[item.id] ?? const <ProductSerial>[],
            selectedSerials:
                _selectedSerials.putIfAbsent(item.id, () => <String>{}),
            hasSerials:
                products.where((p) => p.id == item.productId).firstOrNull?.hasSerials ??
                    false,
            onSerial: (serialId, selected) {
              setState(() {
                final set =
                    _selectedSerials.putIfAbsent(item.id, () => <String>{});
                if (selected) {
                  set.add(serialId);
                } else {
                  set.remove(serialId);
                }
                _quantities[item.id]?.text = '${set.length}';
              });
            },
            onQuantity: () => setState(() {}),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 4),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionHeader(
                title: 'Refund method',
                subtitle: 'How the customer is paid back.',
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: selectedMethodId,
                isExpanded: true,
                items: [
                  for (final method in refundMethods)
                    DropdownMenuItem(
                      value: method.id,
                      child: Text(method.name),
                    ),
                ],
                onChanged: (value) => setState(() => _methodId = value),
              ),
              if (chosen?.requiresReference == true) ...[
                const SizedBox(height: 10),
                const FormFieldLabel('Reference'),
                TextField(controller: _reference),
              ],
              const SizedBox(height: 10),
              const FormFieldLabel('Note'),
              TextField(
                controller: _notes,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy || chosen == null ? null : () => _submit(chosen),
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text('Refund ${formatUgx(_refundTotal())}'),
        ),
      ],
    );
  }

  int _refundTotal() {
    var total = 0;
    for (final item in widget.items) {
      final qty = parseQuantity(_quantities[item.id]?.text ?? '') ?? 0;
      if (qty <= 0) continue;
      final ratio = item.quantity <= 0 ? 0.0 : qty / item.quantity;
      total += (item.lineTotal * ratio).round();
    }
    return total;
  }

  Future<void> _submit(PaymentMethod method) async {
    final lines = <RefundLine>[];
    for (final item in widget.items) {
      final qty = parseQuantity(_quantities[item.id]?.text ?? '') ?? 0;
      if (qty <= 0) continue;
      final remaining = _remaining(item);
      if (qty > remaining + 0.000001) {
        showToast(
          context,
          'Only ${formatQuantity(remaining)} of ${item.description} can still '
          'be returned.',
          tone: StatusTone.red,
        );
        return;
      }
      final serials = _serials[item.id] ?? const <ProductSerial>[];
      final selected = _selectedSerials[item.id] ?? <String>{};
      final chosen = serials
          .where((serial) => selected.contains(serial.id))
          .toList(growable: false);
      if (serials.isNotEmpty &&
          (qty != qty.roundToDouble() || chosen.length != qty.round())) {
        showToast(
          context,
          'Select ${qty.round()} serial number(s) for ${item.description}.',
          tone: StatusTone.red,
        );
        return;
      }
      lines.add(RefundLine(item: item, quantity: qty, serials: chosen));
    }
    if (lines.isEmpty) {
      showToast(context, 'Choose at least one item to return.',
          tone: StatusTone.red);
      return;
    }
    final user = ref.read(currentUserProvider);
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    if (user == null || tenant == null) return;
    setState(() => _busy = true);
    try {
      final shift = await ensureOpenShift(context, ref);
      if (shift == null) {
        setState(() => _busy = false);
        return;
      }
      final result = await ref.read(checkoutServiceProvider).refund(
            originalOrderId: widget.order.id,
            lines: lines,
            shift: shift,
            user: user,
            tenant: tenant,
            refundMethod: method,
            reference: _reference.text,
            notes: _notes.text,
            loyaltyPointValue: ref.read(tenantSettingsProvider).loyaltyPointValue,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      showToast(
        context,
        '${result.orderNumber} refunded ${formatUgx(result.total)}. Stock is back.',
        tone: StatusTone.green,
      );
    } catch (error) {
      if (mounted) {
        showToast(context, '$error', tone: StatusTone.red);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _ReturnItemCard extends StatelessWidget {
  const _ReturnItemCard({
    required this.item,
    required this.remaining,
    required this.controller,
    required this.serials,
    required this.selectedSerials,
    required this.hasSerials,
    required this.onSerial,
    required this.onQuantity,
  });

  final OrderItem item;
  final double remaining;
  final TextEditingController controller;
  final List<ProductSerial> serials;
  final Set<String> selectedSerials;
  final bool hasSerials;
  final void Function(String, bool) onSerial;
  final VoidCallback onQuantity;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.description,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Sold ${formatQuantity(item.quantity)} '
                      '${item.unitName ?? ''} · can return '
                      '${formatQuantity(remaining)}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 92,
                child: TextField(
                  controller: controller,
                  textAlign: TextAlign.right,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  onChanged: (_) => onQuantity(),
                  decoration: const InputDecoration(isDense: true),
                ),
              ),
            ],
          ),
          if (hasSerials && serials.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final serial in serials)
                  FilterChip(
                    label: Text(serial.serialNumber),
                    selected: selectedSerials.contains(serial.id),
                    onSelected: (value) => onSerial(serial.id, value),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.value,
    this.bold = false,
    this.color,
  });

  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: bold ? AppColors.ink : AppColors.muted,
              fontSize: bold ? 13 : 11.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              color: color ?? AppColors.ink,
              fontSize: bold ? 16 : 11.5,
              fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

String _dateTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.day}/${local.month}/${local.year} $hour:$minute';
}

Map<String, dynamic> _decode(String? raw) {
  if (raw == null || raw.isEmpty) return <String, dynamic>{};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    }
  } on FormatException {
    // Empty configuration.
  }
  return <String, dynamic>{};
}
