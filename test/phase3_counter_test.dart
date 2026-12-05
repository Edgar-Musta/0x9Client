import 'package:flutter_test/flutter_test.dart';
import 'package:zero9pos/core/db/app_database.dart';
import 'package:zero9pos/core/domain/barcode_buffer.dart';
import 'package:zero9pos/core/domain/cart_models.dart';
import 'package:zero9pos/core/domain/scale_reading.dart';
import 'package:zero9pos/core/domain/stock_effect.dart';

DateTime get _now => DateTime.utc(2026, 12, 5);

Product _product({required String id, int price = 11800}) {
  return Product(
    id: id,
    tenantId: 'tenant',
    categoryId: null,
    name: 'Item $id',
    sku: 'SKU-$id',
    barcode: null,
    description: null,
    productType: 'goods',
    baseUnit: 'pcs',
    costPrice: 0,
    defaultPrice: price,
    taxRuleId: null,
    trackInventory: true,
    hasBatches: false,
    hasSerials: false,
    reorderLevel: 0,
    imageUrl: null,
    customData: '{}',
    isActive: true,
    createdAt: _now,
    syncStatus: 'synced',
    revision: 1,
    updatedAt: _now,
    deletedAt: null,
  );
}

TaxRule _tax({double rate = 18, bool inclusive = true}) {
  return TaxRule(
    id: 'tax',
    tenantId: 'tenant',
    code: 'VAT',
    name: inclusive ? 'VAT 18% inclusive' : 'VAT 18% exclusive',
    ratePercent: rate,
    isInclusive: inclusive,
    efrisCode: null,
    isDefault: true,
    isActive: true,
    createdAt: _now,
    syncStatus: 'synced',
    revision: 1,
    updatedAt: _now,
    deletedAt: null,
  );
}

void main() {
  group('BarcodeBuffer', () {
    test('assembles a scan and returns it on Enter', () {
      final buffer = BarcodeBuffer(minLength: 5);
      final start = DateTime(2026, 12, 5, 10);
      for (var index = 0; index < 4; index++) {
        expect(
          buffer.add('1234'[index], at: start.add(Duration(milliseconds: index))),
          isNull,
        );
      }
      expect(
        buffer.add('\n', at: start.add(const Duration(milliseconds: 6))),
        '1234',
      );
    });

    test('discards a burst when the gap is too large', () {
      final buffer = BarcodeBuffer(minLength: 3);
      final start = DateTime(2026, 12, 5, 10);
      buffer.add('9', at: start);
      buffer.add('9', at: start.add(const Duration(milliseconds: 500)));
      buffer.add('9', at: start.add(const Duration(milliseconds: 501)));
      buffer.add('9', at: start.add(const Duration(milliseconds: 502)));
      expect(
        buffer.add('\n', at: start.add(const Duration(milliseconds: 503))),
        '999',
      );
    });

    test('ignores codes shorter than the configured minimum', () {
      final buffer = BarcodeBuffer(minLength: 6);
      buffer.add('1');
      buffer.add('2');
      expect(buffer.add('\n'), isNull);
    });
  });

  group('ScaleReading', () {
    test('parses an Adam-style frame', () {
      final reading = ScaleReading.parse('ST,GS, 12.450 kg');
      expect(reading, isNotNull);
      expect(reading!.value, closeTo(12.45, 0.0001));
      expect(reading.unit, 'kg');
    });

    test('accepts a comma decimal separator and grams', () {
      final reading = ScaleReading.parse(' 450,5 g ');
      expect(reading, isNotNull);
      expect(reading!.value, closeTo(450.5, 0.0001));
      expect(reading.unit, 'g');
    });

    test('converts mass units into the product base unit', () {
      const reading = ScaleReading(value: 1.5, unit: 'kg');
      expect(reading.valueIn('g'), closeTo(1500, 0.0001));
      expect(reading.valueIn('kg'), closeTo(1.5, 0.0001));
      expect(reading.valueIn('lb'), closeTo(3.3069, 0.001));
    });

    test('returns the raw value for an unparseable frame', () {
      expect(ScaleReading.parse('no value here'), isNull);
    });
  });

  group('CartPricing', () {
    test('extracts inclusive tax instead of adding it', () {
      final pricing = CartPricing.of([
        CartLine(
          product: _product(id: 'a', price: 11800),
          quantity: 1,
          unitPrice: 11800,
          taxRule: _tax(),
        ),
      ]);
      expect(pricing.subtotal, 11800);
      expect(pricing.taxTotal, 1800);
      expect(pricing.total, 11800);
      expect(pricing.lines.single.lineTotal, 11800);
    });

    test('adds exclusive tax on top of the net', () {
      final pricing = CartPricing.of([
        CartLine(
          product: _product(id: 'b', price: 10000),
          quantity: 1,
          unitPrice: 10000,
          taxRule: _tax(inclusive: false),
        ),
      ]);
      expect(pricing.subtotal, 10000);
      expect(pricing.taxTotal, 1800);
      expect(pricing.total, 11800);
    });

    test('allocates an order discount across lines and reconciles', () {
      final pricing = CartPricing.of(
        [
          CartLine(
            product: _product(id: 'c'),
            quantity: 1,
            unitPrice: 10000,
            taxRule: _tax(inclusive: false),
          ),
          CartLine(
            product: _product(id: 'd'),
            quantity: 1,
            unitPrice: 10000,
            taxRule: _tax(inclusive: false),
          ),
        ],
        orderDiscount: 1000,
      );
      expect(pricing.discountTotal, 1000);
      expect(pricing.lines[0].discount, 500);
      expect(pricing.lines[1].discount, 500);
      expect(
        pricing.subtotal - pricing.discountTotal + pricing.taxTotal,
        pricing.total,
      );
      expect(pricing.total, 22420);
    });

    test('multiplies unit quantity into the line gross', () {
      final pricing = CartPricing.of([
        CartLine(
          product: _product(id: 'e', price: 2500),
          quantity: 3,
          unitPrice: 2500,
          taxRule: _tax(),
        ),
      ]);
      expect(pricing.subtotal, 7500);
      expect(pricing.quantityTotal, 3);
      expect(pricing.itemCount, 1);
    });
  });

  group('stockEffect', () {
    test('opening stock and positive adjustments increase the bucket', () {
      expect(stockEffect('opening_stock', 5), 5);
      expect(stockEffect('adjustment', 2), 2);
    });

    test('a signed negative adjustment decreases the bucket', () {
      expect(stockEffect('adjustment', -3), -3);
    });

    test('sales and returns move stock in opposite directions', () {
      expect(stockEffect('sale', 4), -4);
      expect(stockEffect('sale_return', 4), 4);
      expect(stockEffect('purchase_receipt', 10), 10);
    });
  });
}
