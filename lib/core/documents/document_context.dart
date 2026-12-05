import 'dart:convert';

import '../db/app_database.dart';

/// One printable line. Quantities are in the unit the customer bought, while
/// stock has already been converted to base units elsewhere.
class DocumentItem {
  const DocumentItem({
    required this.name,
    required this.quantity,
    required this.unitName,
    required this.unitPrice,
    required this.discount,
    required this.taxAmount,
    required this.lineTotal,
  });

  final String name;
  final double quantity;
  final String unitName;
  final int unitPrice;
  final int discount;
  final int taxAmount;
  final int lineTotal;
}

class DocumentPaymentLine {
  const DocumentPaymentLine({
    required this.methodName,
    required this.amount,
    required this.status,
    this.reference,
  });

  final String methodName;
  final int amount;
  final String status;
  final String? reference;
}

class DocumentTotals {
  const DocumentTotals({
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.total,
    required this.paid,
    required this.balance,
    required this.change,
  });

  static const DocumentTotals zero = DocumentTotals(
    subtotal: 0,
    discount: 0,
    tax: 0,
    total: 0,
    paid: 0,
    balance: 0,
    change: 0,
  );

  final int subtotal;
  final int discount;
  final int tax;
  final int total;
  final int paid;
  final int balance;
  final int change;
}

/// Everything a template block can read, already resolved into strings.
///
/// Renderers never reach into the database: they interpret the tenant's block
/// list against this object, so the PDF and the thermal printer always agree.
class DocumentContext {
  const DocumentContext({
    required this.kind,
    required this.paperSize,
    required this.templateName,
    required this.blocks,
    required this.tokens,
    required this.items,
    required this.payments,
    required this.totals,
    required this.currency,
    required this.barcodeValue,
    required this.qrValue,
  });

  final String kind;
  final String paperSize;
  final String templateName;
  final List<Map<String, dynamic>> blocks;
  final Map<String, String> tokens;
  final List<DocumentItem> items;
  final List<DocumentPaymentLine> payments;
  final DocumentTotals totals;
  final String currency;
  final String barcodeValue;
  final String qrValue;

  bool get isCompact =>
      paperSize == '58mm' ||
      paperSize == '80mm' ||
      kind.startsWith('receipt') ||
      kind == 'kitchen_ticket' ||
      kind == 'barcode_label';

  bool get isLabel => kind == 'barcode_label';

  String resolve(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    return raw.replaceAllMapped(
      RegExp(r'\{\{([a-zA-Z0-9_.]+)\}\}'),
      (match) => tokens[match.group(1)] ?? '',
    );
  }

  /// A label a block can override. Falling back to the humanized key keeps the
  /// renderer free of business vocabulary while still producing readable output
  /// for a tenant-authored template that omits the optional `labels` map.
  String label(Map<String, dynamic> block, String key, String fallbackKey) {
    final labels = block['labels'];
    if (labels is Map) {
      final value = labels[key]?.toString();
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return fallbackKey;
  }
}

Map<String, dynamic> decodeLayout(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      final blocks = decoded['blocks'];
      if (blocks is List) {
        return {
          'blocks': [
            for (final block in blocks)
              if (block is Map)
                block.map((key, value) => MapEntry(key.toString(), value)),
          ],
        };
      }
    }
  } on FormatException {
    // Handled below.
  }
  return const {'blocks': <Map<String, dynamic>>[]};
}

List<Map<String, dynamic>> blocksOf(String layout) {
  final decoded = decodeLayout(layout);
  final blocks = decoded['blocks'];
  if (blocks is! List) return const <Map<String, dynamic>>[];
  return blocks.whereType<Map<String, dynamic>>().toList(growable: false);
}
