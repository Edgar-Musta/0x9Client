import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/blueprints/blueprint_models.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/seed/blueprint_seeder.dart';
import '../../../core/security/local_credentials.dart';

class OnboardingResult {
  const OnboardingResult({
    required this.tenantId,
    required this.branchId,
    required this.userId,
  });

  final String tenantId;
  final String branchId;
  final String userId;
}

class OnboardingException implements Exception {
  const OnboardingException(this.message);

  final String message;

  @override
  String toString() => message;
}

class OnboardingValidationException extends OnboardingException {
  const OnboardingValidationException(this.fieldErrors)
      : super('Please check the highlighted fields.');

  final Map<String, String> fieldErrors;
}

/// Creates a tenant entirely on-device. One SQLite transaction writes the
/// business, its trial, main branch, owner, chart of accounts and every
/// meta-engine row. If any step fails, nothing is persisted.
class OnboardingService {
  const OnboardingService(this.db, this.catalog);

  final AppDatabase db;
  final BlueprintCatalog catalog;

  static const Uuid _uuid = Uuid();

  Future<OnboardingResult> createBusiness({
    required String categoryKey,
    required String businessName,
    required String branchName,
    required String ownerName,
    required String ownerEmail,
    required String ownerPassword,
    required String ownerPin,
    String? phone,
    String? address,
    String? tin,
    Duration trial = const Duration(days: 14),
  }) async {
    final name = businessName.trim();
    final branch = branchName.trim();
    final owner = ownerName.trim();
    final email = ownerEmail.trim().toLowerCase();
    final trimmedPhone = _nullIfBlank(phone);
    final trimmedAddress = _nullIfBlank(address);
    final trimmedTin = _nullIfBlank(tin);

    BlueprintCategory category;
    try {
      category = catalog.categoryByKey(categoryKey);
    } on FormatException {
      throw const OnboardingException(
        'That business type is not part of this release.',
      );
    }
    final definition = catalog.resolve(categoryKey);

    final errors = <String, String>{};
    if (name.runes.length < 2 || name.runes.length > 120) {
      errors['businessName'] = 'Enter a business name of 2 to 120 characters.';
    }
    if (branch.runes.length < 1 || branch.runes.length > 120) {
      errors['branchName'] = 'Give this location a name.';
    }
    if (owner.runes.length < 1 || owner.runes.length > 120) {
      errors['ownerName'] = 'Enter the owner\'s full name.';
    }
    if (!LocalCredentials.emailPattern.hasMatch(email)) {
      errors['ownerEmail'] = 'Enter a valid email address.';
    }
    if (ownerPassword.runes.length < 8 || ownerPassword.runes.length > 200) {
      errors['ownerPassword'] = 'Use at least 8 characters.';
    }
    if (!LocalCredentials.pinPattern.hasMatch(ownerPin)) {
      errors['ownerPin'] = 'A quick PIN must be 4 to 6 digits.';
    }
    if (trimmedPhone != null &&
        !LocalCredentials.phonePattern.hasMatch(trimmedPhone)) {
      errors['phone'] = 'Enter a valid phone number.';
    }
    if (errors.isNotEmpty) {
      throw OnboardingValidationException(errors);
    }

    final existing = await db.tenancyDao.getTenant();
    if (existing != null) {
      throw const OnboardingException(
        'This device already has a business. Sign in instead of creating another.',
      );
    }

    final passwordHash = await LocalCredentials.hashSecret(ownerPassword);
    final pinHash = await LocalCredentials.hashSecret(ownerPin);

    final now = DateTime.now().toUtc();
    final tenantId = _uuid.v7();
    final branchId = _uuid.v7();
    final userId = _uuid.v7();
    final subscriptionId = _uuid.v7();
    final trialEnd = now.add(trial);

    await db.transaction(() async {
      final recheck = await db.tenancyDao.getTenant();
      if (recheck != null) {
        throw const OnboardingException(
          'This device already has a business. Sign in instead of creating another.',
        );
      }

      await db.into(db.tenants).insert(
            TenantsCompanion.insert(
              id: tenantId,
              name: name,
              slug: _slug(name, tenantId),
              category: category.key,
              currency: Value(catalog.currency),
              country: Value(catalog.country),
              timezone: Value(catalog.timezone),
              phone: Value(trimmedPhone),
              email: Value(email),
              address: Value(trimmedAddress),
              tin: Value(trimmedTin),
              settings: const Value('{}'),
              isActive: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await db.into(db.subscriptions).insert(
            SubscriptionsCompanion.insert(
              id: subscriptionId,
              tenantId: tenantId,
              plan: const Value('trial'),
              status: const Value('trialing'),
              trialEndsAt: Value(trialEnd),
              currentPeriodStart: now,
              currentPeriodEnd: Value(trialEnd),
              maxBranches: const Value(1),
              maxUsers: const Value(5),
              amount: const Value(0),
              currency: Value(catalog.currency),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await db.into(db.branches).insert(
            BranchesCompanion.insert(
              id: branchId,
              tenantId: tenantId,
              name: branch,
              code: 'MAIN',
              phone: Value(trimmedPhone),
              address: Value(trimmedAddress),
              isMain: const Value(true),
              isActive: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await db.into(db.users).insert(
            UsersCompanion.insert(
              id: userId,
              tenantId: tenantId,
              branchId: Value(branchId),
              name: owner,
              email: email,
              phone: Value(trimmedPhone),
              role: const Value('owner'),
              passwordHash: Value(passwordHash),
              pinHash: Value(pinHash),
              permissions: const Value('{}'),
              isActive: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final seeder = BlueprintSeeder(db);
      await seeder.seedLedger(tenantId);
      await seeder.seedDefinition(
        tenantId: tenantId,
        definition: definition,
      );
    });

    return OnboardingResult(
      tenantId: tenantId,
      branchId: branchId,
      userId: userId,
    );
  }

  static String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String _slug(String name, String tenantId) {
    var base = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.isEmpty) base = 'business';
    if (base.length > 40) {
      base = base.substring(0, 40).replaceAll(RegExp(r'-+$'), '');
    }
    final compact = tenantId.replaceAll('-', '');
    final suffix = compact.substring(compact.length - 8);
    return '$base-$suffix';
  }
}
