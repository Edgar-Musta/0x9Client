import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/ui/widgets.dart';

/// Returns the caller's open shift, offering to open one when none exists.
/// The POS cannot take a sale without a drawer to attribute it to.
Future<RegisterShift?> ensureOpenShift(
  BuildContext context,
  WidgetRef ref,
) async {
  final shift = ref.read(openShiftProvider).valueOrNull;
  if (shift != null) return shift;
  final user = ref.read(currentUserProvider);
  final branch = ref.read(activeBranchProvider);
  final tenant = ref.read(currentTenantProvider).valueOrNull;
  if (user == null || branch == null || tenant == null) {
    showToast(context, 'This device is not ready to trade yet.', tone: StatusTone.red);
    return null;
  }
  final controller = TextEditingController(text: branch.name);
  final floatController = TextEditingController(text: '0');
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Open the register'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Count the cash already in the drawer. Every sale this session '
              'is grouped into one shift report.',
              style: TextStyle(
                color: AppColors.inkSoft,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 16),
            const FormFieldLabel('Register name'),
            TextField(controller: controller),
            const SizedBox(height: 14),
            const FormFieldLabel('Opening float'),
            TextField(
              controller: floatController,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: const InputDecoration(prefixText: 'UGX '),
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
          child: const Text('Open register'),
        ),
      ],
    ),
  );
  if (result != true) {
    controller.dispose();
    floatController.dispose();
    return null;
  }
  try {
    final id = await ref.read(salesDaoProvider).openShift(
          tenantId: tenant.id,
          branchId: branch.id,
          registerName: controller.text,
          userId: user.id,
          openingFloat: parseMoney(floatController.text) ?? 0,
        );
    controller.dispose();
    floatController.dispose();
    return ref.read(salesDaoProvider).getShift(id);
  } catch (error) {
    controller.dispose();
    floatController.dispose();
    if (context.mounted) {
      showToast(context, '$error', tone: StatusTone.red);
    }
    return null;
  }
}

Future<void> showCloseShiftDialog(
  BuildContext context,
  WidgetRef ref,
  RegisterShift shift,
) async {
  final dao = ref.read(salesDaoProvider);
  final cash = await dao.cashTaken(shift.id);
  final expected = shift.openingFloat + cash;
  final totals = await dao.shiftTotals(shift.id);
  if (!context.mounted) return;
  final counted = TextEditingController(text: expected.toString());
  final notes = TextEditingController();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Close the register'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ReportLine(
                label: 'Opening float',
                value: formatUgx(shift.openingFloat),
              ),
              _ReportLine(
                label: 'Cash sales',
                value: formatUgx(cash),
              ),
              const Divider(height: 22),
              _ReportLine(
                label: 'Expected in drawer',
                value: formatUgx(expected),
                emphasis: true,
              ),
              const SizedBox(height: 16),
              const FormFieldLabel('Counted cash'),
              TextField(
                controller: counted,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: const InputDecoration(prefixText: 'UGX '),
              ),
              const SizedBox(height: 14),
              const FormFieldLabel('Notes'),
              TextField(
                controller: notes,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Anything the next shift should know',
                ),
              ),
              const SizedBox(height: 14),
              _ReportLine(
                label: 'Sales in this shift',
                value: '${totals.saleCount} · ${formatUgx(totals.saleTotal)}',
              ),
              if (totals.returnCount > 0)
                _ReportLine(
                  label: 'Returns',
                  value:
                      '${totals.returnCount} · ${formatUgx(totals.returnTotal)}',
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Keep open'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Close shift'),
        ),
      ],
    ),
  );
  if (confirmed != true) {
    counted.dispose();
    notes.dispose();
    return;
  }
  try {
    await dao.closeShift(
      id: shift.id,
      closingCash: parseMoney(counted.text) ?? expected,
      expectedCash: expected,
      notes: notes.text,
    );
    counted.dispose();
    notes.dispose();
    if (context.mounted) {
      showToast(context, 'Shift closed. The report is ready in Shifts.',
          tone: StatusTone.green);
    }
  } catch (error) {
    counted.dispose();
    notes.dispose();
    if (context.mounted) {
      showToast(context, '$error', tone: StatusTone.red);
    }
  }
}

Future<void> showShiftReport(
  BuildContext context,
  WidgetRef ref,
  RegisterShift shift,
) async {
  final dao = ref.read(salesDaoProvider);
  final totals = await dao.shiftTotals(shift.id);
  final cash = await dao.cashTaken(shift.id);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Shift report'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ReportLine(
                label: 'Register',
                value: shift.registerName,
              ),
              _ReportLine(
                label: 'Opened',
                value: _dateTime(shift.openedAt),
              ),
              if (shift.closedAt != null)
                _ReportLine(label: 'Closed', value: _dateTime(shift.closedAt!)),
              const Divider(height: 22),
              _ReportLine(
                label: 'Sales',
                value: '${totals.saleCount} · ${formatUgx(totals.saleTotal)}',
              ),
              _ReportLine(
                label: 'Discounts',
                value: formatUgx(totals.discountTotal),
              ),
              _ReportLine(label: 'Tax', value: formatUgx(totals.taxTotal)),
              _ReportLine(
                label: 'Collected',
                value: formatUgx(totals.amountPaid),
              ),
              if (totals.balanceDue > 0)
                _ReportLine(
                  label: 'Still owed',
                  value: formatUgx(totals.balanceDue),
                ),
              if (totals.returnCount > 0)
                _ReportLine(
                  label: 'Returns',
                  value:
                      '${totals.returnCount} · ${formatUgx(totals.returnTotal)}',
                ),
              const Divider(height: 22),
              _ReportLine(
                label: 'Opening float',
                value: formatUgx(shift.openingFloat),
              ),
              _ReportLine(label: 'Cash movement', value: formatUgx(cash)),
              _ReportLine(
                label: 'Expected cash',
                value: formatUgx(
                  shift.expectedCash ?? shift.openingFloat + cash,
                ),
                emphasis: true,
              ),
              if (shift.closingCash != null)
                _ReportLine(
                  label: 'Counted cash',
                  value: formatUgx(shift.closingCash!),
                ),
              if (shift.variance != null)
                _ReportLine(
                  label: 'Variance',
                  value: formatUgx(shift.variance!),
                  danger: shift.variance != 0,
                ),
              if (totals.tenders.isNotEmpty) ...[
                const Divider(height: 22),
                const Text(
                  'TAKINGS BY METHOD',
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                for (final tender in totals.tenders)
                  _ReportLine(
                    label: tender.methodName,
                    value: formatUgx(tender.amount),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

class _ReportLine extends StatelessWidget {
  const _ReportLine({
    required this.label,
    required this.value,
    this.emphasis = false,
    this.danger = false,
  });

  final String label;
  final String value;
  final bool emphasis;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: emphasis ? AppColors.ink : AppColors.inkSoft,
                fontSize: 12.5,
                fontWeight: emphasis ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: danger ? AppColors.redInk : AppColors.ink,
              fontSize: emphasis ? 14 : 12.5,
              fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

String _dateTime(DateTime value) {
  final local = value.toLocal();
  return '${local.day.toString().padLeft(2, '0')}/'
      '${local.month.toString().padLeft(2, '0')}/${local.year} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}
