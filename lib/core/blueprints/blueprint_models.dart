import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle;

/// The shared industry catalog. This file mirrors
/// `0x9Server/internal/blueprints/blueprints.go` exactly: the same merge,
/// inheritance and validation rules run locally so a business created offline
/// is identical to one created through the API.
const List<String> kRequiredTermKeys = <String>[
  'product',
  'category',
  'customer',
  'order',
  'order_item',
  'unit_space',
  'staff',
  'supplier',
  'branch',
  'stock',
  'purchase',
  'expense',
  'register_shift',
  'price_tier',
  'payment',
];

const List<String> kRequiredCategoryKeys = <String>[
  'wholesale',
  'shop',
  'pharmacy',
  'boutique',
  'supermarket',
  'electronics',
  'restaurant',
  'hardware',
  'salon',
  'bar',
  'hotel',
  'agrovet',
  'repairs',
  'liquor',
  'cafe',
  'apartments',
];

const List<String> kStageColors = <String>[
  'slate',
  'blue',
  'green',
  'amber',
  'red',
  'purple',
];

const List<String> kStageTriggerKeys = <String>[
  'deduct_stock_on_enter',
  'print_ticket_on_enter',
  'require_manager_pin',
  'is_terminal_paid_stage',
  'notify_kitchen',
  'allow_editing',
  'is_terminal',
];

const List<String> kTemplateKinds = <String>[
  'receipt_58',
  'receipt_80',
  'invoice_a4',
  'quotation_a4',
  'barcode_label',
  'kitchen_ticket',
];

const List<String> kRequiredTemplateKinds = <String>[
  'receipt_58',
  'receipt_80',
  'invoice_a4',
  'quotation_a4',
  'barcode_label',
];

const List<String> kTemplateBlockTypes = <String>[
  'header',
  'text',
  'heading',
  'meta_row',
  'divider',
  'spacer',
  'items_table',
  'totals',
  'payments',
  'qr',
  'barcode',
  'footer',
];

const List<String> kCustomFieldEntities = <String>[
  'product',
  'category',
  'customer',
  'order',
  'order_item',
  'supplier',
];

const List<String> kCustomFieldTypes = <String>[
  'text',
  'number',
  'date',
  'dropdown',
  'boolean',
  'barcode_serial_scan',
];

const List<String> kPaymentMethodTypes = <String>[
  'cash',
  'mobile_money',
  'card',
  'credit',
  'loyalty',
  'other',
];

final RegExp _keyPattern = RegExp(r'^[a-z][a-z0-9_]{1,63}$');

class BlueprintTerm {
  const BlueprintTerm({required this.singular, required this.plural});

  final String singular;
  final String plural;

  factory BlueprintTerm.fromJson(Map<String, dynamic> json) {
    return BlueprintTerm(
      singular: (json['singular'] as String?) ?? '',
      plural: (json['plural'] as String?) ?? '',
    );
  }
}

class BlueprintStage {
  const BlueprintStage({
    required this.key,
    required this.name,
    required this.color,
    required this.sortOrder,
    required this.isInitial,
    required this.isTerminalPaid,
    required this.triggers,
  });

  final String key;
  final String name;
  final String color;
  final int sortOrder;
  final bool isInitial;
  final bool isTerminalPaid;
  final Map<String, bool> triggers;

  factory BlueprintStage.fromJson(Map<String, dynamic> json) {
    final rawTriggers = json['triggers'];
    final triggers = <String, bool>{};
    if (rawTriggers is Map) {
      rawTriggers.forEach((key, value) {
        triggers[key.toString()] = value == true;
      });
    }
    return BlueprintStage(
      key: (json['key'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      color: (json['color'] as String?) ?? '',
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      isInitial: json['is_initial'] == true,
      isTerminalPaid: json['is_terminal_paid'] == true,
      triggers: Map.unmodifiable(triggers),
    );
  }
}

class BlueprintPaymentMethod {
  const BlueprintPaymentMethod({
    required this.code,
    required this.name,
    required this.type,
    required this.requiresReference,
    required this.ledgerAccountCode,
    required this.icon,
    required this.sortOrder,
    required this.isActive,
  });

  final String code;
  final String name;
  final String type;
  final bool requiresReference;
  final String ledgerAccountCode;
  final String icon;
  final int sortOrder;
  final bool isActive;

  factory BlueprintPaymentMethod.fromJson(Map<String, dynamic> json) {
    return BlueprintPaymentMethod(
      code: (json['code'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      type: (json['type'] as String?) ?? '',
      requiresReference: json['requires_reference'] == true,
      ledgerAccountCode: (json['ledger_account_code'] as String?) ?? '',
      icon: (json['icon'] as String?) ?? 'payments',
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      isActive: json['is_active'] != false,
    );
  }
}

class BlueprintTaxRule {
  const BlueprintTaxRule({
    required this.code,
    required this.name,
    required this.ratePercent,
    required this.isInclusive,
    required this.efrisCode,
    required this.isDefault,
  });

  final String code;
  final String name;
  final double ratePercent;
  final bool isInclusive;
  final String? efrisCode;
  final bool isDefault;

  factory BlueprintTaxRule.fromJson(Map<String, dynamic> json) {
    final efris = (json['efris_code'] as String?)?.trim();
    return BlueprintTaxRule(
      code: (json['code'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      ratePercent: (json['rate_percent'] as num?)?.toDouble() ?? 0,
      isInclusive: json['is_inclusive'] == true,
      efrisCode: efris == null || efris.isEmpty ? null : efris,
      isDefault: json['is_default'] == true,
    );
  }
}

class BlueprintPriceTier {
  const BlueprintPriceTier({
    required this.code,
    required this.name,
    required this.sortOrder,
    required this.isDefault,
  });

  final String code;
  final String name;
  final int sortOrder;
  final bool isDefault;

  factory BlueprintPriceTier.fromJson(Map<String, dynamic> json) {
    return BlueprintPriceTier(
      code: (json['code'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      isDefault: json['is_default'] == true,
    );
  }
}

class BlueprintCustomField {
  const BlueprintCustomField({
    required this.entityType,
    required this.fieldKey,
    required this.label,
    required this.dataType,
    required this.options,
    required this.isRequired,
    required this.showInPosGrid,
    required this.showOnReceipt,
    required this.showOnInvoice,
    required this.showInReports,
    required this.sortOrder,
  });

  final String entityType;
  final String fieldKey;
  final String label;
  final String dataType;
  final List<String> options;
  final bool isRequired;
  final bool showInPosGrid;
  final bool showOnReceipt;
  final bool showOnInvoice;
  final bool showInReports;
  final int sortOrder;

  factory BlueprintCustomField.fromJson(Map<String, dynamic> json) {
    final rawOptions = json['options'];
    return BlueprintCustomField(
      entityType: (json['entity_type'] as String?) ?? '',
      fieldKey: (json['field_key'] as String?) ?? '',
      label: (json['label'] as String?) ?? '',
      dataType: (json['data_type'] as String?) ?? '',
      options: rawOptions is List
          ? List<String>.unmodifiable(rawOptions.map((o) => o.toString()))
          : const <String>[],
      isRequired: json['is_required'] == true,
      showInPosGrid: json['show_in_pos_grid'] == true,
      showOnReceipt: json['show_on_receipt'] == true,
      showOnInvoice: json['show_on_invoice'] == true,
      showInReports: json['show_in_reports'] == true,
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

class BlueprintTemplate {
  const BlueprintTemplate({
    required this.kind,
    required this.name,
    required this.paperSize,
    required this.isDefault,
    required this.layout,
  });

  final String kind;
  final String name;
  final String paperSize;
  final bool isDefault;
  final Map<String, dynamic> layout;

  factory BlueprintTemplate.fromJson(Map<String, dynamic> json) {
    final rawLayout = json['layout'];
    final layout = rawLayout is Map
        ? Map<String, dynamic>.from(rawLayout)
        : <String, dynamic>{'blocks': <dynamic>[]};
    return BlueprintTemplate(
      kind: (json['kind'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      paperSize: (json['paper_size'] as String?) ?? '58mm',
      isDefault: json['is_default'] == true,
      layout: layout,
    );
  }
}

/// A partial definition: absent keys mean "inherit", exactly like the
/// Go `*Definition` merge.
class BlueprintDefinition {
  const BlueprintDefinition({
    this.terms,
    this.workflow,
    this.payments,
    this.taxes,
    this.priceTiers,
    this.customFields,
    this.templates,
  });

  final Map<String, BlueprintTerm>? terms;
  final List<BlueprintStage>? workflow;
  final List<BlueprintPaymentMethod>? payments;
  final List<BlueprintTaxRule>? taxes;
  final List<BlueprintPriceTier>? priceTiers;
  final List<BlueprintCustomField>? customFields;
  final List<BlueprintTemplate>? templates;

  static List<T>? _parseList<T>(
    dynamic value,
    T Function(Map<String, dynamic>) parse,
  ) {
    if (value == null) return null;
    return List<T>.unmodifiable(
      (value as List<dynamic>)
          .map((entry) => parse((entry as Map).cast<String, dynamic>())),
    );
  }

  factory BlueprintDefinition.fromJson(Map<String, dynamic> json) {
    Map<String, BlueprintTerm>? terms;
    final rawTerms = json['terms'];
    if (rawTerms is Map && rawTerms.isNotEmpty) {
      terms = <String, BlueprintTerm>{};
      rawTerms.forEach((key, value) {
        terms![key.toString()] = BlueprintTerm.fromJson(
          (value as Map).cast<String, dynamic>(),
        );
      });
      terms = Map<String, BlueprintTerm>.unmodifiable(terms);
    }
    return BlueprintDefinition(
      terms: terms,
      workflow: _parseList(json['workflow'], BlueprintStage.fromJson),
      payments:
          _parseList(json['payments'], BlueprintPaymentMethod.fromJson),
      taxes: _parseList(json['taxes'], BlueprintTaxRule.fromJson),
      priceTiers: _parseList(json['price_tiers'], BlueprintPriceTier.fromJson),
      customFields:
          _parseList(json['custom_fields'], BlueprintCustomField.fromJson),
      templates: _parseList(json['templates'], BlueprintTemplate.fromJson),
    );
  }
}

/// A fully resolved, validated definition for one category.
class ResolvedBlueprint {
  const ResolvedBlueprint({
    required this.terms,
    required this.workflow,
    required this.payments,
    required this.taxes,
    required this.priceTiers,
    required this.customFields,
    required this.templates,
  });

  final Map<String, BlueprintTerm> terms;
  final List<BlueprintStage> workflow;
  final List<BlueprintPaymentMethod> payments;
  final List<BlueprintTaxRule> taxes;
  final List<BlueprintPriceTier> priceTiers;
  final List<BlueprintCustomField> customFields;
  final List<BlueprintTemplate> templates;

  BlueprintTerm term(String key) {
    return terms[key] ??
        BlueprintTerm(
          singular: _humanizeKey(key),
          plural: '${_humanizeKey(key)}s',
        );
  }

  List<BlueprintTemplate> get requiredTemplates => List<BlueprintTemplate>.unmodifiable(
        templates.where((t) => kRequiredTemplateKinds.contains(t.kind)),
      );
}

class BlueprintBase {
  const BlueprintBase({required this.extendsKey, required this.definition});

  final String? extendsKey;
  final BlueprintDefinition definition;

  factory BlueprintBase.fromJson(Map<String, dynamic> json) {
    final rawExtends = (json['extends'] as String?)?.trim();
    return BlueprintBase(
      extendsKey: rawExtends == null || rawExtends.isEmpty ? null : rawExtends,
      definition: BlueprintDefinition.fromJson(json),
    );
  }
}

class BlueprintCategory {
  const BlueprintCategory({
    required this.key,
    required this.name,
    required this.icon,
    required this.accent,
    required this.base,
    required this.description,
    required this.overrides,
  });

  final String key;
  final String name;
  final String icon;
  final String accent;
  final String base;
  final String description;
  final BlueprintDefinition? overrides;

  factory BlueprintCategory.fromJson(Map<String, dynamic> json) {
    final rawOverrides = json['overrides'];
    return BlueprintCategory(
      key: (json['key'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      icon: (json['icon'] as String?) ?? 'store',
      accent: (json['accent'] as String?) ?? '#1A1F2B',
      base: (json['base'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      overrides: rawOverrides is Map && rawOverrides.isNotEmpty
          ? BlueprintDefinition.fromJson(
              Map<String, dynamic>.from(rawOverrides),
            )
          : null,
    );
  }
}

/// The validated catalog bundled with the app.
class BlueprintCatalog {
  BlueprintCatalog._({
    required this.version,
    required this.currency,
    required this.country,
    required this.timezone,
    required this.bases,
    required this.categories,
  }) {
    _build();
  }

  final int version;
  final String currency;
  final String country;
  final String timezone;
  final Map<String, BlueprintBase> bases;
  final List<BlueprintCategory> categories;

  final Map<String, ResolvedBlueprint> _resolved = <String, ResolvedBlueprint>{};

  static const String assetPath = 'assets/blueprints.json';

  static Future<BlueprintCatalog> load(AssetBundle bundle) async {
    final source = await bundle.loadString(assetPath);
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('The blueprint asset must be a JSON object.');
    }
    return BlueprintCatalog.fromJson(decoded);
  }

  factory BlueprintCatalog.fromJson(Map<String, dynamic> json) {
    final rawBases = json['bases'];
    final rawCategories = json['categories'];
    if (rawBases is! Map || rawCategories is! List) {
      throw const FormatException('The blueprint document is missing bases or categories.');
    }
    final bases = <String, BlueprintBase>{};
    rawBases.forEach((key, value) {
      bases[key.toString()] = BlueprintBase.fromJson(
        (value as Map).cast<String, dynamic>(),
      );
    });
    final categories = rawCategories
        .map((entry) => BlueprintCategory.fromJson(
              (entry as Map).cast<String, dynamic>(),
            ))
        .toList(growable: false);
    return BlueprintCatalog._(
      version: (json['version'] as num?)?.toInt() ?? 0,
      currency: (json['currency'] as String?) ?? '',
      country: (json['country'] as String?) ?? '',
      timezone: (json['timezone'] as String?) ?? '',
      bases: Map<String, BlueprintBase>.unmodifiable(bases),
      categories: List<BlueprintCategory>.unmodifiable(categories),
    );
  }

  void _build() {
    final errors = <String>[];
    if (version != 1) {
      errors.add('version must be 1, got $version');
    }
    if (currency != 'UGX') {
      errors.add('currency must be UGX');
    }
    if (country != 'UG') {
      errors.add('country must be UG');
    }
    if (timezone.isEmpty) {
      errors.add('timezone is required');
    }
    if (bases.isEmpty) {
      errors.add('no bases defined');
    }

    final seen = <String>{};
    for (final category in categories) {
      if (!_keyPattern.hasMatch(category.key)) {
        errors.add('category key "${category.key}" is invalid');
      }
      if (!seen.add(category.key)) {
        errors.add('duplicate category "${category.key}"');
      }
      if (category.name.isEmpty) {
        errors.add('category "${category.key}" has no name');
      }
      if (!bases.containsKey(category.base)) {
        errors.add(
          'category "${category.key}" references unknown base "${category.base}"',
        );
      }
    }
    for (final required in kRequiredCategoryKeys) {
      if (!seen.contains(required)) {
        errors.add('required category "$required" is missing');
      }
    }
    if (categories.length != kRequiredCategoryKeys.length) {
      errors.add(
        'exactly ${kRequiredCategoryKeys.length} categories are required, '
        'got ${categories.length}',
      );
    }
    if (errors.isNotEmpty) {
      throw FormatException('blueprints: ${errors.join('; ')}');
    }

    for (final category in categories) {
      try {
        final definition = _resolve(category.key);
        _validateDefinition(category.key, definition);
        _resolved[category.key] = definition;
      } on FormatException catch (error) {
        errors.add(error.message);
      }
    }
    if (errors.isNotEmpty) {
      throw FormatException('blueprints: ${errors.join('; ')}');
    }
  }

  ResolvedBlueprint _resolve(String categoryKey) {
    final category = categoryByKey(categoryKey);
    final base = _resolveBase(category.base, <String>{});
    final merged = _merge(base, category.overrides);
    return ResolvedBlueprint(
      terms: Map<String, BlueprintTerm>.unmodifiable(
        merged.terms ?? const <String, BlueprintTerm>{},
      ),
      workflow: merged.workflow ?? const <BlueprintStage>[],
      payments: merged.payments ?? const <BlueprintPaymentMethod>[],
      taxes: merged.taxes ?? const <BlueprintTaxRule>[],
      priceTiers: merged.priceTiers ?? const <BlueprintPriceTier>[],
      customFields: merged.customFields ?? const <BlueprintCustomField>[],
      templates: merged.templates ?? const <BlueprintTemplate>[],
    );
  }

  BlueprintDefinition _resolveBase(String name, Set<String> trail) {
    if (trail.contains(name)) {
      throw FormatException('base "$name" has a circular extends chain');
    }
    final entry = bases[name];
    if (entry == null) {
      throw FormatException('unknown base "$name"');
    }
    final nextTrail = <String>{...trail, name};
    final parent = entry.extendsKey == null
        ? const BlueprintDefinition()
        : _resolveBase(entry.extendsKey!, nextTrail);
    return _merge(parent, entry.definition);
  }

  BlueprintDefinition _merge(
    BlueprintDefinition base,
    BlueprintDefinition? overrides,
  ) {
    if (overrides == null) {
      return base;
    }
    final mergedTerms = <String, BlueprintTerm>{...?base.terms};
    if (overrides.terms != null) {
      mergedTerms.addAll(overrides.terms!);
    }
    return BlueprintDefinition(
      terms: mergedTerms,
      workflow: overrides.workflow ?? base.workflow,
      payments: overrides.payments ?? base.payments,
      taxes: overrides.taxes ?? base.taxes,
      priceTiers: overrides.priceTiers ?? base.priceTiers,
      customFields: overrides.customFields ?? base.customFields,
      templates: overrides.templates ?? base.templates,
    );
  }

  void _validateDefinition(String category, ResolvedBlueprint def) {
    final errors = <String>[];

    for (final key in kRequiredTermKeys) {
      final term = def.terms[key];
      if (term == null) {
        errors.add('$category: term "$key" is missing');
        continue;
      }
      if (term.singular.trim().isEmpty || term.plural.trim().isEmpty) {
        errors.add('$category: term "$key" must have singular and plural');
      }
    }

    if (def.workflow.isEmpty) {
      errors.add('$category: workflow must contain at least one stage');
    }
    final stageKeys = <String>{};
    var initials = 0;
    var paidStages = 0;
    for (final stage in def.workflow) {
      if (!_keyPattern.hasMatch(stage.key)) {
        errors.add('$category: stage key "${stage.key}" is invalid');
      }
      if (!stageKeys.add(stage.key)) {
        errors.add('$category: duplicate stage key "${stage.key}"');
      }
      if (stage.name.trim().isEmpty) {
        errors.add('$category: stage "${stage.key}" has no name');
      }
      if (!kStageColors.contains(stage.color)) {
        errors.add('$category: stage "${stage.key}" has invalid color "${stage.color}"');
      }
      if (stage.sortOrder <= 0) {
        errors.add('$category: stage "${stage.key}" needs a positive sort_order');
      }
      if (stage.isInitial) initials++;
      if (stage.isTerminalPaid || stage.triggers['is_terminal_paid_stage'] == true) {
        paidStages++;
      }
      for (final trigger in stage.triggers.keys) {
        if (!kStageTriggerKeys.contains(trigger)) {
          errors.add('$category: stage "${stage.key}" has unknown trigger "$trigger"');
        }
      }
    }
    if (initials != 1) {
      errors.add('$category: workflow must have exactly one initial stage, got $initials');
    }
    if (paidStages != 1) {
      errors.add('$category: workflow must have exactly one terminal paid stage, got $paidStages');
    }

    if (def.payments.isEmpty) {
      errors.add('$category: at least one payment method is required');
    }
    final paymentCodes = <String>{};
    for (final payment in def.payments) {
      if (!_keyPattern.hasMatch(payment.code)) {
        errors.add('$category: payment code "${payment.code}" is invalid');
      }
      if (!paymentCodes.add(payment.code)) {
        errors.add('$category: duplicate payment code "${payment.code}"');
      }
      if (!kPaymentMethodTypes.contains(payment.type)) {
        errors.add('$category: payment "${payment.code}" has invalid type "${payment.type}"');
      }
      if (payment.name.trim().isEmpty || payment.ledgerAccountCode.trim().isEmpty) {
        errors.add('$category: payment "${payment.code}" needs a name and ledger account code');
      }
    }

    if (def.taxes.isEmpty) {
      errors.add('$category: at least one tax rule is required');
    }
    final taxCodes = <String>{};
    var defaultTaxes = 0;
    for (final tax in def.taxes) {
      if (!_keyPattern.hasMatch(tax.code)) {
        errors.add('$category: tax code "${tax.code}" is invalid');
      }
      if (!taxCodes.add(tax.code)) {
        errors.add('$category: duplicate tax code "${tax.code}"');
      }
      if (tax.ratePercent < 0 || tax.ratePercent > 100) {
        errors.add('$category: tax "${tax.code}" rate must be between 0 and 100');
      }
      if (tax.isDefault) defaultTaxes++;
    }
    if (defaultTaxes != 1) {
      errors.add('$category: exactly one default tax rule is required, got $defaultTaxes');
    }

    if (def.priceTiers.isEmpty) {
      errors.add('$category: at least one price tier is required');
    }
    final tierCodes = <String>{};
    var defaultTiers = 0;
    for (final tier in def.priceTiers) {
      if (!_keyPattern.hasMatch(tier.code)) {
        errors.add('$category: price tier code "${tier.code}" is invalid');
      }
      if (!tierCodes.add(tier.code)) {
        errors.add('$category: duplicate price tier "${tier.code}"');
      }
      if (tier.name.trim().isEmpty) {
        errors.add('$category: price tier "${tier.code}" has no name');
      }
      if (tier.isDefault) defaultTiers++;
    }
    if (defaultTiers != 1) {
      errors.add('$category: exactly one default price tier is required, got $defaultTiers');
    }

    final fieldKeys = <String>{};
    for (final field in def.customFields) {
      if (!kCustomFieldEntities.contains(field.entityType)) {
        errors.add('$category: custom field "${field.fieldKey}" has invalid entity "${field.entityType}"');
      }
      if (!_keyPattern.hasMatch(field.fieldKey)) {
        errors.add('$category: custom field key "${field.fieldKey}" is invalid');
      }
      final dedupeKey = '${field.entityType}.${field.fieldKey}';
      if (!fieldKeys.add(dedupeKey)) {
        errors.add('$category: duplicate custom field "$dedupeKey"');
      }
      if (!kCustomFieldTypes.contains(field.dataType)) {
        errors.add('$category: custom field "${field.fieldKey}" has invalid type "${field.dataType}"');
      }
      if (field.dataType == 'dropdown' && field.options.isEmpty) {
        errors.add('$category: dropdown field "${field.fieldKey}" needs options');
      }
      if (field.label.trim().isEmpty) {
        errors.add('$category: custom field "${field.fieldKey}" has no label');
      }
    }

    if (def.templates.isEmpty) {
      errors.add('$category: at least one document template is required');
    }
    final foundKinds = <String>{};
    for (final template in def.templates) {
      if (!kTemplateKinds.contains(template.kind)) {
        errors.add('$category: template kind "${template.kind}" is invalid');
      }
      foundKinds.add(template.kind);
      final blocks = template.layout['blocks'];
      if (blocks is! List || blocks.isEmpty) {
        errors.add('$category: template "${template.kind}" has no blocks');
        continue;
      }
      for (final block in blocks) {
        if (block is! Map) {
          errors.add('$category: template "${template.kind}" has a malformed block');
          continue;
        }
        final type = block['type'];
        if (type is! String || !kTemplateBlockTypes.contains(type)) {
          errors.add('$category: template "${template.kind}" has unknown block "$type"');
        }
      }
    }
    for (final kind in kRequiredTemplateKinds) {
      if (!foundKinds.contains(kind)) {
        errors.add('$category: required template "$kind" is missing');
      }
    }

    if (errors.isNotEmpty) {
      throw FormatException('$category: ${errors.join('; ')}');
    }
  }

  BlueprintCategory categoryByKey(String key) {
    for (final category in categories) {
      if (category.key == key) return category;
    }
    throw FormatException('blueprints: unknown category "$key"');
  }

  ResolvedBlueprint resolve(String categoryKey) {
    final definition = _resolved[categoryKey];
    if (definition == null) {
      throw FormatException('blueprints: unknown category "$categoryKey"');
    }
    return definition;
  }

  List<String> get categoryKeys =>
      List<String>.unmodifiable(categories.map((c) => c.key));
}

String _humanizeKey(String key) {
  final parts = key.split('_').where((part) => part.isNotEmpty);
  if (parts.isEmpty) return key;
  return parts
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}
