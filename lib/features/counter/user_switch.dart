import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/db/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/providers/pos_providers.dart';
import '../../shared/ui/widgets.dart';

/// Switches the till user by PIN. The owner is the default after installation,
/// so a shop can start selling before every cashier has been enrolled.
Future<void> showUserSwitch(BuildContext context, WidgetRef ref) async {
  final controller = TextEditingController();
  final current = ref.read(currentUserProvider);
  final users = ref.read(staffProvider).valueOrNull ?? const <AppUser>[];
  final active = users
      .where((user) => user.isActive && user.deletedAt == null)
      .toList(growable: false);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Switch till user'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              current == null
                  ? 'Enter a PIN to sign in.'
                  : '${current.name} is signed in. Enter another PIN to hand over the till.',
              style: const TextStyle(
                color: AppColors.inkSoft,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${active.where((user) => (user.pinHash ?? '').isNotEmpty).length} '
              'user${active.where((user) => (user.pinHash ?? '').isNotEmpty).length == 1 ? '' : 's'} '
              'have a PIN on this device.',
              style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
            ),
            const SizedBox(height: 16),
            const FormFieldLabel('PIN'),
            TextField(
              controller: controller,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onSubmitted: (_) => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Switch'),
        ),
      ],
    ),
  );
  if (confirmed != true) {
    controller.dispose();
    return;
  }
  final ok = await ref.read(sessionProvider.notifier).switchWithPin(controller.text);
  controller.dispose();
  if (!context.mounted) return;
  if (!ok) {
    showToast(context, 'That PIN did not match an active user.', tone: StatusTone.red);
  }
}
