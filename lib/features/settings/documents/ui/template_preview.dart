import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../shared/ui/category_visuals.dart';
import '../../../../shared/ui/widgets.dart';

/// A live, paper-shaped render of a template layout. Blocks are interpreted
/// exactly as the eventual print engine will interpret them; sample values
/// only fill the `{{tokens}}` that a real transaction would supply.
class TemplatePreviewScreen extends StatelessWidget {
  const TemplatePreviewScreen({
    super.key,
    required this.templateName,
    required this.kind,
    required this.paperSize,
    required this.blocks,
  });

  final String templateName;
  final String kind;
  final String paperSize;
  final List<Map<String, dynamic>> blocks;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(templateName),
            Text(
              '${templateKindLabel(kind)} · preview',
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
      body: Container(
        color: AppColors.canvas,
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Column(
                children: [
                  const StatusPill(
                    label: 'Sample data',
                    tone: StatusTone.blue,
                    icon: Icons.visibility_outlined,
                  ),
                  const SizedBox(height: 14),
                  TemplatePreview(
                    kind: kind,
                    paperSize: paperSize,
                    blocks: blocks,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TemplatePreview extends ConsumerWidget {
  const TemplatePreview({
    super.key,
    required this.kind,
    required this.paperSize,
    required this.blocks,
  });

  final String kind;
  final String paperSize;
  final List<Map<String, dynamic>> blocks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    final branch = ref.watch(mainBranchProvider);
    final term = ref.watch(termProvider('product'));
    final samples = _sampleValues(tenant, branch, kind, term);
    final compact = _isCompact(kind);
    final width = _paperWidth(paperSize, kind);

    return Container(
      width: width,
      constraints: const BoxConstraints(maxWidth: 620),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 14 : 30,
        vertical: compact ? 18 : 34,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(compact ? 8 : 4),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: const Color(0x14151A23),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: blocks.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 30),
              child: Text(
                'This template has no blocks yet.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < blocks.length; index++)
                  _buildBlock(
                    blocks[index],
                    samples,
                    compact: compact,
                    isLast: index == blocks.length - 1,
                  ),
              ],
            ),
    );
  }

  Widget _buildBlock(
    Map<String, dynamic> block,
    Map<String, String> samples, {
    required bool compact,
    required bool isLast,
  }) {
    final type = block['type']?.toString() ?? '';
    final center = kind.startsWith('receipt') ||
        kind == 'kitchen_ticket' ||
        kind == 'barcode_label';
    final base = TextStyle(
      color: AppColors.ink,
      fontSize: compact ? 10.5 : 12.5,
      height: 1.4,
    );

    switch (type) {
      case 'header':
        return Padding(
          padding: EdgeInsets.only(bottom: compact ? 7 : 12),
          child: Column(
            crossAxisAlignment:
                center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
            children: [
              Text(
                _resolve(block['text']?.toString(), samples),
                textAlign: center ? TextAlign.center : TextAlign.start,
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: compact ? 16 : 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  height: 1.15,
                ),
              ),
              if ((block['subtitle']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  _resolve(block['subtitle']?.toString(), samples),
                  textAlign: center ? TextAlign.center : TextAlign.start,
                  style: TextStyle(
                    color: AppColors.inkSoft,
                    fontSize: compact ? 9.5 : 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: compact ? 0 : 0.6,
                  ),
                ),
              ],
            ],
          ),
        );
      case 'heading':
        return Padding(
          padding: EdgeInsets.only(bottom: compact ? 6 : 10, top: 2),
          child: Text(
            _resolve(block['text']?.toString(), samples),
            textAlign: center ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              color: AppColors.ink,
              fontSize: compact ? 12.5 : 15,
              fontWeight: FontWeight.w700,
              letterSpacing: compact ? 0.4 : 0,
            ),
          ),
        );
      case 'text':
        return Padding(
          padding: EdgeInsets.only(bottom: compact ? 4 : 6),
          child: Text(
            _resolve(block['text']?.toString(), samples),
            textAlign: center ? TextAlign.center : TextAlign.start,
            style: base.copyWith(
              color: center ? AppColors.inkSoft : base.color,
              fontSize: compact ? 9.5 : 12,
            ),
          ),
        );
      case 'meta_row':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: compact ? 82 : 150,
                child: Text(
                  _resolve(block['label']?.toString(), samples),
                  style: base.copyWith(
                    color: AppColors.muted,
                    fontSize: compact ? 9.5 : 11.5,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  _resolve(block['value']?.toString(), samples),
                  textAlign: TextAlign.right,
                  style: base.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: compact ? 9.5 : 11.5,
                  ),
                ),
              ),
            ],
          ),
        );
      case 'divider':
        return Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 7 : 12),
          child: const Divider(height: 1, color: AppColors.border),
        );
      case 'spacer':
        return SizedBox(height: compact ? 10 : 20);
      case 'items_table':
        return _ItemsTable(compact: compact, term: samples['product.label'] ?? 'Item');
      case 'totals':
        return _Totals(compact: compact);
      case 'payments':
        return _Payments(compact: compact);
      case 'qr':
        return Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 8 : 14),
          child: Column(
            children: [
              Container(
                width: compact ? 54 : 72,
                height: compact ? 54 : 72,
                decoration: BoxDecoration(
                  color: AppColors.slateTint,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppColors.border),
                ),
                child: Icon(
                  Icons.qr_code_2,
                  size: compact ? 44 : 60,
                  color: AppColors.ink,
                ),
              ),
              if ((block['caption']?.toString() ?? '').isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  _resolve(block['caption']?.toString(), samples),
                  style: base.copyWith(
                    color: AppColors.muted,
                    fontSize: compact ? 8.5 : 10,
                  ),
                ),
              ],
            ],
          ),
        );
      case 'barcode':
        return Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 6 : 10),
          child: Column(
            children: [
              SizedBox(
                height: compact ? 34 : 46,
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _BarcodePainter(
                    _resolve(block['value']?.toString(), samples),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _resolve(block['value']?.toString(), samples),
                style: base.copyWith(
                  fontSize: compact ? 8.5 : 10,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        );
      case 'footer':
        return Padding(
          padding: EdgeInsets.only(top: compact ? 8 : 16, bottom: isLast ? 0 : 4),
          child: Text(
            _resolve(block['text']?.toString(), samples),
            textAlign: TextAlign.center,
            style: base.copyWith(
              color: AppColors.muted,
              fontSize: compact ? 9 : 11,
            ),
          ),
        );
      default:
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            '[$type]',
            style: base.copyWith(color: AppColors.muted),
          ),
        );
    }
  }

  static bool _isCompact(String kind) =>
      kind.startsWith('receipt') ||
      kind == 'barcode_label' ||
      kind == 'kitchen_ticket';

  static double _paperWidth(String paperSize, String kind) {
    switch (paperSize) {
      case '58mm':
        return 232;
      case '80mm':
        return 320;
      case 'A4':
        return 600;
      case 'label':
        return 280;
      default:
        return _isCompact(kind) ? 300 : 600;
    }
  }

  static Map<String, String> _sampleValues(
    Tenant? tenant,
    Branch? branch,
    String kind,
    String productTerm,
  ) {
    final title = switch (kind) {
      'invoice_a4' => 'TAX INVOICE',
      'quotation_a4' => 'QUOTATION',
      'kitchen_ticket' => 'KITCHEN TICKET',
      'barcode_label' => 'LABEL',
      _ => 'RECEIPT',
    };
    final date = DateFormat('d MMM yyyy').format(DateTime.now());
    return <String, String>{
      'tenant.name': tenant?.name ?? 'Your Business',
      'tenant.address': tenant?.address ?? 'Kampala, Uganda',
      'tenant.tin': tenant?.tin ?? '1000123456',
      'tenant.phone': tenant?.phone ?? '+256 700 000 000',
      'tenant.email': tenant?.email ?? 'hello@example.ug',
      'branch.name': branch?.name ?? 'Main branch',
      'document.title': title,
      'order.number': 'INV-000142',
      'order.date': date,
      'staff.name': 'Amina K.',
      'customer.name': 'Nakato Supplies',
      'customer.tax_id': '1000987654',
      'efris.qr_code': 'URA EFRIS verified',
      'product.name': 'Sample $productTerm',
      'product.barcode': '6901234567892',
      'product.price': formatUgx(12000),
      'product.label': productTerm,
    };
  }

  static String _resolve(String? raw, Map<String, String> samples) {
    if (raw == null || raw.isEmpty) return '';
    return raw.replaceAllMapped(
      RegExp(r'\{\{([a-zA-Z0-9_.]+)\}\}'),
      (match) => samples[match.group(1)] ?? '',
    );
  }
}

class _ItemsTable extends StatelessWidget {
  const _ItemsTable({required this.compact, required this.term});

  final bool compact;
  final String term;

  @override
  Widget build(BuildContext context) {
    final header = TextStyle(
      color: AppColors.muted,
      fontSize: compact ? 8.5 : 10,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
    );
    final cell = TextStyle(
      color: AppColors.ink,
      fontSize: compact ? 9.5 : 11.5,
      height: 1.35,
    );
    final items = <(String, String, int)>[
      ('Sample $term', '1', 12000),
      ('Another $term', '2', 8000),
    ];
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 4 : 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(flex: 5, child: Text('ITEM', style: header)),
              SizedBox(
                width: compact ? 24 : 34,
                child: Text('QTY', textAlign: TextAlign.center, style: header),
              ),
              SizedBox(
                width: compact ? 62 : 80,
                child: Text('AMOUNT', textAlign: TextAlign.right, style: header),
              ),
            ],
          ),
          SizedBox(height: compact ? 4 : 6),
          for (var i = 0; i < items.length; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Text(items[i].$1, style: cell),
                ),
                SizedBox(
                  width: compact ? 24 : 34,
                  child: Text(items[i].$2,
                      textAlign: TextAlign.center, style: cell),
                ),
                SizedBox(
                  width: compact ? 62 : 80,
                  child: Text(
                    formatUgx(items[i].$3),
                    textAlign: TextAlign.right,
                    style: cell.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            if (i != items.length - 1)
              Padding(
                padding: EdgeInsets.symmetric(vertical: compact ? 3 : 5),
                child: const Divider(height: 1, color: AppColors.border),
              ),
          ],
        ],
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final labelStyle = TextStyle(
      color: AppColors.muted,
      fontSize: compact ? 9.5 : 11.5,
    );
    final valueStyle = TextStyle(
      color: AppColors.ink,
      fontSize: compact ? 9.5 : 11.5,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: EdgeInsets.only(
        top: compact ? 6 : 10,
        left: compact ? 40 : 120,
      ),
      child: Column(
        children: [
          _line('Subtotal', formatUgx(28000), labelStyle, valueStyle),
          _line('Tax (18%)', formatUgx(5040), labelStyle, valueStyle),
          Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 4 : 6),
            child: const Divider(height: 1, color: AppColors.border),
          ),
          _line(
            'TOTAL',
            formatUgx(33040),
            labelStyle.copyWith(
              color: AppColors.ink,
              fontWeight: FontWeight.w700,
              fontSize: compact ? 11 : 14,
            ),
            valueStyle.copyWith(
              fontSize: compact ? 12 : 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(
    String label,
    String value,
    TextStyle labelStyle,
    TextStyle valueStyle,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: labelStyle)),
          Text(value, style: valueStyle),
        ],
      ),
    );
  }
}

class _Payments extends StatelessWidget {
  const _Payments({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      color: AppColors.inkSoft,
      fontSize: compact ? 9 : 11,
    );
    return Padding(
      padding: EdgeInsets.only(top: compact ? 6 : 10),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle_outline,
                  size: 12, color: AppColors.greenInk),
              const SizedBox(width: 4),
              Expanded(child: Text('Cash · UGX 50,000', style: style)),
              Text('Change UGX 16,960', style: style),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarcodePainter extends CustomPainter {
  const _BarcodePainter(this.value);

  final String value;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = AppColors.ink;
    final source = value.isEmpty ? '000000' : value;
    final units = source.codeUnits.fold<int>(0, (sum, unit) => sum + unit);
    const bars = 46;
    final unitWidth = size.width / (bars * 2);
    var x = 0.0;
    for (var i = 0; i < bars; i++) {
      final widthUnits = ((source.codeUnitAt(i % source.length) + i) % 3) + 1;
      if ((units + i) % 2 == 0) {
        canvas.drawRect(
          Rect.fromLTWH(x, 0, unitWidth * widthUnits, size.height),
          paint,
        );
      }
      x += unitWidth * (widthUnits + 1);
      if (x >= size.width) break;
    }
  }

  @override
  bool shouldRepaint(covariant _BarcodePainter oldDelegate) =>
      oldDelegate.value != value;
}

String formatUgx(int amount) {
  final formatted = NumberFormat.decimalPattern('en_UG').format(amount);
  return 'UGX $formatted';
}
