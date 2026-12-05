import 'dart:typed_data';

import 'package:printing/printing.dart';

import '../domain/tenant_settings.dart';
import 'document_context.dart';
import 'escpos_renderer.dart';
import 'pdf_renderer.dart';
import 'raw_printer.dart';

class PrintOutcome {
  const PrintOutcome({
    required this.sentToNetworkPrinter,
    this.fallbackReason,
  });

  final bool sentToNetworkPrinter;

  /// Set when a network printer was configured but could not be reached and the
  /// system print dialog was used instead.
  final String? fallbackReason;
}

/// Chooses between raw ESC/POS and the platform PDF dialog.
///
/// A4 documents and labels always use the PDF path. Receipts and work tickets
/// use the configured network printer when there is one, and gracefully fall
/// back to the system dialog if it is offline.
class PrintService {
  const PrintService();

  Future<PrintOutcome> printDocument(
    DocumentContext context,
    TenantSettings settings,
  ) async {
    if (context.isCompact && !context.isLabel && settings.networkPrinter) {
      try {
        final bytes = await EscPosRenderer().render(context);
        await sendRawTcp(
          host: settings.printerHost,
          port: settings.printerPort,
          bytes: bytes,
        );
        return const PrintOutcome(sentToNetworkPrinter: true);
      } catch (error) {
        await _printPdf(context);
        return PrintOutcome(
          sentToNetworkPrinter: false,
          fallbackReason: 'The network printer could not be reached ($error). '
              'The system print dialog was opened instead.',
        );
      }
    }
    await _printPdf(context);
    return const PrintOutcome(sentToNetworkPrinter: false);
  }

  Future<void> shareDocument(DocumentContext context) async {
    final bytes = await renderPdf(context);
    await Printing.sharePdf(bytes: bytes, filename: _filename(context));
  }

  Future<Uint8List> renderPdf(DocumentContext context) {
    return PdfDocumentRenderer().render(context);
  }

  Future<Uint8List> renderEscPos(DocumentContext context) async {
    final bytes = await EscPosRenderer().render(context);
    return Uint8List.fromList(bytes);
  }

  Future<void> _printPdf(DocumentContext context) async {
    final bytes = await renderPdf(context);
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: _filename(context),
    );
  }

  String _filename(DocumentContext context) {
    final reference = context.tokens['order.number'] ??
        context.tokens['product.sku'] ??
        context.templateName;
    final kind = context.kind.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '-');
    final cleanReference = reference.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '-');
    return '${kind}_$cleanReference.pdf';
  }
}
