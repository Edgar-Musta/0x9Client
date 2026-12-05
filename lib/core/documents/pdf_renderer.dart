import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../shared/format/money.dart';
import '../text/humanize.dart';
import 'document_context.dart';

/// Interprets the tenant's block list for the `pdf` package.
///
/// The same block types drive thermal receipts and A4 invoices; only the page
/// format changes. Nothing about a particular industry appears here.
class PdfDocumentRenderer {
  Future<Uint8List> render(DocumentContext context) async {
    final document = pw.Document(title: context.templateName);
    final format = _pageFormat(context);
    if (context.isLabel) {
      document.addPage(
        pw.Page(
          pageFormat: format,
          margin: const pw.EdgeInsets.all(6),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            mainAxisAlignment: pw.MainAxisAlignment.center,
            children: _buildBlocks(context),
          ),
        ),
      );
    } else {
      document.addPage(
        pw.MultiPage(
          pageFormat: format,
          margin: pw.EdgeInsets.symmetric(
            horizontal: context.isCompact ? 10 : 36,
            vertical: context.isCompact ? 12 : 34,
          ),
          build: (_) => _buildBlocks(context),
        ),
      );
    }
    return document.save();
  }

  List<pw.Widget> _buildBlocks(DocumentContext context) {
    final widgets = <pw.Widget>[];
    for (final block in context.blocks) {
      final widget = _buildBlock(block, context);
      if (widget != null) widgets.add(widget);
    }
    return widgets;
  }

  pw.Widget? _buildBlock(
    Map<String, dynamic> block,
    DocumentContext context,
  ) {
    final type = block['type']?.toString() ?? '';
    final compact = context.isCompact;
    final label = context.isLabel;
    final centered = compact;
    final body = pw.TextStyle(
      fontSize: label ? 7 : (compact ? 8.5 : 10.5),
      color: PdfColors.black,
      lineSpacing: 1.4,
    );

    switch (type) {
      case 'header':
        final title = context.resolve(block['text']?.toString());
        final subtitle = context.resolve(block['subtitle']?.toString());
        return pw.Padding(
          padding: pw.EdgeInsets.only(bottom: compact ? 5 : 10),
          child: pw.Column(
            crossAxisAlignment: centered
                ? pw.CrossAxisAlignment.center
                : pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                title,
                textAlign: centered ? pw.TextAlign.center : pw.TextAlign.left,
                style: pw.TextStyle(
                  fontSize: label ? 8 : (compact ? 12 : 18),
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(
                  subtitle,
                  textAlign: centered ? pw.TextAlign.center : pw.TextAlign.left,
                  style: pw.TextStyle(
                    fontSize: label ? 6 : (compact ? 7.5 : 9.5),
                    color: PdfColors.grey700,
                  ),
                ),
              ],
            ],
          ),
        );
      case 'heading':
        return pw.Padding(
          padding: pw.EdgeInsets.only(top: 2, bottom: compact ? 4 : 8),
          child: pw.Text(
            context.resolve(block['text']?.toString()),
            textAlign: centered ? pw.TextAlign.center : pw.TextAlign.left,
            style: pw.TextStyle(
              fontSize: label ? 8 : (compact ? 10 : 13),
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        );
      case 'text':
        return pw.Padding(
          padding: pw.EdgeInsets.only(bottom: compact ? 3 : 5),
          child: pw.Text(
            context.resolve(block['text']?.toString()),
            textAlign: centered ? pw.TextAlign.center : pw.TextAlign.left,
            style: body.copyWith(
              color: centered ? PdfColors.grey700 : PdfColors.black,
            ),
          ),
        );
      case 'meta_row':
        return pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(
                width: compact ? 58 : 120,
                child: pw.Text(
                  context.resolve(block['label']?.toString()),
                  style: body.copyWith(color: PdfColors.grey600),
                ),
              ),
              pw.Expanded(
                child: pw.Text(
                  context.resolve(block['value']?.toString()),
                  textAlign: pw.TextAlign.right,
                  style: body.copyWith(fontWeight: pw.FontWeight.bold),
                ),
              ),
            ],
          ),
        );
      case 'divider':
        return pw.Padding(
          padding: pw.EdgeInsets.symmetric(vertical: compact ? 4 : 8),
          child: pw.Divider(height: 1, color: PdfColors.grey400),
        );
      case 'spacer':
        return pw.SizedBox(height: compact ? 6 : 12);
      case 'items_table':
        return _itemsTable(block, context, body);
      case 'totals':
        return _totals(block, context, body);
      case 'payments':
        return _payments(block, context, body);
      case 'qr':
        final value = context.resolve(block['value']?.toString());
        final caption = context.resolve(block['caption']?.toString());
        if (value.isEmpty) return null;
        return pw.Padding(
          padding: pw.EdgeInsets.symmetric(vertical: compact ? 5 : 9),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: value,
                width: compact ? 48 : 64,
                height: compact ? 48 : 64,
                drawText: false,
              ),
              if (caption.isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(
                  caption,
                  style: body.copyWith(
                    fontSize: compact ? 6.5 : 8,
                    color: PdfColors.grey600,
                  ),
                ),
              ],
            ],
          ),
        );
      case 'barcode':
        final value = context.resolve(block['value']?.toString());
        if (value.isEmpty) return null;
        return pw.Padding(
          padding: pw.EdgeInsets.symmetric(vertical: compact ? 4 : 8),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.BarcodeWidget(
                barcode: pw.Barcode.code128(),
                data: value,
                width: label ? 120 : 180,
                height: label ? 30 : 40,
                drawText: true,
                textStyle: pw.TextStyle(fontSize: label ? 6.5 : 8),
              ),
            ],
          ),
        );
      case 'footer':
        return pw.Padding(
          padding: pw.EdgeInsets.only(top: compact ? 6 : 12),
          child: pw.Text(
            context.resolve(block['text']?.toString()),
            textAlign: pw.TextAlign.center,
            style: body.copyWith(
              fontSize: compact ? 7 : 9,
              color: PdfColors.grey600,
            ),
          ),
        );
      default:
        return null;
    }
  }

  pw.Widget _itemsTable(
    Map<String, dynamic> block,
    DocumentContext context,
    pw.TextStyle body,
  ) {
    final compact = context.isCompact;
    final showAmount = block['show_amount'] != false;
    final header = body.copyWith(
      fontWeight: pw.FontWeight.bold,
      fontSize: compact ? 7 : 8.5,
      color: PdfColors.grey700,
    );
    final itemLabel = context.label(block, 'item', humanizeToken('item'));
    final qtyLabel = context.label(block, 'quantity', humanizeToken('quantity'));
    final amountLabel = context.label(block, 'amount', humanizeToken('amount'));
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(vertical: compact ? 3 : 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Row(
            children: [
              pw.Expanded(
                flex: 5,
                child: pw.Text(itemLabel, style: header),
              ),
              pw.SizedBox(
                width: compact ? 24 : 34,
                child: pw.Text(
                  qtyLabel,
                  textAlign: pw.TextAlign.center,
                  style: header,
                ),
              ),
              if (showAmount)
                pw.SizedBox(
                  width: compact ? 48 : 68,
                  child: pw.Text(
                    amountLabel,
                    textAlign: pw.TextAlign.right,
                    style: header,
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 3),
          for (var index = 0; index < context.items.length; index++) ...[
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 5,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(context.items[index].name, style: body),
                      pw.Text(
                        '${formatUgxPlain(context.items[index].unitPrice)} / '
                        '${context.items[index].unitName}',
                        style: body.copyWith(
                          fontSize: compact ? 6 : 7.5,
                          color: PdfColors.grey600,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(
                  width: compact ? 24 : 34,
                  child: pw.Text(
                    formatQuantity(context.items[index].quantity),
                    textAlign: pw.TextAlign.center,
                    style: body,
                  ),
                ),
                if (showAmount)
                  pw.SizedBox(
                    width: compact ? 48 : 68,
                    child: pw.Text(
                      formatUgxPlain(context.items[index].lineTotal),
                      textAlign: pw.TextAlign.right,
                      style: body.copyWith(fontWeight: pw.FontWeight.bold),
                    ),
                  ),
              ],
            ),
            if (index != context.items.length - 1)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 2),
                child: pw.Divider(height: 0.5, color: PdfColors.grey300),
              ),
          ],
        ],
      ),
    );
  }

  pw.Widget _totals(
    Map<String, dynamic> block,
    DocumentContext context,
    pw.TextStyle body,
  ) {
    final compact = context.isCompact;
    final totals = context.totals;
    final rows = <pw.Widget>[];
    void add(String key, String fallback, int amount, {bool bold = false}) {
      if (amount == 0 && key != 'total') return;
      rows.add(pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(
                context.label(block, key, humanizeToken(fallback)),
                style: body.copyWith(
                  fontWeight: bold ? pw.FontWeight.bold : null,
                  color: bold ? PdfColors.black : PdfColors.grey700,
                ),
              ),
            ),
            pw.Text(
              formatUgx(amount),
              style: body.copyWith(
                fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                fontSize: bold ? (compact ? 10 : 12) : null,
              ),
            ),
          ],
        ),
      ));
    }

    add('subtotal', 'subtotal', totals.subtotal);
    add('discount', 'discount', totals.discount);
    add('tax', 'tax', totals.tax);
    rows.add(pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Divider(height: 0.5, color: PdfColors.grey500),
    ));
    add('total', 'total', totals.total, bold: true);
    add('paid', 'paid', totals.paid);
    add('balance', 'balance', totals.balance);
    add('change', 'change', totals.change);

    return pw.Padding(
      padding: pw.EdgeInsets.only(
        top: compact ? 4 : 8,
        left: compact ? 36 : 150,
      ),
      child: pw.Column(children: rows),
    );
  }

  pw.Widget _payments(
    Map<String, dynamic> block,
    DocumentContext context,
    pw.TextStyle body,
  ) {
    final compact = context.isCompact;
    final rows = <pw.Widget>[];
    for (final payment in context.payments) {
      rows.add(pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(payment.methodName, style: body),
                  if (payment.reference != null)
                    pw.Text(
                      payment.reference!,
                      style: body.copyWith(
                        fontSize: compact ? 6 : 7.5,
                        color: PdfColors.grey600,
                      ),
                    ),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  formatUgx(payment.amount),
                  style: body.copyWith(fontWeight: pw.FontWeight.bold),
                ),
                if (payment.status != 'completed')
                  pw.Text(
                    humanizeToken(payment.status),
                    style: body.copyWith(
                      fontSize: compact ? 6 : 7.5,
                      color: PdfColors.grey600,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ));
    }
    if (context.totals.change > 0) {
      rows.add(pw.Padding(
        padding: const pw.EdgeInsets.only(top: 2),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(
                context.label(block, 'change', humanizeToken('change')),
                style: body.copyWith(color: PdfColors.grey700),
              ),
            ),
            pw.Text(formatUgx(context.totals.change), style: body),
          ],
        ),
      ));
    }
    if (context.totals.balance > 0) {
      rows.add(pw.Padding(
        padding: const pw.EdgeInsets.only(top: 1),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(
                context.label(block, 'balance', humanizeToken('balance')),
                style: body.copyWith(color: PdfColors.grey700),
              ),
            ),
            pw.Text(formatUgx(context.totals.balance), style: body),
          ],
        ),
      ));
    }
    if (rows.isEmpty) return pw.SizedBox.shrink();
    return pw.Padding(
      padding: pw.EdgeInsets.only(top: compact ? 4 : 8),
      child: pw.Column(children: rows),
    );
  }

  PdfPageFormat _pageFormat(DocumentContext context) {
    switch (context.paperSize) {
      case '58mm':
        return PdfPageFormat.roll57;
      case '80mm':
        return PdfPageFormat.roll80;
      case 'A4':
        return PdfPageFormat.a4;
      default:
        final match =
            RegExp(r'(\d+(?:\.\d+)?)\s*x\s*(\d+(?:\.\d+)?)').firstMatch(
          context.paperSize,
        );
        if (context.isLabel && match != null) {
          final width = double.parse(match.group(1)!) * PdfPageFormat.mm;
          final height = double.parse(match.group(2)!) * PdfPageFormat.mm;
          return PdfPageFormat(width, height);
        }
        return context.isCompact ? PdfPageFormat.roll80 : PdfPageFormat.a4;
    }
  }
}
