import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/domain/cart_models.dart';
import '../../core/domain/tenant_settings.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/ui/widgets.dart';

/// Split-tender collector. Every configured payment method is offered; none is
/// hardcoded, and loyalty redemption is priced by the tenant setting.
Future<List<Tender>?> showPaymentSheet(
  BuildContext context,
  WidgetRef ref, {
  required int due,
  Customer? customer,
}) {
  return showModalBottomSheet<List<Tender>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (context) => _PaymentSheet(
      due: due,
      customer: customer,
      methods: ref.read(paymentMethodsProvider).valueOrNull ?? const [],
      settings: ref.read(tenantSettingsProvider),
    ),
  );
}

class _PaymentSheet extends ConsumerStatefulWidget {
  const _PaymentSheet({
    required this.due,
    required this.customer,
    required this.methods,
    required this.settings,
  });

  final int due;
  final Customer? customer;
  final List<PaymentMethod> methods;
  final TenantSettings settings;

  @override
  ConsumerState<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends ConsumerState<_PaymentSheet> {
  final Map<String, TextEditingController> _amounts =
      <String, TextEditingController>{};
  final Map<String, TextEditingController> _references =
      <String, TextEditingController>{};
  final Set<String> _selected = <String>{};

  List<PaymentMethod> get _methods {
    final rows = widget.methods
        .where((method) => method.isActive && method.deletedAt == null)
        .toList(growable: false)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return rows;
  }

  @override
  void initState() {
    super.initState();
    for (final method in _methods) {
      _amounts[method.id] = TextEditingController()..addListener(_recalculate);
      _references[method.id] = TextEditingController();
    }
    PaymentMethod? initial;
    for (final method in _methods) {
      if (method.methodType == 'cash') {
        initial = method;
        break;
      }
    }
    initial ??= _methods.isEmpty ? null : _methods.first;
    if (initial != null) {
      _selected.add(initial.id);
      _amounts[initial.id]!.text = widget.due.toString();
    }
  }

  @override
  void dispose() {
    for (final controller in _amounts.values) {
      controller
        ..removeListener(_recalculate)
        ..dispose();
    }
    for (final controller in _references.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _recalculate() {
    if (mounted) setState(() {});
  }

  int get _entered {
    var total = 0;
    for (final id in _selected) {
      total += parseMoney(_amounts[id]?.text ?? '') ?? 0;
    }
    return total;
  }

  double get _loyaltyValue => widget.settings.loyaltyPointValue;

  void _toggle(PaymentMethod method, bool selected) {
    setState(() {
      if (selected) {
        _selected.add(method.id);
        if ((parseMoney(_amounts[method.id]?.text ?? '') ?? 0) == 0) {
          final remaining = widget.due - _entered;
          _amounts[method.id]!.text = remaining > 0 ? remaining.toString() : '';
        }
      } else {
        _selected.remove(method.id);
        _amounts[method.id]!.clear();
      }
    });
  }

  void _fillRemaining(PaymentMethod method) {
    final other = _entered -
        (parseMoney(_amounts[method.id]?.text ?? '') ?? 0);
    final remaining = widget.due - other;
    setState(() {
      _amounts[method.id]!.text = remaining > 0 ? remaining.toString() : '0';
    });
  }

  void _submit() {
    if (_selected.isEmpty) {
      showToast(context, 'Choose at least one payment method.', tone: StatusTone.red);
      return;
    }
    final tenders = <Tender>[];
    for (final method in _methods) {
      if (!_selected.contains(method.id)) continue;
      final amount = parseMoney(_amounts[method.id]?.text ?? '') ?? 0;
      if (amount <= 0) {
        showToast(context, 'Enter an amount for ${method.name}.',
            tone: StatusTone.red);
        return;
      }
      final reference = _references[method.id]?.text.trim();
      if (method.requiresReference && (reference == null || reference.isEmpty)) {
        showToast(context, 'Enter the ${method.name} reference.',
            tone: StatusTone.red);
        return;
      }
      if (method.methodType == 'loyalty') {
        if (widget.customer == null) {
          showToast(context, 'Choose a customer to redeem points.',
              tone: StatusTone.red);
          return;
        }
        if (_loyaltyValue <= 0) {
          showToast(context, 'Loyalty points are not configured.',
              tone: StatusTone.red);
          return;
        }
        final points = amount / _loyaltyValue;
        if (points > widget.customer!.loyaltyPoints + 0.000001) {
          showToast(
            context,
            'Only ${formatPoints(widget.customer!.loyaltyPoints)} points are available.',
            tone: StatusTone.red,
          );
          return;
        }
      }
      if (method.methodType == 'credit') {
        if (widget.customer == null) {
          showToast(context, 'Choose a customer for a credit sale.',
              tone: StatusTone.red);
          return;
        }
        if (widget.customer!.creditLimit <= 0) {
          showToast(context, 'That customer has no credit limit.',
              tone: StatusTone.red);
          return;
        }
      }
      tenders.add(Tender(method: method, amount: amount, reference: reference));
    }
    final entered = tenders.fold<int>(0, (sum, tender) => sum + tender.amount);
    if (entered < widget.due) {
      showToast(
        context,
        'Collect ${formatUgx(widget.due - entered)} more to complete this sale.',
        tone: StatusTone.red,
      );
      return;
    }
    Navigator.of(context).pop(tenders);
  }

  @override
  Widget build(BuildContext context) {
    final methods = _methods;
    final entered = _entered;
    final remaining = widget.due - entered;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.92,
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
                            'Collect ${formatUgx(widget.due)}',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontSize: 21),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.customer == null
                                ? 'Split across as many methods as the customer needs.'
                                : '${widget.customer!.name} · '
                                    '${formatPoints(widget.customer!.loyaltyPoints)} points'
                                    '${widget.customer!.creditLimit > 0 ? ' · credit ${formatUgx(widget.customer!.creditLimit)}' : ''}',
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                              height: 1.4,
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
                const SizedBox(height: 18),
                if (methods.isEmpty)
                  const EmptyState(
                    icon: Icons.payments_outlined,
                    title: 'No payment methods',
                    message:
                        'Add at least one tender in Settings → Payments & pricing.',
                  )
                else
                  for (final method in methods) ...[
                    _TenderCard(
                      method: method,
                      selected: _selected.contains(method.id),
                      amount: _amounts[method.id]!,
                      reference: _references[method.id]!,
                      loyaltyValue: _loyaltyValue,
                      customer: widget.customer,
                      onToggle: (value) => _toggle(method, value),
                      onFillRemaining: () => _fillRemaining(method),
                    ),
                    const SizedBox(height: 10),
                  ],
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: remaining > 0 ? AppColors.amberTint : AppColors.greenTint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        remaining > 0
                            ? Icons.hourglass_bottom_outlined
                            : Icons.check_circle_outline,
                        size: 20,
                        color: remaining > 0
                            ? AppColors.amberInk
                            : AppColors.greenInk,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          remaining > 0
                              ? '${formatUgx(remaining)} still due'
                              : remaining < 0
                                  ? '${formatUgx(-remaining)} change'
                                  : 'Fully covered',
                          style: TextStyle(
                            color: remaining > 0
                                ? AppColors.amberInk
                                : AppColors.greenInk,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        formatUgx(entered),
                        style: TextStyle(
                          color: remaining > 0
                              ? AppColors.amberInk
                              : AppColors.greenInk,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: methods.isEmpty ? null : _submit,
                  icon: const Icon(Icons.check, size: 20),
                  label: const Text('Confirm payment'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TenderCard extends StatelessWidget {
  const _TenderCard({
    required this.method,
    required this.selected,
    required this.amount,
    required this.reference,
    required this.loyaltyValue,
    required this.customer,
    required this.onToggle,
    required this.onFillRemaining,
  });

  final PaymentMethod method;
  final bool selected;
  final TextEditingController amount;
  final TextEditingController reference;
  final double loyaltyValue;
  final Customer? customer;
  final ValueChanged<bool> onToggle;
  final VoidCallback onFillRemaining;

  @override
  Widget build(BuildContext context) {
    final points = loyaltyValue <= 0
        ? 0.0
        : (parseMoney(amount.text) ?? 0) / loyaltyValue;
    final inputFormatters = <TextInputFormatter>[
      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
    ];
    return Container(
      decoration: BoxDecoration(
        color: selected ? AppColors.slateTint : AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: selected ? AppColors.ink : AppColors.border,
          width: selected ? 1.4 : 1,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        children: [
          Row(
            children: [
              Checkbox(
                value: selected,
                onChanged: (value) => onToggle(value ?? false),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      method.name,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      method.methodType.toUpperCase(),
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                IconButton(
                  onPressed: onFillRemaining,
                  tooltip: 'Fill the remaining balance',
                  icon: const Icon(Icons.south_west, size: 18),
                ),
            ],
          ),
          if (selected) ...[
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    inputFormatters: inputFormatters,
                    decoration: const InputDecoration(
                      prefixText: 'UGX ',
                      hintText: '0',
                    ),
                  ),
                ),
                if (method.requiresReference) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: reference,
                      decoration: InputDecoration(hintText: '${method.name} reference'),
                    ),
                  ),
                ],
              ],
            ),
            if (method.methodType == 'loyalty')
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    loyaltyValue <= 0
                        ? 'Set the point value in Settings → Printing & loyalty.'
                        : '${formatPoints(points)} points'
                            '${customer == null ? ' · choose a customer' : ' of ${formatPoints(customer!.loyaltyPoints)}'}',
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            if (method.methodType == 'credit')
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    customer == null
                        ? 'Choose a customer to use credit.'
                        : 'Limit ${formatUgx(customer!.creditLimit)} · '
                            'this sale keeps the rest as a balance.',
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
