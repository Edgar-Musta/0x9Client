import 'dart:convert';

import '../db/app_database.dart';

/// Typed view over `tenants.settings`.
///
/// The column stays a free-form JSON document because every module may add
/// keys, but the POS and document layer read it through this class so a missing
/// or malformed key always falls back to a sensible default.
class TenantSettings {
  const TenantSettings({
    this.loyaltyPointValue = 0,
    this.allowNegativeStock = false,
    this.printerMode = 'system',
    this.printerHost = '',
    this.printerPort = 9100,
    this.printerPaper = '80mm',
    this.autoPrintReceipt = true,
    this.labelWidthMm = 50,
    this.labelHeightMm = 30,
  });

  final double loyaltyPointValue;
  final bool allowNegativeStock;

  /// `system` opens the platform print dialog, `network` streams ESC/POS over
  /// raw TCP to a Wi-Fi/Ethernet printer.
  final String printerMode;
  final String printerHost;
  final int printerPort;
  final String printerPaper;
  final bool autoPrintReceipt;
  final double labelWidthMm;
  final double labelHeightMm;

  bool get loyaltyEnabled => loyaltyPointValue > 0;

  bool get networkPrinter => printerMode == 'network' && printerHost.isNotEmpty;

  factory TenantSettings.fromTenant(Tenant? tenant) {
    if (tenant == null) return const TenantSettings();
    Map<String, dynamic> raw;
    try {
      final decoded = jsonDecode(tenant.settings);
      raw = decoded is Map
          ? decoded.map((key, value) => MapEntry(key.toString(), value))
          : <String, dynamic>{};
    } on FormatException {
      raw = <String, dynamic>{};
    }
    final port = raw['printer_port'];
    return TenantSettings(
      loyaltyPointValue: _double(raw['loyalty_point_value']),
      allowNegativeStock: raw['allow_negative_stock'] == true,
      printerMode: _string(raw['printer_mode'], 'system'),
      printerHost: _string(raw['printer_host'], ''),
      printerPort: port is num ? port.round() : int.tryParse('$port') ?? 9100,
      printerPaper: _string(raw['printer_paper'], '80mm'),
      autoPrintReceipt: raw['auto_print_receipt'] != false,
      labelWidthMm: _double(raw['label_width_mm'], fallback: 50),
      labelHeightMm: _double(raw['label_height_mm'], fallback: 30),
    );
  }

  static double _double(Object? value, {double fallback = 0}) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? fallback;
    return fallback;
  }

  static String _string(Object? value, String fallback) {
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return fallback;
  }
}
