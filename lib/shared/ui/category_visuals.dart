import 'package:flutter/material.dart';

import '../../app/theme.dart';

IconData categoryIcon(String key) {
  switch (key) {
    case 'wholesale':
      return Icons.inventory_2_outlined;
    case 'shop':
      return Icons.storefront_outlined;
    case 'pharmacy':
      return Icons.medication_outlined;
    case 'boutique':
      return Icons.checkroom_outlined;
    case 'supermarket':
      return Icons.local_grocery_store_outlined;
    case 'electronics':
      return Icons.devices_other_outlined;
    case 'restaurant':
      return Icons.restaurant_outlined;
    case 'hardware':
      return Icons.handyman_outlined;
    case 'salon':
      return Icons.content_cut_outlined;
    case 'bar':
      return Icons.local_bar_outlined;
    case 'hotel':
      return Icons.hotel_outlined;
    case 'agrovet':
      return Icons.agriculture_outlined;
    case 'repairs':
      return Icons.build_outlined;
    case 'liquor':
      return Icons.wine_bar_outlined;
    case 'cafe':
      return Icons.local_cafe_outlined;
    case 'apartments':
      return Icons.apartment_outlined;
    default:
      return Icons.store_outlined;
  }
}

IconData customFieldTypeIcon(String type) {
  switch (type) {
    case 'number':
      return Icons.tag_outlined;
    case 'date':
      return Icons.calendar_today_outlined;
    case 'dropdown':
      return Icons.list_alt_outlined;
    case 'boolean':
      return Icons.toggle_on_outlined;
    case 'barcode_serial_scan':
      return Icons.qr_code_scanner_outlined;
    default:
      return Icons.notes_outlined;
  }
}

String customFieldTypeLabel(String type) {
  switch (type) {
    case 'number':
      return 'Number';
    case 'date':
      return 'Date';
    case 'dropdown':
      return 'Dropdown';
    case 'boolean':
      return 'Yes / No';
    case 'barcode_serial_scan':
      return 'Barcode / serial';
    default:
      return 'Text';
  }
}

IconData paymentTypeIcon(String type) {
  switch (type) {
    case 'cash':
      return Icons.payments_outlined;
    case 'mobile_money':
      return Icons.smartphone_outlined;
    case 'card':
      return Icons.credit_card_outlined;
    case 'credit':
      return Icons.receipt_long_outlined;
    case 'loyalty':
      return Icons.stars_outlined;
    default:
      return Icons.account_balance_wallet_outlined;
  }
}

String paymentTypeLabel(String type) {
  switch (type) {
    case 'mobile_money':
      return 'Mobile money';
    case 'credit':
      return 'Store credit';
    case 'loyalty':
      return 'Points / loyalty';
    default:
      return type.isEmpty
          ? 'Other'
          : '${type[0].toUpperCase()}${type.substring(1)}';
  }
}

String templateKindLabel(String kind) {
  switch (kind) {
    case 'receipt_58':
      return '58mm receipt';
    case 'receipt_80':
      return '80mm receipt';
    case 'invoice_a4':
      return 'A4 invoice';
    case 'quotation_a4':
      return 'A4 quotation';
    case 'barcode_label':
      return 'Barcode label';
    case 'kitchen_ticket':
      return 'Kitchen ticket';
    default:
      return kind;
  }
}

IconData templateKindIcon(String kind) {
  switch (kind) {
    case 'receipt_58':
    case 'receipt_80':
      return Icons.receipt_long_outlined;
    case 'invoice_a4':
      return Icons.description_outlined;
    case 'quotation_a4':
      return Icons.request_quote_outlined;
    case 'barcode_label':
      return Icons.qr_code_2_outlined;
    case 'kitchen_ticket':
      return Icons.room_service_outlined;
    default:
      return Icons.article_outlined;
  }
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 42});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      alignment: Alignment.center,
      child: Text(
        '0x9',
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.32,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.8,
        ),
      ),
    );
  }
}
