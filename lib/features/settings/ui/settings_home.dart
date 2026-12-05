import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/db/app_database.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/providers/pos_providers.dart';
import '../../../core/sync/sync_controller.dart';
import '../../../shared/ui/category_visuals.dart';
import '../../../shared/ui/widgets.dart';
import '../../settings/custom_fields/ui/custom_fields_screen.dart';
import '../../settings/documents/ui/document_templates_screen.dart';
import '../../settings/payments/ui/payments_pricing_screen.dart';
import '../../settings/printing/printing_settings_screen.dart';
import '../../settings/profile/ui/business_profile_screen.dart';
import '../../settings/sync/ui/cloud_sync_screen.dart';
import '../../settings/terminology/ui/terminology_screen.dart';
import '../../settings/workflow/ui/workflow_screen.dart';

class SettingsHome extends ConsumerWidget {
  const SettingsHome({super.key, required this.tenant});

  final Tenant tenant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = categoryFor(ref, tenant.category);
    final branch = ref.watch(mainBranchProvider);
    final subscription = ref.watch(subscriptionProvider).valueOrNull;
    final fieldCount = ref.watch(allCustomFieldsProvider).valueOrNull?.length ?? 0;
    final termCount = ref.watch(terminologyProvider).valueOrNull?.length ?? 0;
    final stageCount = ref.watch(workflowStagesProvider).valueOrNull?.length ?? 0;
    final templateCount =
        ref.watch(documentTemplatesProvider).valueOrNull?.length ?? 0;
    final paymentCount =
        ref.watch(paymentMethodsProvider).valueOrNull?.length ?? 0;
    final tierCount = ref.watch(priceTiersProvider).valueOrNull?.length ?? 0;
    final taxCount = ref.watch(taxRulesProvider).valueOrNull?.length ?? 0;
    final sync = ref.watch(syncControllerProvider);

    final productPlural = ref.watch(termPluralProvider('product')).toLowerCase();
    final customerPlural =
        ref.watch(termPluralProvider('customer')).toLowerCase();
    final orderPlural = ref.watch(termPluralProvider('order')).toLowerCase();
    final tierPlural =
        ref.watch(termPluralProvider('price_tier')).toLowerCase();

    final accent = colorFromHex(category?.accent ?? '#151A23');
    final trialDays = subscription?.trialEndsAt == null
        ? null
        : subscription!.trialEndsAt!.difference(DateTime.now().toUtc()).inDays;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            const BrandMark(size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tenant.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  const Text(
                    '0x9POS · Configuration',
                    style: TextStyle(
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
        actions: const [
          SyncBadge(),
          SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
              children: [
                _IdentityHeader(
                  tenant: tenant,
                  categoryName: category?.name ?? tenant.category,
                  categoryKey: tenant.category,
                  accent: accent,
                  branchName: branch?.name,
                  currency: tenant.currency,
                  trialDays: trialDays,
                ),
                const SizedBox(height: 24),
                const SectionHeader(
                  title: 'Configuration',
                  subtitle:
                      'Five engines decide how this business thinks. Every '
                      'value is yours to change — no rebuild required.',
                ),
                const SizedBox(height: 14),
                ResponsiveColumns(
                  minItemWidth: 300,
                  children: [
                    _EngineCard(
                      icon: Icons.tune_outlined,
                      title: 'Custom Fields',
                      description:
                          'Your own data on $productPlural, $customerPlural '
                          'and $orderPlural.',
                      meta: '$fieldCount definition${fieldCount == 1 ? '' : 's'}',
                      onTap: () => _open(context, const CustomFieldsScreen()),
                    ),
                    _EngineCard(
                      icon: Icons.translate_outlined,
                      title: 'Vocabulary',
                      description:
                          'Rename $productPlural, $orderPlural and every '
                          'other noun in the product.',
                      meta: '$termCount term${termCount == 1 ? '' : 's'}',
                      onTap: () => _open(context, const TerminologyScreen()),
                    ),
                    _EngineCard(
                      icon: Icons.account_tree_outlined,
                      title: '$orderPlural pipeline',
                      description:
                          'The stage journey, automatic stock effects and '
                          'manager gates.',
                      meta: '$stageCount stage${stageCount == 1 ? '' : 's'}',
                      onTap: () => _open(context, const WorkflowScreen()),
                    ),
                    _EngineCard(
                      icon: Icons.description_outlined,
                      title: 'Documents',
                      description:
                          'Receipts, invoices and labels composed from '
                          'editable blocks.',
                      meta:
                          '$templateCount template${templateCount == 1 ? '' : 's'}',
                      onTap: () => _open(context, const DocumentTemplatesScreen()),
                    ),
                    _EngineCard(
                      icon: Icons.payments_outlined,
                      title: 'Payments & pricing',
                      description:
                          'Tender types, $tierPlural and tax treatments, '
                          'mapped to the ledger.',
                      meta:
                          '$paymentCount tender${paymentCount == 1 ? '' : 's'} · '
                          '$tierCount tier${tierCount == 1 ? '' : 's'} · '
                          '$taxCount tax${taxCount == 1 ? '' : 's'}',
                      onTap: () =>
                          _open(context, const PaymentsPricingScreen()),
                    ),
                    _EngineCard(
                      icon: Icons.print_outlined,
                      title: 'Printing & till',
                      description:
                          'Receipt paper, a network thermal printer, barcode '
                          'labels, loyalty value and stock tolerance.',
                      meta: '${ref.watch(tenantSettingsProvider).printerPaper} · '
                          '${ref.watch(tenantSettingsProvider).printerMode == 'network' ? 'Network' : 'System'}',
                      onTap: () =>
                          _open(context, const PrintingSettingsScreen()),
                    ),
                    _EngineCard(
                      icon: Icons.storefront_outlined,
                      title: 'Business profile',
                      description:
                          'Legal name, TIN, contacts and the details printed '
                          'on every document.',
                      meta: tenant.currency,
                      onTap: () => _open(context, const BusinessProfileScreen()),
                    ),
                    _EngineCard(
                      icon: Icons.cloud_sync_outlined,
                      title: 'Cloud sync',
                      description:
                          'Link this device, watch the outbox drain and '
                          'resolve records that need attention.',
                      meta: !sync.enrolled
                          ? 'Not connected'
                          : sync.conflicts > 0
                              ? '${sync.conflicts} conflict'
                                  '${sync.conflicts == 1 ? '' : 's'}'
                              : sync.pending > 0
                                  ? '${sync.pending} pending'
                                  : 'Up to date',
                      onTap: () => _open(context, const CloudSyncScreen()),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                _FoundationFooter(tenant: tenant),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
  }
}

class _IdentityHeader extends StatelessWidget {
  const _IdentityHeader({
    required this.tenant,
    required this.categoryName,
    required this.categoryKey,
    required this.accent,
    required this.branchName,
    required this.currency,
    required this.trialDays,
  });

  final Tenant tenant;
  final String categoryName;
  final String categoryKey;
  final Color accent;
  final String? branchName;
  final String currency;
  final int? trialDays;

  @override
  Widget build(BuildContext context) {
    final trialTone = trialDays == null
        ? StatusTone.neutral
        : trialDays! < 0
            ? StatusTone.red
            : trialDays! <= 3
                ? StatusTone.amber
                : StatusTone.green;
    final trialLabel = trialDays == null
        ? 'Active'
        : trialDays! < 0
            ? 'Trial ended'
            : '$trialDays day${trialDays == 1 ? '' : 's'} left in trial';

    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 620;
          final identity = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(
                icon: categoryIcon(categoryKey),
                background: accent.withAlpha(28),
                foreground: accent,
                size: 56,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'WELCOME BACK',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tenant.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontSize: 25, letterSpacing: -0.7),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      [
                        categoryName,
                        if (branchName != null) branchName!,
                      ].join('  ·  '),
                      style: const TextStyle(
                        color: AppColors.inkSoft,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          final badges = Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: wide ? WrapAlignment.end : WrapAlignment.start,
            children: [
              StatusPill(
                label: trialLabel,
                tone: trialTone,
                icon: Icons.schedule_outlined,
              ),
              StatusPill(
                label: currency,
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
                badges,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: identity),
              const SizedBox(width: 16),
              badges,
            ],
          );
        },
      ),
    );
  }
}

class _EngineCard extends StatelessWidget {
  const _EngineCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.meta,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final String meta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon: icon, size: 44),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    color: AppColors.inkSoft,
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  meta,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.chevron_right,
              size: 20,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _FoundationFooter extends StatelessWidget {
  const _FoundationFooter({required this.tenant});

  final Tenant tenant;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(18),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 560;
          final copy = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: AppColors.green,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  const Text(
                    'PHASE 3 · ADAPTIVE COUNTER',
                    style: TextStyle(
                      color: Color(0xFF9AA4B2),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'The counter is live.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Sales, split payments, refunds, the workflow board, shifts and '
                'every document now run on the same offline-first ledger. Stock '
                'and payments commit locally and sync in the background.',
                style: TextStyle(
                  color: Color(0xFFB8C0CC),
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
            ],
          );
          final meta = Column(
            crossAxisAlignment: wide ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Text(
                tenant.timezone,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Data lives on this device',
                style: TextStyle(
                  color: Colors.white.withAlpha(153),
                  fontSize: 11.5,
                ),
              ),
            ],
          );
          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                copy,
                const SizedBox(height: 16),
                meta,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: copy),
              const SizedBox(width: 20),
              meta,
            ],
          );
        },
      ),
    );
  }
}
