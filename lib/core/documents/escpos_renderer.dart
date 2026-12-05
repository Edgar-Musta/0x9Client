import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';

import '../../shared/format/money.dart';
import '../text/humanize.dart';
import 'document_context.dart';

/// Interprets the same tenant block list for 58mm and 80mm ESC/POS printers.
///
/// This renderer is only used for the compact document kinds; A4 invoices and
/// labels always go through [PdfDocumentRenderer] because they need graphics.
class EscPosRenderer {
  Future<List<int>> render(DocumentContext context) async {
    final profile = await CapabilityProfile.load();
    final paper = context.paperSize == '58mm'
        ? PaperSize.mm58
        : PaperSize.mm80;
    final generator = Generator(paper, profile);
    generator.reset();
    final wide = context.paperSize != '58mm';
    final columns = wide ? 48 : 32;

    for (final block in context.blocks) {
      _drawBlock(generator, block, context, columns);
    }
    generator.feed(2);
    generator.cut();
    return generator.getBytes();
  }

  void _drawBlock(
    Generator generator,
    Map<String, dynamic> block,
    DocumentContext context,
    int columns,
  ) {
    final type = block['type']?.toString() ?? '';
    final bodyWidth = columns;
    const body = PosStyles(align: PosAlign.left);

    switch (type) {
      case 'header':
        final title = context.resolve(block['text']?.toString());
        final subtitle = context.resolve(block['subtitle']?.toString());
        _text(
          generator,
          title,
          columns ~/ 2,
          const PosStyles(
            align: PosAlign.center,
            bold: true,
            height: PosTextSize.size2,
            width: PosTextSize.size2,
          ),
        );
        if (subtitle.isNotEmpty) {
          _text(
            generator,
            subtitle,
            bodyWidth,
            const PosStyles(align: PosAlign.center, bold: true),
          );
        }
        generator.feed(1);
        return;
      case 'heading':
        _text(
          generator,
          context.resolve(block['text']?.toString()),
          bodyWidth,
          const PosStyles(align: PosAlign.center, bold: true),
        );
        return;
      case 'text':
        _text(
          generator,
          context.resolve(block['text']?.toString()),
          bodyWidth,
          const PosStyles(align: PosAlign.center),
        );
        return;
      case 'meta_row':
        final label = context.resolve(block['label']?.toString());
        final value = context.resolve(block['value']?.toString());
        generator.row([
          PosColumn(text: label, width: 4, styles: body),
          PosColumn(
            text: value,
            width: 8,
            styles: const PosStyles(align: PosAlign.right, bold: true),
          ),
        ]);
        return;
      case 'divider':
        generator.hr();
        return;
      case 'spacer':
        generator.feed(1);
        return;
      case 'items_table':
        _items(generator, block, context, columns);
        return;
      case 'totals':
        _totals(generator, block, context, columns);
        return;
      case 'payments':
        _payments(generator, block, context, columns);
        return;
      case 'qr':
        final value = context.resolve(block['value']?.toString());
        final caption = context.resolve(block['caption']?.toString());
        if (value.isEmpty) return;
        generator.feed(1);
        generator.qrcode(value, size: QRSize.size4, align: PosAlign.center);
        if (caption.isNotEmpty) {
          _text(
            generator,
            caption,
            bodyWidth,
            const PosStyles(align: PosAlign.center),
          );
        }
        return;
      case 'barcode':
        final value = context.resolve(block['value']?.toString());
        if (value.isEmpty) return;
        generator.feed(1);
        generator.barcode(
          Barcode.code128(value.codeUnits),
          width: 2,
          height: 60,
          align: PosAlign.center,
        );
        return;
      case 'footer':
        generator.feed(1);
        _text(
          generator,
          context.resolve(block['text']?.toString()),
          bodyWidth,
          const PosStyles(align: PosAlign.center),
        );
        return;
      default:
        return;
    }
  }

  void _items(
    Generator generator,
    Map<String, dynamic> block,
    DocumentContext context,
    int columns,
  ) {
    final itemChars = columns >= 48 ? 30 : 18;
    final showAmount = block['show_amount'] != false;
    final itemLabel = context.label(block, 'item', humanizeToken('item'));
    final qtyLabel = context.label(block, 'quantity', humanizeToken('quantity'));
    final amountLabel = context.label(block, 'amount', humanizeToken('amount'));
    generator.row([
      PosColumn(
        text: _fit(itemLabel, showAmount ? itemChars : columns - 4),
        width: showAmount ? 6 : 8,
        styles: const PosStyles(bold: true),
      ),
      PosColumn(
        text: qtyLabel,
        width: showAmount ? 2 : 4,
        styles: const PosStyles(align: PosAlign.center, bold: true),
      ),
      if (showAmount)
        PosColumn(
          text: amountLabel,
          width: 4,
          styles: const PosStyles(align: PosAlign.right, bold: true),
        ),
    ]);
    generator.hr();
    for (final item in context.items) {
      generator.row([
        PosColumn(
          text: _fit(item.name, showAmount ? itemChars : columns - 4),
          width: showAmount ? 6 : 8,
          styles: const PosStyles(),
        ),
        PosColumn(
          text: formatQuantity(item.quantity),
          width: showAmount ? 2 : 4,
          styles: const PosStyles(align: PosAlign.center),
        ),
        if (showAmount)
          PosColumn(
            text: formatUgxPlain(item.lineTotal),
            width: 4,
            styles: const PosStyles(align: PosAlign.right, bold: true),
          ),
      ]);
    }
  }

  void _totals(
    Generator generator,
    Map<String, dynamic> block,
    DocumentContext context,
    int columns,
  ) {
    final totals = context.totals;
    void line(String key, String fallback, int amount, {bool bold = false}) {
      if (amount == 0 && key != 'total') return;
      generator.row([
        PosColumn(
          text: context.label(block, key, humanizeToken(fallback)),
          width: 8,
          styles: PosStyles(bold: bold),
        ),
        PosColumn(
          text: formatUgx(amount),
          width: 4,
          styles: PosStyles(align: PosAlign.right, bold: bold),
        ),
      ]);
    }

    generator.hr();
    line('subtotal', 'subtotal', totals.subtotal);
    line('discount', 'discount', totals.discount);
    line('tax', 'tax', totals.tax);
    generator.hr();
    line('total', 'total', totals.total, bold: true);
    line('paid', 'paid', totals.paid);
    line('balance', 'balance', totals.balance);
    line('change', 'change', totals.change);
  }

  void _payments(
    Generator generator,
    Map<String, dynamic> block,
    DocumentContext context,
    int columns,
  ) {
    for (final payment in context.payments) {
      final name = payment.status == 'completed'
          ? payment.methodName
          : '${payment.methodName} (${humanizeToken(payment.status)})';
      generator.row([
        PosColumn(text: _fit(name, columns - 14), width: 8, styles: const PosStyles()),
        PosColumn(
          text: formatUgx(payment.amount),
          width: 4,
          styles: const PosStyles(align: PosAlign.right, bold: true),
        ),
      ]);
      if (payment.reference != null && payment.reference!.isNotEmpty) {
        _text(
          generator,
          payment.reference!,
          columns,
          const PosStyles(align: PosAlign.left),
        );
      }
    }
  }

  void _text(
    Generator generator,
    String raw,
    int width,
    PosStyles styles,
  ) {
    final value = _ascii(raw);
    if (value.isEmpty) return;
    for (final line in _wrap(value, width)) {
      generator.text(line, styles: styles);
    }
  }

  static String _fit(String value, int max) {
    final clean = _ascii(value);
    if (clean.length <= max) return clean;
    if (max <= 1) return clean.substring(0, max);
    return '${clean.substring(0, max - 1)}~';
  }

  static String _ascii(String value) {
    return value
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('•', '-')
        .replaceAll('·', '-')
        .replaceAll(RegExp(r'[^\x09\x0A\x0D\x20-\x7E]'), '?');
  }

  static List<String> _wrap(String value, int width) {
    final lines = <String>[];
    for (final paragraph in value.split('\n')) {
      if (paragraph.isEmpty) {
        lines.add('');
        continue;
      }
      var current = '';
      for (var word in paragraph.split(' ')) {
        while (word.length > width) {
          if (current.isNotEmpty) {
            lines.add(current);
            current = '';
          }
          lines.add(word.substring(0, width));
          word = word.substring(width);
        }
        final candidate = current.isEmpty ? word : '$current $word';
        if (candidate.length <= width) {
          current = candidate;
        } else {
          if (current.isNotEmpty) lines.add(current);
          current = word;
        }
      }
      if (current.isNotEmpty) lines.add(current);
    }
    return lines.isEmpty ? <String>[''] : lines;
  }
}
