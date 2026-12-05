import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/format/money.dart';
import '../../shared/ui/widgets.dart';
import '../catalog/customer_form.dart';

class CustomerSelection {
  const CustomerSelection({required this.confirmed, this.customer});

  final bool confirmed;
  final Customer? customer;
}

Future<CustomerSelection> showCustomerPicker(
  BuildContext context,
  WidgetRef ref, {
  Customer? current,
}) async {
  final result = await showDialog<CustomerSelection>(
    context: context,
    builder: (context) => _CustomerPicker(current: current),
  );
  return result ?? const CustomerSelection(confirmed: false);
}

class _CustomerPicker extends ConsumerStatefulWidget {
  const _CustomerPicker({this.current});

  final Customer? current;

  @override
  ConsumerState<_CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends ConsumerState<_CustomerPicker> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final created = await showCustomerForm(context, ref);
    if (created == null || !mounted) return;
    Navigator.of(context).pop(
      CustomerSelection(confirmed: true, customer: created),
    );
  }

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customersProvider).valueOrNull ??
        const <Customer>[];
    final query = _search.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? customers
        : customers
            .where((customer) =>
                customer.name.toLowerCase().contains(query) ||
                (customer.phone ?? '').toLowerCase().contains(query) ||
                (customer.email ?? '').toLowerCase().contains(query))
            .toList(growable: false);
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Row(
        children: [
          const Expanded(child: Text('Choose a customer')),
          TextButton.icon(
            onPressed: _create,
            icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
            label: const Text('New'),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _search,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search by name, phone or email',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    leading: const CircleAvatar(
                      backgroundColor: AppColors.slateTint,
                      child: Icon(Icons.person_outline, size: 20),
                    ),
                    title: const Text('Walk-in customer'),
                    subtitle: const Text('No name attached to this sale'),
                    trailing: widget.current == null
                        ? const Icon(Icons.check, color: AppColors.greenInk)
                        : null,
                    onTap: () => Navigator.of(context).pop(
                      const CustomerSelection(confirmed: true),
                    ),
                  ),
                  if (filtered.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Text(
                        'No customer matches that search.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.muted, fontSize: 13),
                      ),
                    ),
                  for (final customer in filtered)
                    ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: CircleAvatar(
                        backgroundColor: AppColors.blueTint,
                        child: Text(
                          customer.name.isEmpty
                              ? '?'
                              : String.fromCharCode(customer.name.runes.first)
                                  .toUpperCase(),
                          style: const TextStyle(
                            color: AppColors.blueInk,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      title: Text(customer.name),
                      subtitle: Text(
                        [
                          if ((customer.phone ?? '').isNotEmpty) customer.phone!,
                          '${formatPoints(customer.loyaltyPoints)} points',
                          if (customer.creditLimit > 0)
                            'credit ${formatUgx(customer.creditLimit)}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: widget.current?.id == customer.id
                          ? const Icon(Icons.check, color: AppColors.greenInk)
                          : const Icon(Icons.chevron_right, size: 18),
                      onTap: () => Navigator.of(context).pop(
                        CustomerSelection(confirmed: true, customer: customer),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(
            const CustomerSelection(confirmed: false),
          ),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
