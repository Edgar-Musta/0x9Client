import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/blueprints/blueprint_models.dart';
import '../../../core/providers/app_providers.dart';
import '../../../shared/ui/category_visuals.dart';
import '../../../shared/ui/widgets.dart';
import '../application/onboarding_controller.dart';

class OnboardingWizard extends ConsumerWidget {
  const OnboardingWizard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(onboardingControllerProvider);
    final controller = ref.read(onboardingControllerProvider.notifier);
    final catalog = ref.watch(blueprintCatalogProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _WizardHeader(state: state),
                  const SizedBox(height: 20),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: KeyedSubtree(
                          key: ValueKey<int>(state.step),
                          child: _StepBody(
                            state: state,
                            controller: controller,
                            catalog: catalog,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (state.error != null) ...[
                    _ErrorBanner(message: state.error!),
                    const SizedBox(height: 10),
                  ],
                  _WizardFooter(state: state, controller: controller),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WizardHeader extends StatelessWidget {
  const _WizardHeader({required this.state});

  final OnboardingState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const BrandMark(),
            const SizedBox(width: 11),
            const Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '0x9POS',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                SizedBox(height: 1),
                Text(
                  'Business setup',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
            const Spacer(),
            const StatusPill(
              label: 'Saved on this device',
              tone: StatusTone.green,
              icon: Icons.offline_bolt_outlined,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: List<Widget>.generate(OnboardingState.stepCount, (index) {
            final completed = index < state.step;
            final current = index == state.step;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  right: index == OnboardingState.stepCount - 1 ? 0 : 6,
                ),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  height: 4,
                  decoration: BoxDecoration(
                    color: completed
                        ? AppColors.green
                        : current
                            ? AppColors.ink
                            : AppColors.border,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Text(
              'Step ${state.step + 1} of ${OnboardingState.stepCount}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.muted,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            const Text(
              'Takes about two minutes',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ],
    );
  }
}

class _StepBody extends StatelessWidget {
  const _StepBody({
    required this.state,
    required this.controller,
    required this.catalog,
  });

  final OnboardingState state;
  final OnboardingController controller;
  final BlueprintCatalog catalog;

  @override
  Widget build(BuildContext context) {
    switch (state.step) {
      case 0:
        return _CategoryStep(
          state: state,
          controller: controller,
          catalog: catalog,
        );
      case 1:
        return _BusinessStep(state: state, controller: controller);
      case 2:
        return _OwnerStep(state: state, controller: controller);
      default:
        return _ReviewStep(state: state, catalog: catalog);
    }
  }
}

class _StepHeading extends StatelessWidget {
  const _StepHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontSize: 25,
                letterSpacing: -0.7,
              ),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Text(
            subtitle,
            style: const TextStyle(
              color: AppColors.inkSoft,
              fontSize: 14,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _CategoryStep extends StatelessWidget {
  const _CategoryStep({
    required this.state,
    required this.controller,
    required this.catalog,
  });

  final OnboardingState state;
  final OnboardingController controller;
  final BlueprintCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final error = state.fieldErrors['category'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _StepHeading(
          title: 'What kind of business is this?',
          subtitle:
              'Pick the closest fit. It seeds your vocabulary, fields, order '
              'stages, documents and payment methods — every one of them stays '
              'editable.',
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 880
                ? 4
                : constraints.maxWidth >= 620
                    ? 3
                    : 2;
            return GridView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: catalog.categories.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 134,
              ),
              itemBuilder: (context, index) {
                final category = catalog.categories[index];
                return _CategoryTile(
                  category: category,
                  selected: state.categoryKey == category.key,
                  onTap: () => controller.selectCategory(category.key),
                );
              },
            );
          },
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          _InlineError(message: error),
        ],
        const SizedBox(height: 18),
        const _Note(
          icon: Icons.tune_outlined,
          tone: StatusTone.blue,
          text:
              'Nothing is hardcoded to an industry. This choice is a starting '
              'point, not a cage: rename anything, add fields, or redesign the '
              'flow later in Settings.',
        ),
      ],
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final BlueprintCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = colorFromHex(category.accent);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      decoration: BoxDecoration(
        color: selected ? accent.withAlpha(10) : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? AppColors.ink : AppColors.border,
          width: selected ? 1.8 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconBadge(
                      icon: categoryIcon(category.key),
                      background: accent.withAlpha(28),
                      foreground: accent,
                      size: 42,
                    ),
                    const Spacer(),
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 140),
                      opacity: selected ? 1 : 0,
                      child: const Icon(
                        Icons.check_circle,
                        size: 20,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  category.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BusinessStep extends StatelessWidget {
  const _BusinessStep({required this.state, required this.controller});

  final OnboardingState state;
  final OnboardingController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _StepHeading(
          title: 'Name the business',
          subtitle:
              'This appears on receipts, invoices and reports. Use the name '
              'your customers know.',
        ),
        const SizedBox(height: 20),
        ResponsiveColumns(
          minItemWidth: 280,
          children: [
            _LabeledField(
              label: 'Business name',
              required: true,
              hint: 'e.g. Nakumatt Hardware',
              value: state.businessName,
              error: state.fieldErrors['businessName'],
              textInputAction: TextInputAction.next,
              onChanged: (value) =>
                  controller.update(OnboardingField.businessName, value),
            ),
            _LabeledField(
              label: 'First location',
              required: true,
              hint: 'e.g. Main Branch, Kampala Road',
              value: state.branchName,
              error: state.fieldErrors['branchName'],
              textInputAction: TextInputAction.next,
              onChanged: (value) =>
                  controller.update(OnboardingField.branchName, value),
            ),
            _LabeledField(
              label: 'Phone number',
              hint: '+256 700 000 000',
              value: state.businessPhone,
              error: state.fieldErrors['phone'],
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              onChanged: (value) =>
                  controller.update(OnboardingField.businessPhone, value),
            ),
            _LabeledField(
              label: 'TIN',
              hint: 'URA taxpayer number (optional)',
              value: state.businessTin,
              textInputAction: TextInputAction.next,
              onChanged: (value) =>
                  controller.update(OnboardingField.businessTin, value),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _LabeledField(
          label: 'Address',
          hint: 'Plot, street, area — printed on documents',
          value: state.businessAddress,
          maxLines: 2,
          onChanged: (value) =>
              controller.update(OnboardingField.businessAddress, value),
        ),
        const SizedBox(height: 18),
        const _Note(
          icon: Icons.place_outlined,
          tone: StatusTone.blue,
          text:
              'Multi-branch is part of the core. Add branches later and keep '
              'one stock ledger per location.',
        ),
      ],
    );
  }
}

class _OwnerStep extends StatelessWidget {
  const _OwnerStep({required this.state, required this.controller});

  final OnboardingState state;
  final OnboardingController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _StepHeading(
          title: 'Create the owner account',
          subtitle:
              'The owner holds full control. The password signs in on this '
              'device; the quick PIN unlocks a counter quickly.',
        ),
        const SizedBox(height: 20),
        ResponsiveColumns(
          minItemWidth: 280,
          children: [
            _LabeledField(
              label: 'Full name',
              required: true,
              hint: 'e.g. Aisha Nakato',
              value: state.ownerName,
              error: state.fieldErrors['ownerName'],
              textInputAction: TextInputAction.next,
              onChanged: (value) =>
                  controller.update(OnboardingField.ownerName, value),
            ),
            _LabeledField(
              label: 'Email address',
              required: true,
              hint: 'owner@business.co.ug',
              value: state.ownerEmail,
              error: state.fieldErrors['ownerEmail'],
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              onChanged: (value) =>
                  controller.update(OnboardingField.ownerEmail, value),
            ),
            _SecretField(
              label: 'Password',
              required: true,
              hint: 'At least 8 characters',
              value: state.ownerPassword,
              error: state.fieldErrors['ownerPassword'],
              onChanged: (value) =>
                  controller.update(OnboardingField.ownerPassword, value),
            ),
            _SecretField(
              label: 'Quick PIN',
              required: true,
              hint: '4 to 6 digits',
              value: state.ownerPin,
              error: state.fieldErrors['ownerPin'],
              numeric: true,
              maxLength: 6,
              onChanged: (value) =>
                  controller.update(OnboardingField.ownerPin, value),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const _Note(
          icon: Icons.lock_outline,
          tone: StatusTone.amber,
          text:
              'Both secrets are hashed with PBKDF2 before they touch the device '
              'database. Keep the PIN private — it can authorise discounts and '
              'voids at the counter.',
        ),
      ],
    );
  }
}

class _ReviewStep extends StatelessWidget {
  const _ReviewStep({required this.state, required this.catalog});

  final OnboardingState state;
  final BlueprintCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final categoryKey = state.categoryKey;
    BlueprintCategory? category;
    ResolvedBlueprint? definition;
    if (categoryKey != null) {
      category = catalog.categoryByKey(categoryKey);
      definition = catalog.resolve(categoryKey);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StepHeading(
          title: state.businessName.trim().isEmpty
              ? 'Ready to open'
              : 'Ready to open ${state.businessName.trim()}',
          subtitle:
              'One last look. Creating the business writes everything below to '
              'this device in a single transaction.',
        ),
        const SizedBox(height: 20),
        ResponsiveColumns(
          minItemWidth: 300,
          children: [
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (category != null)
                        IconBadge(
                          icon: categoryIcon(category.key),
                          background: colorFromHex(category.accent)
                              .withAlpha(28),
                          foreground: colorFromHex(category.accent),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              state.businessName.trim().isEmpty
                                  ? 'Business'
                                  : state.businessName.trim(),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontSize: 16),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              category?.name ?? 'Not selected',
                              style: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _ReviewRow(label: 'First location', value: state.branchName),
                  _ReviewRow(
                    label: 'Phone',
                    value: state.businessPhone.trim().isEmpty
                        ? 'Not provided'
                        : state.businessPhone.trim(),
                  ),
                  _ReviewRow(
                    label: 'TIN',
                    value: state.businessTin.trim().isEmpty
                        ? 'Not provided'
                        : state.businessTin.trim(),
                  ),
                  _ReviewRow(
                    label: 'Address',
                    value: state.businessAddress.trim().isEmpty
                        ? 'Not provided'
                        : state.businessAddress.trim(),
                  ),
                ],
              ),
            ),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      IconBadge(
                        icon: Icons.person_outline,
                        size: 42,
                      ),
                      SizedBox(width: 12),
                      Text(
                        'Owner',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _ReviewRow(
                    label: 'Name',
                    value: state.ownerName.trim().isEmpty
                        ? 'Not provided'
                        : state.ownerName.trim(),
                  ),
                  _ReviewRow(
                    label: 'Email',
                    value: state.ownerEmail.trim().isEmpty
                        ? 'Not provided'
                        : state.ownerEmail.trim(),
                  ),
                  const SizedBox(height: 10),
                  const Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      StatusPill(
                        label: 'Password set',
                        tone: StatusTone.green,
                        icon: Icons.check,
                      ),
                      StatusPill(
                        label: 'Quick PIN set',
                        tone: StatusTone.green,
                        icon: Icons.check,
                      ),
                      StatusPill(
                        label: 'Owner role',
                        tone: StatusTone.neutral,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (definition != null) ...[
          const SizedBox(height: 14),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    IconBadge(icon: Icons.translate_outlined, size: 42),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Your starting vocabulary',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final key in const [
                      'product',
                      'category',
                      'customer',
                      'order',
                      'unit_space',
                      'staff',
                    ])
                      StatusPill(label: definition.term(key).plural),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Rename any term later. Every screen follows the change '
                  'immediately.',
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        const _Note(
          icon: Icons.offline_bolt_outlined,
          tone: StatusTone.green,
          text:
              'Offline-first: your business, settings and chart of accounts are '
              'written locally now. Cloud sync arrives in Phase 2.',
        ),
      ],
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 12.5,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.error,
    this.required = false,
    this.keyboardType,
    this.textInputAction,
    this.maxLines = 1,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final String? error;
  final bool required;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FormFieldLabel(label, required: required),
        TextFormField(
          initialValue: value,
          onChanged: onChanged,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          maxLines: maxLines,
          autocorrect: false,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            errorText: error,
            errorMaxLines: 2,
          ),
        ),
      ],
    );
  }
}

class _SecretField extends StatefulWidget {
  const _SecretField({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.error,
    required this.hint,
    required this.required,
    this.numeric = false,
    this.maxLength,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? error;
  final String hint;
  final bool required;
  final bool numeric;
  final int? maxLength;

  @override
  State<_SecretField> createState() => _SecretFieldState();
}

class _SecretFieldState extends State<_SecretField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FormFieldLabel(widget.label, required: widget.required),
        TextFormField(
          initialValue: widget.value,
          onChanged: widget.onChanged,
          obscureText: _hidden,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType:
              widget.numeric ? TextInputType.number : TextInputType.text,
          textInputAction:
              widget.numeric ? TextInputAction.done : TextInputAction.next,
          maxLength: widget.maxLength,
          inputFormatters: widget.numeric
              ? [FilteringTextInputFormatter.digitsOnly]
              : null,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            hintText: widget.hint,
            errorText: widget.error,
            counterText: '',
            suffixIcon: IconButton(
              onPressed: () => setState(() => _hidden = !_hidden),
              icon: Icon(
                _hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
              ),
              tooltip: _hidden ? 'Show' : 'Hide',
            ),
          ),
        ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.icon,
    required this.text,
    required this.tone,
  });

  final IconData icon;
  final String text;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = ToneColors.of(tone);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: colors.foreground,
                fontSize: 12.5,
                height: 1.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Icons.error_outline, size: 16, color: AppColors.redInk),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(
              color: AppColors.redInk,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.redTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.red.withAlpha(64)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, size: 18, color: AppColors.redInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.redInk,
                fontSize: 12.5,
                height: 1.45,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WizardFooter extends StatelessWidget {
  const _WizardFooter({required this.state, required this.controller});

  final OnboardingState state;
  final OnboardingController controller;

  @override
  Widget build(BuildContext context) {
    final isLast = state.step == OnboardingState.stepCount - 1;
    return Row(
      children: [
        if (state.step > 0)
          OutlinedButton(
            onPressed: state.submitting ? null : controller.back,
            child: const Text('Back'),
          ),
        const Spacer(),
        SizedBox(
          width: 190,
          child: FilledButton(
            onPressed: state.submitting
                ? null
                : () {
                    if (isLast) {
                      controller.submit();
                    } else {
                      controller.next();
                    }
                  },
            child: state.submitting
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(width: 9),
                      Text('Creating…'),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(isLast ? 'Create business' : 'Continue'),
                      const SizedBox(width: 6),
                      Icon(
                        isLast
                            ? Icons.check_circle_outline
                            : Icons.arrow_forward,
                        size: 18,
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
