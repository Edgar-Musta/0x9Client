import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/ui/widgets.dart';
import '../counter/payment_sheet.dart';
import '../orders/document_actions.dart';
import '../shifts/shift_dialogs.dart';

class PipelineScreen extends ConsumerWidget {
  const PipelineScreen({super.key});

  static List<WorkflowStage> _activeStages(WidgetRef ref) {
    final rows = ref.watch(workflowStagesProvider).valueOrNull ??
        const <WorkflowStage>[];
    return rows
        .where((stage) => stage.isActive && stage.deletedAt == null)
        .toList(growable: false)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stages = _activeStages(ref);
    final orders = ref.watch(pipelineOrdersProvider);
    final branch = ref.watch(activeBranchProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Pipeline'),
            Text(
              branch?.name ?? 'All branches',
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => ref.invalidate(pipelineOrdersProvider),
            icon: const Icon(Icons.refresh, size: 20),
            tooltip: 'Refresh',
          ),
        ],
      ),
      body: stages.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: EmptyState(
                icon: Icons.view_kanban_outlined,
                title: 'No workflow stages',
                message:
                    'The Meta-Engine defines the stages this board shows. Add '
                    'them in Settings → Workflow, then orders will appear here.',
              ),
            )
          : orders.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => Padding(
                padding: const EdgeInsets.all(24),
                child: EmptyState(
                  icon: Icons.error_outline,
                  title: 'The board could not load',
                  message: '$error',
                ),
              ),
              data: (rows) {
                return LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                      child: SizedBox(
                        height: constraints.maxHeight - 32,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final stage in stages) ...[
                              _StageColumn(
                                stage: stage,
                                orders: rows
                                    .where((order) => order.stageId == stage.id)
                                    .toList(growable: false),
                              ),
                              const SizedBox(width: 12),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}

class _StageColumn extends StatelessWidget {
  const _StageColumn({required this.stage, required this.orders});

  final WorkflowStage stage;
  final List<PosOrder> orders;

  @override
  Widget build(BuildContext context) {
    final tone = toneForStageColor(stage.color);
    final colors = ToneColors.of(tone);
    final total = orders.fold<int>(0, (sum, order) => sum + order.total);
    return Container(
      width: 300,
      decoration: BoxDecoration(
        color: AppColors.slateTint,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: colors.foreground,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    stage.name,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                StatusPill(
                  label: '${orders.length}',
                  tone: orders.isEmpty ? StatusTone.neutral : tone,
                ),
              ],
            ),
          ),
          if (orders.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Text(
                '${formatUgx(total)} open',
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
              itemCount: orders.isEmpty ? 1 : orders.length,
              itemBuilder: (context, index) {
                if (orders.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      children: [
                        Icon(Icons.inbox_outlined,
                            size: 24, color: AppColors.borderStrong),
                        const SizedBox(height: 6),
                        const Text(
                          'Nothing here',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _OrderCard(order: orders[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});

  final PosOrder order;

  @override
  Widget build(BuildContext context) {
    final data = _decode(order.customData);
    final itemCount = data['item_count'];
    final age = DateTime.now().toUtc().difference(order.placedAt.toUtc());
    final paid = order.amountPaid >= order.total && order.total > 0;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _open(context, order.id),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.orderNumber,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    _age(age),
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              if ((order.unitSpace ?? '').isNotEmpty)
                Row(
                  children: [
                    const Icon(Icons.place_outlined,
                        size: 12, color: AppColors.muted),
                    const SizedBox(width: 3),
                    Text(
                      order.unitSpace!,
                      style: const TextStyle(
                        color: AppColors.inkSoft,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              if (itemCount is num)
                Text(
                  '$itemCount item${itemCount == 1 ? '' : 's'}',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 10.5,
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    formatUgx(order.total),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const Spacer(),
                  StatusPill(
                    label: paid ? 'Paid' : 'Open',
                    tone: paid ? StatusTone.green : StatusTone.amber,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static void _open(BuildContext context, String orderId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.9,
        child: PipelineOrderSheet(orderId: orderId),
      ),
    );
  }

  static String _age(Duration age) {
    if (age.inMinutes < 1) return 'now';
    if (age.inMinutes < 60) return '${age.inMinutes}m';
    if (age.inHours < 24) return '${age.inHours}h ${age.inMinutes % 60}m';
    return '${age.inDays}d';
  }
}

class PipelineOrderSheet extends ConsumerStatefulWidget {
  const PipelineOrderSheet({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<PipelineOrderSheet> createState() => _PipelineOrderSheetState();
}

class _PipelineOrderSheetState extends ConsumerState<PipelineOrderSheet> {
  bool _busy = false;

  List<WorkflowStage> get _stages {
    final rows = ref.read(workflowStagesProvider).valueOrNull ??
        const <WorkflowStage>[];
    return rows
        .where((stage) => stage.isActive && stage.deletedAt == null)
        .toList(growable: false)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  WorkflowStage? _paidStage() {
    for (final stage in _stages) {
      if (stage.isTerminalPaid) return stage;
    }
    return null;
  }

  WorkflowStage? _cancelStage() {
    for (final stage in _stages) {
      if (!stage.isTerminalPaid && _triggers(stage)['is_terminal'] == true) {
        return stage;
      }
    }
    return null;
  }

  WorkflowStage? _nextStage(WorkflowStage? current) {
    if (current == null) return _stages.isEmpty ? null : _stages.first;
    for (final stage in _stages) {
      if (stage.sortOrder > current.sortOrder) return stage;
    }
    return null;
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final message = await action();
      if (!mounted) return;
      if (message != null) showToast(context, message, tone: StatusTone.green);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _moveTo(WorkflowStage target) {
    return _run(() async {
      final order = await ref.read(salesDaoProvider).getOrder(widget.orderId);
      final user = ref.read(currentUserProvider);
      final tenant = ref.read(currentTenantProvider).valueOrNull;
      if (order == null || user == null || tenant == null) {
        throw StateError('That order is no longer available.');
      }
      var pin = _triggers(target)['require_manager_pin'] == true
          ? await _askPin()
          : null;
      if (_triggers(target)['require_manager_pin'] == true && pin == null) {
        return null;
      }
      final result = await ref.read(pipelineServiceProvider).move(
            orderId: widget.orderId,
            target: target,
            user: user,
            tenantId: tenant.id,
            allowNegativeStock:
                ref.read(tenantSettingsProvider).allowNegativeStock,
            managerPin: pin,
          );
      if (result.printTicket && mounted) {
        await printKitchenTicket(context, ref, orderId: widget.orderId);
      }
      if (result.cancelled) return '${order.orderNumber} cancelled.';
      if (result.completed) return '${order.orderNumber} closed.';
      return '${order.orderNumber} moved to ${target.name}.';
    });
  }

  Future<void> _settle(String orderNumber) {
    return _run(() async {
      final order = await ref.read(salesDaoProvider).getOrder(widget.orderId);
      final user = ref.read(currentUserProvider);
      final tenant = ref.read(currentTenantProvider).valueOrNull;
      final paidStage = _paidStage();
      if (order == null || user == null || tenant == null) {
        throw StateError('That order is no longer available.');
      }
      if (paidStage == null) {
        throw StateError('Configure a paid terminal stage first.');
      }
      final payments =
          await ref.read(salesDaoProvider).getOrderPayments(order.id);
      final covered = payments.fold<int>(0, (sum, row) => sum + row.amount);
      final remaining = (order.total - covered).clamp(0, order.total).toInt();
      if (remaining <= 0) {
        await ref.read(checkoutServiceProvider).deductStockForOrder(
              orderId: order.id,
              tenantId: tenant.id,
              branchId: order.branchId,
              userId: user.id,
              allowNegativeStock:
                  ref.read(tenantSettingsProvider).allowNegativeStock,
            );
        await ref.read(pipelineServiceProvider).move(
              orderId: order.id,
              target: paidStage,
              user: user,
              tenantId: tenant.id,
              allowNegativeStock:
                  ref.read(tenantSettingsProvider).allowNegativeStock,
            );
        return '${order.orderNumber} closed.';
      }
      final shift = await ensureOpenShift(context, ref);
      if (shift == null) return null;
      final customer = order.customerId == null
          ? null
          : await ref.read(catalogDaoProvider).getCustomer(order.customerId!);
      if (!mounted) return null;
      final tenders = await showPaymentSheet(
        context,
        ref,
        due: remaining,
        customer: customer,
      );
      if (tenders == null) return null;
      final settings = ref.read(tenantSettingsProvider);
      await ref.read(checkoutServiceProvider).settleOrder(
            orderId: order.id,
            shift: shift,
            user: user,
            tenant: tenant,
            paidStage: paidStage,
            tenders: tenders,
            allowNegativeStock: settings.allowNegativeStock,
            loyaltyPointValue: settings.loyaltyPointValue,
          );
      if (mounted && settings.autoPrintReceipt) {
        await printDefaultReceipt(context, ref, orderId: order.id);
      }
      return '$orderNumber settled.';
    });
  }

  Future<void> _cancel(PosOrder order) {
    final stage = _cancelStage();
    if (stage == null) {
      showToast(
        context,
        'No terminal cancel stage is configured in Settings → Workflow.',
        tone: StatusTone.amber,
      );
      return Future.value();
    }
    return _moveTo(stage);
  }

  Future<String?> _askPin() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Manager PIN'),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: 'Enter the manager PIN'),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  Future<void> _pickStage(PosOrder order) async {
    final stages = _stages
        .where((stage) => stage.id != order.stageId)
        .toList(growable: false);
    final chosen = await showDialog<WorkflowStage>(
      context: context,
      builder: (context) => SimpleDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Move to stage'),
        children: [
          for (final stage in stages)
            ListTile(
              leading: IconBadge(
                icon: Icons.alt_route_outlined,
                background:
                    ToneColors.of(toneForStageColor(stage.color)).background,
                foreground:
                    ToneColors.of(toneForStageColor(stage.color)).foreground,
                size: 38,
              ),
              title: Text(stage.name),
              subtitle: stage.isTerminalPaid
                  ? const Text('Requires full payment')
                  : null,
              onTap: () => Navigator.of(context).pop(stage),
            ),
        ],
      ),
    );
    if (chosen != null) await _moveTo(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final orderAsync = ref.watch(orderProvider(widget.orderId));
    return orderAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: EmptyState(
            icon: Icons.error_outline,
            title: 'This order could not load',
            message: '$error',
          ),
        ),
      ),
      data: (order) {
        if (order == null) {
          return const Center(
            child: EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Order not found',
              message: 'It may have been removed on another device.',
            ),
          );
        }
        final items =
            ref.watch(orderItemsProvider(order.id)).valueOrNull ??
                const <OrderItem>[];
        final payments =
            ref.watch(orderPaymentsProvider(order.id)).valueOrNull ??
                const <OrderPayment>[];
        final covered = payments.fold<int>(0, (sum, row) => sum + row.amount);
        final current = _stageById(order.stageId);
        final next = _nextStage(current);
        final paidStage = _paidStage();
        final data = _decode(order.customData);
        Customer? customer;
        if (order.customerId != null) {
          final rows =
              ref.watch(customersProvider).valueOrNull ?? const <Customer>[];
          for (final row in rows) {
            if (row.id == order.customerId) {
              customer = row;
              break;
            }
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.orderNumber,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (current != null) current.name,
                            if ((order.unitSpace ?? '').isNotEmpty)
                              order.unitSpace!,
                            if (customer != null) customer.name,
                          ].join(' · '),
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: covered >= order.total ? 'Paid' : 'Open',
                    tone: covered >= order.total
                        ? StatusTone.green
                        : StatusTone.amber,
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  SurfaceCard(
                    child: Column(
                      children: [
                        for (final item in items)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                        _Row(label: 'Subtotal', value: formatUgx(order.subtotal)),
                        if (order.discountTotal > 0)
                          _Row(
                            label: 'Discount',
                            value: '− ${formatUgx(order.discountTotal)}',
                          ),
                        _Row(label: 'Tax', value: formatUgx(order.taxTotal)),
                        _Row(
                          label: 'Total',
                          value: formatUgx(order.total),
                          bold: true,
                        ),
                        _Row(
                          label: 'Covered',
                          value: formatUgx(covered),
                          color: AppColors.greenInk,
                        ),
                        if (order.total - covered > 0)
                          _Row(
                            label: 'Still due',
                            value: formatUgx(order.total - covered),
                            color: AppColors.amberInk,
                          ),
                      ],
                    ),
                  ),
                  if (payments.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const SectionHeader(title: 'Payments'),
                    for (final payment in payments)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _methodName(payment.paymentMethodId),
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            Text(
                              '${formatUgx(payment.amount)} · ${payment.status}',
                              style: TextStyle(
                                color: payment.status == 'completed'
                                    ? AppColors.greenInk
                                    : AppColors.muted,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if ((order.notes ?? '').isNotEmpty) ...[
                    const SizedBox(height: 14),
                    SurfaceCard(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.sticky_note_2_outlined,
                              size: 18, color: AppColors.muted),
                          const SizedBox(width: 8),
                          Expanded(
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
                      ),
                    ),
                  ],
                  if (data['kitchen_notified'] == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Kitchen notified · ${data['kitchen_notified_at'] ?? ''}',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => printKitchenTicket(context, ref,
                                  orderId: order.id),
                          icon: const Icon(Icons.print_outlined, size: 18),
                          label: const Text('Ticket'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : () => _pickStage(order),
                          icon: const Icon(Icons.alt_route_outlined, size: 18),
                          label: const Text('Move to…'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (covered < order.total)
                    FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _settle(order.orderNumber),
                      icon: const Icon(Icons.payments_outlined, size: 19),
                      label: Text(
                        'Collect ${formatUgx(order.total - covered)}',
                      ),
                    )
                  else if (paidStage != null && order.stageId != paidStage.id)
                    FilledButton(
                      onPressed: _busy ? null : () => _moveTo(paidStage),
                      child: const Text('Close order'),
                    ),
                  if (next != null && next.id != paidStage?.id) ...[
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _moveTo(next),
                      child: Text('Advance to ${next.name}'),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => showDocumentActions(
                                  context,
                                  ref,
                                  orderId: order.id,
                                  orderType: 'sale',
                                ),
                        icon: const Icon(Icons.description_outlined, size: 16),
                        label: const Text('Documents'),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _busy ? null : () => _cancel(order),
                        icon: const Icon(Icons.cancel_outlined,
                            size: 16, color: AppColors.redInk),
                        label: const Text(
                          'Cancel order',
                          style: TextStyle(color: AppColors.redInk),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  WorkflowStage? _stageById(String? id) {
    if (id == null) return null;
    for (final stage in _stages) {
      if (stage.id == id) return stage;
    }
    return null;
  }

  String _methodName(String id) {
    final methods =
        ref.watch(paymentMethodsProvider).valueOrNull ?? const <PaymentMethod>[];
    for (final method in methods) {
      if (method.id == id) return method.name;
    }
    return 'Payment';
  }

  static Map<String, bool> _triggers(WorkflowStage stage) {
    try {
      final raw = jsonDecode(stage.triggers);
      if (raw is Map) {
        return {
          for (final entry in raw.entries)
            if (entry.value is bool) entry.key.toString(): entry.value as bool,
        };
      }
    } on FormatException {
      // A malformed trigger blob behaves as no triggers.
    }
    return <String, bool>{};
  }

  static Map<String, dynamic> _decode(String? raw) {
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
}

class _Row extends StatelessWidget {
  const _Row({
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
