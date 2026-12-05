import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/documents/document_service.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/ui/widgets.dart';

/// Prints the tenant's document for an order through whichever path the
/// settings select: raw ESC/POS over TCP, or the platform PDF dialog.
Future<void> printOrderDocument(
  BuildContext context,
  WidgetRef ref, {
  required String orderId,
  required String kind,
  bool quiet = false,
}) async {
  try {
    final service = ref.read(documentServiceProvider);
    final settings = ref.read(tenantSettingsProvider);
    final document = await service.forOrder(orderId: orderId, kind: kind);
    final outcome = await ref.read(printServiceProvider).printDocument(
          document,
          settings,
        );
    if (!context.mounted || quiet) return;
    showToast(
      context,
      outcome.sentToNetworkPrinter
          ? '${document.templateName} sent to the printer.'
          : outcome.fallbackReason ?? 'The print dialog is open.',
      tone: outcome.fallbackReason == null ? StatusTone.green : StatusTone.amber,
    );
  } on DocumentIssue catch (error) {
    if (!context.mounted) return;
    showToast(context, error.message, tone: StatusTone.red);
  } catch (error) {
    if (!context.mounted) return;
    showToast(context, '$error', tone: StatusTone.red);
  }
}

Future<void> printDefaultReceipt(
  BuildContext context,
  WidgetRef ref, {
  required String orderId,
}) {
  final paper = ref.read(tenantSettingsProvider).printerPaper;
  return printOrderDocument(
    context,
    ref,
    orderId: orderId,
    kind: paper == '58mm' ? 'receipt_58' : 'receipt_80',
  );
}

Future<void> printKitchenTicket(
  BuildContext context,
  WidgetRef ref, {
  required String orderId,
}) {
  return printOrderDocument(
    context,
    ref,
    orderId: orderId,
    kind: 'kitchen_ticket',
  );
}

Future<void> shareOrderDocument(
  BuildContext context,
  WidgetRef ref, {
  required String orderId,
  required String kind,
}) async {
  try {
    final document =
        await ref.read(documentServiceProvider).forOrder(orderId: orderId, kind: kind);
    await ref.read(printServiceProvider).shareDocument(document);
  } on DocumentIssue catch (error) {
    if (!context.mounted) return;
    showToast(context, error.message, tone: StatusTone.red);
  } catch (error) {
    if (!context.mounted) return;
    showToast(context, '$error', tone: StatusTone.red);
  }
}

/// The post-sale action sheet. It offers only documents the tenant actually
/// has templates for, so a missing template is never disguised as a fallback.
Future<void> showDocumentActions(
  BuildContext context,
  WidgetRef ref, {
  required String orderId,
  required String orderType,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (context) => _DocumentActions(
      orderId: orderId,
      orderType: orderType,
    ),
  );
}

class _DocumentActions extends ConsumerWidget {
  const _DocumentActions({required this.orderId, required this.orderType});

  final String orderId;
  final String orderType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paper = ref.watch(tenantSettingsProvider).printerPaper;
    final actions = <(IconData, String, String)>[
      if (orderType == 'quotation')
        (
          Icons.picture_as_pdf_outlined,
          'Quotation (A4)',
          'quotation_a4',
        )
      else ...[
        (
          Icons.print_outlined,
          'Thermal receipt (${paper == '58mm' ? '58' : '80'}mm)',
          paper == '58mm' ? 'receipt_58' : 'receipt_80',
        ),
        (Icons.receipt_long_outlined, 'Tax invoice (A4)', 'invoice_a4'),
        (Icons.soup_kitchen_outlined, 'Work ticket', 'kitchen_ticket'),
      ],
    ];
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SectionHeader(
                title: 'Documents',
                subtitle:
                    'Every layout comes from this tenant’s document templates.',
                trailing: IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                  tooltip: 'Close',
                ),
              ),
              const SizedBox(height: 12),
              for (final action in actions)
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: IconBadge(icon: action.$1, size: 40),
                  title: Text(action.$2),
                  trailing: const Icon(Icons.chevron_right, size: 18),
                  onTap: () async {
                    await printOrderDocument(
                      context,
                      ref,
                      orderId: orderId,
                      kind: action.$3,
                    );
                  },
                ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const IconBadge(
                  icon: Icons.ios_share_outlined,
                  size: 40,
                ),
                title: const Text('Share as PDF'),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () async {
                  await shareOrderDocument(
                    context,
                    ref,
                    orderId: orderId,
                    kind: orderType == 'quotation'
                        ? 'quotation_a4'
                        : orderType == 'return'
                            ? 'receipt_80'
                            : 'invoice_a4',
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
