import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/security/local_credentials.dart';
import '../data/onboarding_service.dart';

part 'onboarding_controller.g.dart';

enum OnboardingField {
  businessName,
  branchName,
  businessPhone,
  businessAddress,
  businessTin,
  ownerName,
  ownerEmail,
  ownerPassword,
  ownerPin,
}

class OnboardingState {
  const OnboardingState({
    this.step = 0,
    this.categoryKey,
    this.businessName = '',
    this.branchName = '',
    this.businessPhone = '',
    this.businessAddress = '',
    this.businessTin = '',
    this.ownerName = '',
    this.ownerEmail = '',
    this.ownerPassword = '',
    this.ownerPin = '',
    this.submitting = false,
    this.complete = false,
    this.error,
    this.fieldErrors = const <String, String>{},
  });

  final int step;
  final String? categoryKey;
  final String businessName;
  final String branchName;
  final String businessPhone;
  final String businessAddress;
  final String businessTin;
  final String ownerName;
  final String ownerEmail;
  final String ownerPassword;
  final String ownerPin;
  final bool submitting;
  final bool complete;
  final String? error;
  final Map<String, String> fieldErrors;

  static const int stepCount = 4;

  bool get canGoBack => step > 0 && !submitting;

  OnboardingState copyWith({
    int? step,
    String? categoryKey,
    String? businessName,
    String? branchName,
    String? businessPhone,
    String? businessAddress,
    String? businessTin,
    String? ownerName,
    String? ownerEmail,
    String? ownerPassword,
    String? ownerPin,
    bool? submitting,
    bool? complete,
    String? error,
    bool clearError = false,
    Map<String, String>? fieldErrors,
  }) {
    return OnboardingState(
      step: step ?? this.step,
      categoryKey: categoryKey ?? this.categoryKey,
      businessName: businessName ?? this.businessName,
      branchName: branchName ?? this.branchName,
      businessPhone: businessPhone ?? this.businessPhone,
      businessAddress: businessAddress ?? this.businessAddress,
      businessTin: businessTin ?? this.businessTin,
      ownerName: ownerName ?? this.ownerName,
      ownerEmail: ownerEmail ?? this.ownerEmail,
      ownerPassword: ownerPassword ?? this.ownerPassword,
      ownerPin: ownerPin ?? this.ownerPin,
      submitting: submitting ?? this.submitting,
      complete: complete ?? this.complete,
      error: clearError ? null : (error ?? this.error),
      fieldErrors: fieldErrors ?? this.fieldErrors,
    );
  }
}

@riverpod
class OnboardingController extends _$OnboardingController {
  @override
  OnboardingState build() => const OnboardingState();

  void selectCategory(String key) {
    final errors = Map<String, String>.from(state.fieldErrors)..remove('category');
    state = state.copyWith(categoryKey: key, fieldErrors: errors);
  }

  void update(OnboardingField field, String value) {
    final errors = Map<String, String>.from(state.fieldErrors)
      ..remove(field.name);
    // The phone field is validated against the service's `phone` key.
    if (field == OnboardingField.businessPhone) errors.remove('phone');
    OnboardingState next = state;
    switch (field) {
      case OnboardingField.businessName:
        next = state.copyWith(businessName: value);
        break;
      case OnboardingField.branchName:
        next = state.copyWith(branchName: value);
        break;
      case OnboardingField.businessPhone:
        next = state.copyWith(businessPhone: value);
        break;
      case OnboardingField.businessAddress:
        next = state.copyWith(businessAddress: value);
        break;
      case OnboardingField.businessTin:
        next = state.copyWith(businessTin: value);
        break;
      case OnboardingField.ownerName:
        next = state.copyWith(ownerName: value);
        break;
      case OnboardingField.ownerEmail:
        next = state.copyWith(ownerEmail: value);
        break;
      case OnboardingField.ownerPassword:
        next = state.copyWith(ownerPassword: value);
        break;
      case OnboardingField.ownerPin:
        next = state.copyWith(ownerPin: value);
        break;
    }
    state = next.copyWith(fieldErrors: Map.unmodifiable(errors));
  }

  bool next() {
    final errors = _validateStep(state.step);
    if (errors.isNotEmpty) {
      state = state.copyWith(fieldErrors: errors);
      return false;
    }
    if (state.step >= OnboardingState.stepCount - 1) return true;
    state = state.copyWith(
      step: state.step + 1,
      fieldErrors: const <String, String>{},
      clearError: true,
    );
    return true;
  }

  void back() {
    if (!state.canGoBack) return;
    state = state.copyWith(
      step: state.step - 1,
      clearError: true,
      fieldErrors: const <String, String>{},
    );
  }

  Future<bool> submit() async {
    if (state.submitting) return false;

    final errors = <String, String>{}
      ..addAll(_validateStep(0))
      ..addAll(_validateStep(1))
      ..addAll(_validateStep(2));
    if (errors.isNotEmpty) {
      state = state.copyWith(
        fieldErrors: errors,
        step: _stepFor(errors),
        error: 'Some details still need attention.',
      );
      return false;
    }

    final categoryKey = state.categoryKey;
    if (categoryKey == null) {
      state = state.copyWith(
        step: 0,
        fieldErrors: const {'category': 'Choose the kind of business you run.'},
      );
      return false;
    }

    state = state.copyWith(
      submitting: true,
      clearError: true,
      fieldErrors: const <String, String>{},
    );

    try {
      final service = OnboardingService(
        ref.read(databaseProvider),
        ref.read(blueprintCatalogProvider),
      );
      await service.createBusiness(
        categoryKey: categoryKey,
        businessName: state.businessName,
        branchName: state.branchName,
        ownerName: state.ownerName,
        ownerEmail: state.ownerEmail,
        ownerPassword: state.ownerPassword,
        ownerPin: state.ownerPin,
        phone: state.businessPhone,
        address: state.businessAddress,
        tin: state.businessTin,
      );
      state = state.copyWith(submitting: false, complete: true);
      return true;
    } on OnboardingValidationException catch (error) {
      state = state.copyWith(
        submitting: false,
        fieldErrors: error.fieldErrors,
        step: _stepFor(error.fieldErrors),
        error: 'Some details still need attention.',
      );
      return false;
    } on OnboardingException catch (error) {
      state = state.copyWith(submitting: false, error: error.message);
      return false;
    } catch (error) {
      state = state.copyWith(
        submitting: false,
        error: 'The business could not be created on this device. Try again.',
      );
      return false;
    }
  }

  Map<String, String> _validateStep(int step) {
    final errors = <String, String>{};
    switch (step) {
      case 0:
        if (state.categoryKey == null) {
          errors['category'] = 'Choose the kind of business you run.';
        }
        break;
      case 1:
        if (state.businessName.trim().runes.length < 2) {
          errors['businessName'] = 'Enter a business name of at least 2 characters.';
        }
        if (state.branchName.trim().isEmpty) {
          errors['branchName'] = 'Name this first location.';
        }
        final phone = state.businessPhone.trim();
        if (phone.isNotEmpty && !LocalCredentials.phonePattern.hasMatch(phone)) {
          errors['phone'] = 'Enter a valid phone number.';
        }
        break;
      case 2:
        if (state.ownerName.trim().isEmpty) {
          errors['ownerName'] = 'Enter the owner\'s full name.';
        }
        if (!LocalCredentials.emailPattern.hasMatch(state.ownerEmail.trim())) {
          errors['ownerEmail'] = 'Enter a valid email address.';
        }
        if (state.ownerPassword.runes.length < 8) {
          errors['ownerPassword'] = 'Use at least 8 characters.';
        }
        if (!LocalCredentials.pinPattern.hasMatch(state.ownerPin)) {
          errors['ownerPin'] = 'A quick PIN must be 4 to 6 digits.';
        }
        break;
    }
    return errors;
  }

  int _stepFor(Map<String, String> errors) {
    if (errors.containsKey('category')) return 0;
    if (errors.keys.any(
      (key) => const {'businessName', 'branchName', 'phone'}.contains(key),
    )) {
      return 1;
    }
    return 2;
  }
}
