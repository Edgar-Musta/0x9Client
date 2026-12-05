import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/security/local_credentials.dart';
import '../../../../shared/ui/category_visuals.dart';
import '../../../../shared/ui/widgets.dart';

class BusinessProfileScreen extends ConsumerStatefulWidget {
  const BusinessProfileScreen({super.key});

  @override
  ConsumerState<BusinessProfileScreen> createState() =>
      _BusinessProfileScreenState();
}

class _BusinessProfileScreenState extends ConsumerState<BusinessProfileScreen> {
  late final TextEditingController _name;
  late final TextEditingController _tin;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _address;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    _name = TextEditingController(text: tenant?.name ?? '');
    _tin = TextEditingController(text: tenant?.tin ?? '');
    _phone = TextEditingController(text: tenant?.phone ?? '');
    _email = TextEditingController(text: tenant?.email ?? '');
    _address = TextEditingController(text: tenant?.address ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _tin.dispose();
    _phone.dispose();
    _email.dispose();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    final subscription = ref.watch(subscriptionProvider).valueOrNull;
    final branch = ref.watch(mainBranchProvider);
    final category = tenant == null ? null : categoryFor(ref, tenant.category);
    if (tenant == null) {
      return const SettingsScaffold(
        title: 'Business profile',
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final accent = colorFromHex(category?.accent ?? '#151A23');
    final trialDays = subscription?.trialEndsAt == null
        ? null
        : subscription!.trialEndsAt!.difference(DateTime.now().toUtc()).inDays;
    final trialLabel = trialDays == null
        ? 'Active'
        : trialDays < 0
            ? 'Trial ended'
            : '$trialDays day${trialDays == 1 ? '' : 's'} left';

    return SettingsScaffold(
      title: 'Business profile',
      subtitle: 'The identity printed on every document.',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          SurfaceCard(
            padding: const EdgeInsets.all(18),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 560;
                final identity = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconBadge(
                      icon: categoryIcon(tenant.category),
                      background: accent.withAlpha(28),
                      foreground: accent,
                      size: 54,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tenant.name,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontSize: 22),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              category?.name ?? tenant.category,
                              if (branch != null) branch.name,
                            ].join('  ·  '),
                            style: const TextStyle(
                              color: AppColors.inkSoft,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
                final pills = Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusPill(
                      label: trialLabel,
                      tone: trialDays != null && trialDays < 0
                          ? StatusTone.red
                          : StatusTone.green,
                      icon: Icons.schedule_outlined,
                    ),
                    StatusPill(
                      label: tenant.currency,
                      tone: StatusTone.neutral,
                      icon: Icons.payments_outlined,
                    ),
                  ],
                );
                if (!wide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      identity,
                      const SizedBox(height: 14),
                      pills,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: identity),
                    const SizedBox(width: 16),
                    pills,
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 18),
          SurfaceCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  title: 'Identity',
                  subtitle:
                      'These values fill the {{tenant.*}} tokens used by '
                      'receipts, invoices and quotations.',
                ),
                const SizedBox(height: 16),
                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: AppColors.redTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: AppColors.redInk,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                const FormFieldLabel('Business name', required: true),
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    hintText: 'e.g. Nakato General Store',
                  ),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 520;
                    final tin = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FormFieldLabel('TIN'),
                        TextFormField(
                          controller: _tin,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            hintText: 'URA taxpayer number',
                          ),
                        ),
                      ],
                    );
                    final phone = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const FormFieldLabel('Phone'),
                        TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            hintText: '+256 7XX XXX XXX',
                          ),
                        ),
                      ],
                    );
                    if (!wide) {
                      return Column(
                        children: [
                          tin,
                          const SizedBox(height: 12),
                          phone,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: tin),
                        const SizedBox(width: 12),
                        Expanded(child: phone),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                const FormFieldLabel('Email'),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    hintText: 'accounts@example.ug',
                  ),
                ),
                const SizedBox(height: 12),
                const FormFieldLabel('Address'),
                TextFormField(
                  controller: _address,
                  minLines: 2,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Plot, street, city',
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _saving ? null : () => _save(tenant),
                    child: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save profile'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          SurfaceCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  title: 'Foundation',
                  subtitle:
                      'Chosen when the business was created. These settings '
                      'anchor the whole configuration.',
                ),
                const SizedBox(height: 13),
                _DetailRow(
                  label: 'Business type',
                  value: category?.name ?? tenant.category,
                  icon: categoryIcon(tenant.category),
                ),
                _DetailRow(
                  label: 'Currency',
                  value: tenant.currency,
                  icon: Icons.payments_outlined,
                ),
                _DetailRow(
                  label: 'Timezone',
                  value: tenant.timezone,
                  icon: Icons.public_outlined,
                ),
                _DetailRow(
                  label: 'Main branch',
                  value: branch == null
                      ? '—'
                      : '${branch.name} (${branch.code})',
                  icon: Icons.storefront_outlined,
                ),
                _DetailRow(
                  label: 'Staff accounts',
                  value:
                      '${ref.watch(staffProvider).valueOrNull?.length ?? 0}',
                  icon: Icons.badge_outlined,
                  isLast: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Changes are written to this device first and sync to the cloud '
            'when the connection is available.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 11.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _save(Tenant tenant) async {
    final name = _name.text.trim();
    final tin = _tin.text.trim();
    final phone = _phone.text.trim();
    final email = _email.text.trim();
    final address = _address.text.trim();

    if (name.isEmpty) {
      setState(() => _error = 'The business name cannot be empty.');
      return;
    }
    if (email.isNotEmpty && !LocalCredentials.emailPattern.hasMatch(email)) {
      setState(() => _error = 'Enter a valid email address or leave it blank.');
      return;
    }
    if (phone.isNotEmpty && !LocalCredentials.phonePattern.hasMatch(phone)) {
      setState(() => _error = 'Enter a valid phone number or leave it blank.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(databaseProvider).tenancyDao.updateProfile(
            tenantId: tenant.id,
            name: name,
            tin: tin.isEmpty ? null : tin,
            phone: phone.isEmpty ? null : phone,
            email: email.isEmpty ? null : email,
            address: address.isEmpty ? null : address,
          );
      if (!mounted) return;
      setState(() => _saving = false);
      showToast(context, 'Business profile saved.', tone: StatusTone.green);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'The profile could not be saved.';
      });
    }
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
    required this.icon,
    this.isLast = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: AppColors.border),
              ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: AppColors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.inkSoft,
                fontSize: 12.5,
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
