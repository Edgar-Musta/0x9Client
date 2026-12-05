import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/ui/widgets.dart';
import 'shift_dialogs.dart';

class ShiftsScreen extends ConsumerWidget {
  const ShiftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final branch = ref.watch(activeBranchProvider);
    final user = ref.watch(currentUserProvider);
    final shiftsAsync = ref.watch(shiftsProvider);
    final openShift = ref.watch(openShiftProvider).valueOrNull;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Shifts'),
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
              onPressed: () async {
                if (openShift == null) {
                  await ensureOpenShift(context, ref);
                } else {
                  await showCloseShiftDialog(context, ref, openShift);
                }
              },
              icon: Icon(
                openShift == null ? Icons.play_arrow : Icons.lock_outline,
                size: 18,
              ),
              label: Text(openShift == null ? 'Open shift' : 'Close shift'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          if (openShift != null)
            _OpenShiftCard(shift: openShift, userName: user?.name)
          else
            SurfaceCard(
              child: Column(
                children: [
                  const Icon(Icons.lock_open_outlined,
                      size: 28, color: AppColors.amberInk),
                  const SizedBox(height: 8),
                  const Text(
                    'No shift is open',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    user == null
                        ? 'Choose a till user before opening a register.'
                        : '${user.name} needs an open shift before the till can '
                            'take a sale.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () async {
                      await ensureOpenShift(context, ref);
                    },
                    child: const Text('Open a shift'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          const SectionHeader(
            title: 'Shift history',
            subtitle: 'Every drawer session at this branch, newest first.',
          ),
          const SizedBox(height: 8),
          shiftsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (error, stack) => Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                '$error',
                style: const TextStyle(color: AppColors.redInk, fontSize: 12),
              ),
            ),
            data: (rows) {
              if (rows.isEmpty) {
                return const EmptyState(
                  icon: Icons.account_balance_wallet_outlined,
                  title: 'No shifts yet',
                  message:
                      'Open the first shift when the drawer is counted. Every '
                      'cash sale and refund is then tied to it.',
                );
              }
              return Column(
                children: [
                  for (final shift in rows) ...[
                    _ShiftRow(shift: shift),
                    const SizedBox(height: 8),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _OpenShiftCard extends ConsumerWidget {
  const _OpenShiftCard({required this.shift, required this.userName});

  final RegisterShift shift;
  final String? userName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = ref.watch(shiftTotalsProvider(shift.id)).valueOrNull;
    final cash = totals?.tenders
            .where((tender) => tender.methodType == 'cash')
            .fold<int>(0, (sum, tender) => sum + tender.amount) ??
        0;
    final expected = shift.openingFloat + cash;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconBadge(
                icon: Icons.point_of_sale_outlined,
                background: AppColors.greenTint,
                foreground: AppColors.greenInk,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shift.registerName ?? 'Register',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${userName ?? 'Till user'} · opened '
                      '${_dateTime(shift.openedAt)}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const StatusPill(label: 'Open', tone: StatusTone.green),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _Metric(
                  label: 'Opening float',
                  value: formatUgx(shift.openingFloat),
                ),
              ),
              Expanded(
                child: _Metric(
                  label: 'Cash taken',
                  value: formatUgx(cash),
                ),
              ),
              Expanded(
                child: _Metric(
                  label: 'Expected drawer',
                  value: formatUgx(expected),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${totals?.saleCount ?? 0} sale'
            '${(totals?.saleCount ?? 0) == 1 ? '' : 's'} · '
            '${totals?.returnCount ?? 0} return'
            '${(totals?.returnCount ?? 0) == 1 ? '' : 's'} in this shift',
            style: const TextStyle(color: AppColors.muted, fontSize: 11),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => showShiftReport(context, ref, shift),
                  icon: const Icon(Icons.summarize_outlined, size: 18),
                  label: const Text('Report'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => showCloseShiftDialog(context, ref, shift),
                  icon: const Icon(Icons.lock_outline, size: 18),
                  label: const Text('Close shift'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShiftRow extends ConsumerWidget {
  const _ShiftRow({required this.shift});

  final RegisterShift shift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = shift.closedAt == null;
    return SurfaceCard(
      padding: const EdgeInsets.all(12),
      child: InkWell(
        onTap: () => showShiftReport(context, ref, shift),
        child: Row(
          children: [
            IconBadge(
              icon: open
                  ? Icons.play_circle_outline
                  : Icons.check_circle_outline,
              background:
                  open ? AppColors.greenTint : AppColors.slateTint,
              foreground: open ? AppColors.greenInk : AppColors.inkSoft,
              size: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    shift.registerName ?? 'Register',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${_dateTime(shift.openedAt)}'
                    '${shift.closedAt == null ? ' · open' : ' → ${_dateTime(shift.closedAt!)}'}',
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
                  formatUgx(shift.closingCash ?? shift.openingFloat),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  shift.closedAt == null ? 'open' : 'counted',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.muted),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppColors.muted, fontSize: 9.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
      ],
    );
  }
}

String _dateTime(DateTime value) {
  final local = value.toLocal();
  return '${local.day}/${local.month}/${local.year} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}
