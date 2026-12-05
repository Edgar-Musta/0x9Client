import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/ui/widgets.dart';
import 'cart_loader.dart';

Future<void> showHeldOrders(
  BuildContext context,
  WidgetRef ref,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (context) => const _HeldOrdersSheet(),
  );
}

class _HeldOrdersSheet extends ConsumerWidget {
  const _HeldOrdersSheet();

  Future<void> _resume(
    BuildContext context,
    WidgetRef ref,
    PosOrder order,
  ) async {
    final db = ref.read(databaseProvider);
    final cart = await cartFromOrder(db, order);
    if (!context.mounted) return;
    ref.read(cartProvider.notifier).load(
          lines: cart.lines,
          customer: cart.customer,
          tier: cart.tier,
          heldOrderId: cart.heldOrderId,
          orderDiscount: cart.orderDiscount,
          notes: cart.notes,
          unitSpace: cart.unitSpace,
          customData: cart.customData,
        );
    Navigator.of(context).pop();
    showToast(context, 'Basket ${order.orderNumber} resumed.',
        tone: StatusTone.green);
  }

  Future<void> _discard(
    BuildContext context,
    WidgetRef ref,
    PosOrder order,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: 'Discard this basket?',
      message:
          'Basket ${order.orderNumber} will be cancelled. Its items never left '
          'stock, so nothing else changes.',
      confirmLabel: 'Discard',
    );
    if (!confirmed) return;
    final now = DateTime.now().toUtc();
    await ref.read(salesDaoProvider).updateOrder(
          order.id,
          OrdersCompanion(
            cancelledAt: Value(now),
            deletedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    if (context.mounted) {
      showToast(context, 'Basket discarded.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final held = ref.watch(heldOrdersProvider).valueOrNull ?? const <PosOrder>[];
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SectionHeader(
                title: 'Held baskets',
                subtitle: held.isEmpty
                    ? 'Nothing is parked right now.'
                    : '${held.length} basket${held.length == 1 ? '' : 's'} waiting. Resume one to continue selling.',
                trailing: IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                  tooltip: 'Close',
                ),
              ),
              const SizedBox(height: 14),
              if (held.isEmpty)
                const EmptyState(
                  icon: Icons.pause_circle_outline,
                  title: 'No held baskets',
                  message:
                      'Hold a basket when a customer steps away. It stays on this '
                      'device and never moves stock until it is charged.',
                )
              else
                for (final order in held) ...[
                  SurfaceCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        IconBadge(
                          icon: Icons.pause_circle_outline,
                          background: AppColors.amberTint,
                          foreground: AppColors.amberInk,
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                order.orderNumber,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  formatUgx(order.total),
                                  if ((order.unitSpace ?? '').isNotEmpty)
                                    order.unitSpace!,
                                  _age(order.updatedAt),
                                ].join(' · '),
                                style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => _resume(context, ref, order),
                          child: const Text('Resume'),
                        ),
                        IconButton(
                          onPressed: () => _discard(context, ref, order),
                          icon: const Icon(Icons.delete_outline, size: 19),
                          tooltip: 'Discard',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        ),
      ),
    );
  }

  static String _age(DateTime value) {
    final elapsed = DateTime.now().toUtc().difference(value.toUtc());
    if (elapsed.inMinutes < 1) return 'just now';
    if (elapsed.inMinutes < 60) return '${elapsed.inMinutes} min ago';
    if (elapsed.inHours < 24) return '${elapsed.inHours} h ago';
    return '${elapsed.inDays} d ago';
  }
}
