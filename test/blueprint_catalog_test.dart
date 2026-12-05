import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero9pos/core/blueprints/blueprint_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BlueprintCatalog catalog;

  setUpAll(() async {
    catalog = await BlueprintCatalog.load(rootBundle);
  });

  test('the catalog exposes exactly the sixteen required categories', () {
    expect(catalog.version, 1);
    expect(catalog.currency, 'UGX');
    expect(catalog.country, 'UG');
    expect(catalog.categoryKeys.toSet(), kRequiredCategoryKeys.toSet());
    expect(catalog.categories.length, kRequiredCategoryKeys.length);
  });

  test('every category resolves to a complete, valid blueprint', () {
    for (final key in catalog.categoryKeys) {
      final blueprint = catalog.resolve(key);

      for (final termKey in kRequiredTermKeys) {
        final term = blueprint.terms[termKey];
        expect(term, isNotNull, reason: '$key is missing term "$termKey"');
        expect(term!.singular.trim(), isNotEmpty, reason: '$key $termKey');
        expect(term.plural.trim(), isNotEmpty, reason: '$key $termKey');
      }

      final initials = blueprint.workflow.where((s) => s.isInitial).length;
      final paid = blueprint.workflow.where((s) => s.isTerminalPaid).length;
      expect(initials, 1, reason: '$key needs one initial stage');
      expect(paid, 1, reason: '$key needs one paid stage');
      expect(blueprint.workflow, isNotEmpty);

      expect(blueprint.payments, isNotEmpty, reason: '$key payments');
      expect(
        blueprint.payments.every((p) => p.ledgerAccountCode.isNotEmpty),
        isTrue,
        reason: '$key payment ledger mapping',
      );

      expect(
        blueprint.taxes.where((t) => t.isDefault).length,
        1,
        reason: '$key needs one default tax rule',
      );
      expect(blueprint.priceTiers.where((t) => t.isDefault).length, 1,
          reason: '$key needs one default price tier');

      expect(blueprint.customFields, isNotEmpty,
          reason: '$key custom field seeds');
      for (final field in blueprint.customFields) {
        expect(field.entityType, isNotEmpty);
        expect(field.fieldKey, isNotEmpty);
        expect(field.label, isNotEmpty);
        if (field.dataType == 'dropdown') {
          expect(field.options, isNotEmpty,
              reason: '$key ${field.fieldKey} needs options');
        }
      }

      for (final kind in kRequiredTemplateKinds) {
        final matches =
            blueprint.templates.where((template) => template.kind == kind);
        expect(matches, isNotEmpty, reason: '$key is missing $kind');
        expect(matches.where((t) => t.isDefault).length, lessThanOrEqualTo(1));
        final blocks = matches.first.layout['blocks'];
        expect(blocks, isA<List<dynamic>>());
        expect((blocks as List<dynamic>), isNotEmpty);
        for (final block in blocks) {
          expect(block, isA<Map>());
          expect(
            kTemplateBlockTypes.contains((block as Map)['type']),
            isTrue,
            reason: '$key $kind has an unknown block',
          );
        }
      }
    }
  });

  test('restaurant inherits food vocabulary and surviving retail terms', () {
    final restaurant = catalog.resolve('restaurant');
    expect(restaurant.term('product').singular, 'Dish');
    expect(restaurant.term('product').plural, 'Dishes');
    expect(restaurant.term('unit_space').singular, 'Table');
    expect(restaurant.term('order').singular, 'Order');
    expect(restaurant.term('supplier').singular, 'Supplier');
  });

  test('category overrides replace the base vocabulary keys they name', () {
    final pharmacy = catalog.resolve('pharmacy');
    expect(pharmacy.term('product').singular, 'Medicine');
    expect(pharmacy.term('product').plural, 'Medicines');
    expect(pharmacy.term('unit_space').singular, 'Counter');
    expect(pharmacy.term('category').singular, 'Drug Class');
    expect(pharmacy.term('supplier').singular, 'Supplier');
  });

  test('an unknown category raises a FormatException', () {
    expect(
      () => catalog.resolve('spaceship_parts'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => catalog.categoryByKey('spaceship_parts'),
      throwsA(isA<FormatException>()),
    );
  });
}
