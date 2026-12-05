import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/sync/sync_controller.dart';
import '../../../../core/sync/sync_models.dart';
import '../../../../shared/ui/widgets.dart';

/// Connection and health for the offline-first sync engine.
class CloudSyncScreen extends ConsumerStatefulWidget {
  const CloudSyncScreen({super.key});

  @override
  ConsumerState<CloudSyncScreen> createState() => _CloudSyncScreenState();
}

class _CloudSyncScreenState extends ConsumerState<CloudSyncScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _deviceName = TextEditingController(text: 'POS terminal');

  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const <String, String>{};

  @override
  void initState() {
    super.initState();
    _prefillEmail();
  }

  Future<void> _prefillEmail() async {
    try {
      final owner = await ref.read(databaseProvider).tenancyDao.getOwner();
      final email = owner?.email;
      if (!mounted || email == null || email.isEmpty || _email.text.isNotEmpty) {
        return;
      }
      setState(() => _email.text = email);
    } catch (_) {
      // The field stays empty and the owner can type the address.
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _deviceName.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(syncControllerProvider);
    final controller = ref.read(syncControllerProvider.notifier);

    return SettingsScaffold(
      title: 'Cloud sync',
      subtitle:
          'Every sale is written here first. The cloud is a second copy, not '
          'a dependency.',
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: IconButton(
            tooltip: 'Check now',
            onPressed: status.isSyncing ? null : controller.syncNow,
            icon: const Icon(Icons.refresh),
          ),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        children: [
          _StatusCard(status: status),
          const SizedBox(height: 18),
          if (status.enrolled)
            _ConnectedPanel(status: status)
          else
            _EnrollmentForm(
              formKey: _formKey,
              email: _email,
              password: _password,
              deviceName: _deviceName,
              busy: _busy,
              error: _error,
              fieldErrors: _fieldErrors,
              baseUrl: controller.apiBaseUrl,
              onConnect: _connect,
            ),
        ],
      ),
    );
  }

  Future<void> _connect() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
      _fieldErrors = const <String, String>{};
    });
    try {
      await ref.read(syncControllerProvider.notifier).enroll(
            email: _email.text,
            password: _password.text,
            deviceName: _deviceName.text,
            platform: currentPlatform(),
          );
      if (!mounted) return;
      showToast(
        context,
        'Cloud sync connected. This device is now syncing.',
        tone: StatusTone.green,
      );
    } on SyncApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = error.fields;
        _error = error.fields.isEmpty
            ? error.message
            : 'Check the highlighted fields and try again.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Android, iOS, Windows, macOS, Linux or web — the values the server accepts.
String currentPlatform() {
  if (kIsWeb) return 'web';
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
      return 'android';
    case TargetPlatform.iOS:
      return 'ios';
    case TargetPlatform.windows:
      return 'windows';
    case TargetPlatform.macOS:
      return 'macos';
    case TargetPlatform.linux:
    case TargetPlatform.fuchsia:
      return 'linux';
  }
}

class _StatusCard extends ConsumerWidget {
  const _StatusCard({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = syncTone(status);
    final colors = ToneColors.of(tone);
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(
                icon: syncIcon(status),
                background: colors.background,
                foreground: colors.foreground,
                size: 52,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      syncLabel(status),
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontSize: 20),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _detail(status),
                      style: const TextStyle(
                        color: AppColors.inkSoft,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatusPill(
                label: status.enrolled ? 'Device linked' : 'No device token',
                tone: status.enrolled ? StatusTone.green : StatusTone.neutral,
                icon: status.enrolled
                    ? Icons.verified_user_outlined
                    : Icons.link_off,
              ),
              StatusPill(
                label: '${status.pending} waiting',
                tone: status.pending > 0 ? StatusTone.amber : StatusTone.neutral,
                icon: Icons.outbox_outlined,
              ),
              StatusPill(
                label: '${status.conflicts} conflict'
                    '${status.conflicts == 1 ? '' : 's'}',
                tone: status.conflicts > 0 ? StatusTone.red : StatusTone.neutral,
                icon: Icons.rule,
              ),
              if (status.lastSyncedAt != null)
                StatusPill(
                  label: _lastSynced(status.lastSyncedAt!),
                  tone: StatusTone.blue,
                  icon: Icons.schedule_outlined,
                ),
            ],
          ),
          if (status.message != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                status.message!,
                style: TextStyle(
                  color: colors.foreground,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
            ),
          ],
          if (status.failures > 1) ...[
            const SizedBox(height: 8),
            Text(
              '${status.failures} consecutive attempts have failed. The app is '
              'waiting longer between retries.',
              style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }

  static String _detail(SyncStatus status) {
    switch (status.phase) {
      case SyncPhase.disabled:
        return 'Local only. Sales, stock and configuration stay on this '
            'device until you connect a cloud account.';
      case SyncPhase.syncing:
        return 'Sending local changes and pulling updates from the cloud.';
      case SyncPhase.offline:
        return 'The device cannot reach the cloud. Everything keeps working '
            'offline and will sync when the connection returns.';
      case SyncPhase.error:
        return 'Cloud sync paused. Your local data is untouched.';
      case SyncPhase.idle:
        return status.hasWork
            ? 'Changes are queued and will sync automatically.'
            : 'Everything on this device matches the cloud.';
    }
  }

  static String _lastSynced(DateTime value) {
    final delta = DateTime.now().toUtc().difference(value.toUtc());
    if (delta.inSeconds < 60) return 'Synced just now';
    if (delta.inMinutes < 60) return 'Synced ${delta.inMinutes}m ago';
    if (delta.inHours < 24) return 'Synced ${delta.inHours}h ago';
    return 'Synced ${delta.inDays}d ago';
  }
}

class _ConnectedPanel extends ConsumerWidget {
  const _ConnectedPanel({required this.status});

  final SyncStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(syncControllerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This device',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 5),
              const Text(
                'One token per device. Revoking it here stops sync without '
                'deleting a single local record.',
                style: TextStyle(
                  color: AppColors.inkSoft,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: status.canSync ? controller.syncNow : null,
                      icon: status.isSyncing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.sync, size: 18),
                      label: Text(status.isSyncing ? 'Syncing…' : 'Sync now'),
                    ),
                  ),
                ],
              ),
              if (status.conflicts > 0) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: controller.retryConflicts,
                  icon: const Icon(Icons.replay, size: 18),
                  label: Text(
                    'Retry ${status.conflicts} conflict'
                    '${status.conflicts == 1 ? '' : 's'}',
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _EndpointCard(baseUrl: controller.apiBaseUrl),
        const SizedBox(height: 14),
        TextButton.icon(
          onPressed: () => _disconnect(context, ref),
          icon: const Icon(Icons.link_off, size: 18),
          label: const Text('Disconnect this device'),
        ),
      ],
    );
  }

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final confirmed = await confirmAction(
      context,
      title: 'Disconnect cloud sync?',
      message:
          'This device keeps every sale and every setting. Only the link to '
          'the cloud is removed; reconnect later with the owner password.',
      confirmLabel: 'Disconnect',
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(syncControllerProvider.notifier).disconnect();
    if (!context.mounted) return;
    showToast(context, 'Cloud sync disconnected.');
  }
}

class _EnrollmentForm extends StatelessWidget {
  const _EnrollmentForm({
    required this.formKey,
    required this.email,
    required this.password,
    required this.deviceName,
    required this.busy,
    required this.error,
    required this.fieldErrors,
    required this.baseUrl,
    required this.onConnect,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController email;
  final TextEditingController password;
  final TextEditingController deviceName;
  final bool busy;
  final String? error;
  final Map<String, String> fieldErrors;
  final String baseUrl;
  final Future<void> Function() onConnect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SurfaceCard(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Connect a cloud account',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Use the owner email and password. The password is used once '
                  'to authorise this device and is never stored.',
                  style: TextStyle(
                    color: AppColors.inkSoft,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.redTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      error!,
                      style: const TextStyle(
                        color: AppColors.redInk,
                        fontSize: 12.5,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                const FormFieldLabel('Owner email', required: true),
                TextFormField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    hintText: 'owner@business.ug',
                    errorText: fieldErrors['owner_email'],
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty || !text.contains('@')) {
                      return 'Enter the owner email address.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                const FormFieldLabel('Owner password', required: true),
                TextFormField(
                  controller: password,
                  obscureText: true,
                  autofillHints: const [AutofillHints.password],
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    hintText: 'Account password',
                    errorText: fieldErrors['owner_password'],
                  ),
                  validator: (value) => (value == null || value.isEmpty)
                      ? 'Enter the account password.'
                      : null,
                ),
                const SizedBox(height: 14),
                const FormFieldLabel('Device name', required: true),
                TextFormField(
                  controller: deviceName,
                  textInputAction: TextInputAction.done,
                  maxLength: 80,
                  decoration: InputDecoration(
                    hintText: 'Counter 2 · Kampala',
                    errorText: fieldErrors['device_name'],
                    counterText: '',
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty || text.length > 80) {
                      return 'Give this device a name of 80 characters or less.';
                    }
                    return null;
                  },
                  onFieldSubmitted: (_) => onConnect(),
                ),
                const SizedBox(height: 6),
                Text(
                  'Platform detected: ${currentPlatform()} · $baseUrl',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: busy ? null : onConnect,
                    icon: busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text(busy ? 'Connecting…' : 'Connect cloud sync'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const _EndpointCard(baseUrl: ''),
      ],
    );
  }
}

class _EndpointCard extends StatelessWidget {
  const _EndpointCard({required this.baseUrl});

  final String baseUrl;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'How it stays safe',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          const Text(
            'Every business change commits to SQLite first. The sync worker '
            'then replays it to the cloud in the background. If the network '
            'drops mid-way, nothing is lost and nothing is duplicated.',
            style: TextStyle(
              color: AppColors.inkSoft,
              fontSize: 12.5,
              height: 1.55,
            ),
          ),
          if (baseUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              baseUrl,
              style: const TextStyle(
                color: AppColors.muted,
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact live indicator for the settings app bar.
class SyncBadge extends ConsumerWidget {
  const SyncBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncControllerProvider);
    final tone = syncTone(status);
    final label = status.conflicts > 0
        ? '${status.conflicts} conflict${status.conflicts == 1 ? '' : 's'}'
        : status.isSyncing
            ? 'Syncing'
            : status.phase == SyncPhase.offline
                ? 'Offline'
                : status.pending > 0
                    ? '${status.pending} pending'
                    : status.enrolled
                        ? 'Synced'
                        : 'Cloud off';

    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const CloudSyncScreen()),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: StatusPill(label: label, tone: tone, icon: syncIcon(status)),
      ),
    );
  }
}

StatusTone syncTone(SyncStatus status) {
  if (status.conflicts > 0 || status.phase == SyncPhase.error) {
    return StatusTone.red;
  }
  switch (status.phase) {
    case SyncPhase.syncing:
      return StatusTone.blue;
    case SyncPhase.offline:
      return StatusTone.amber;
    case SyncPhase.idle:
      return status.pending > 0 ? StatusTone.amber : StatusTone.green;
    case SyncPhase.disabled:
      return StatusTone.neutral;
  }
}

IconData syncIcon(SyncStatus status) {
  if (status.phase == SyncPhase.syncing) return Icons.sync;
  if (status.conflicts > 0) return Icons.rule;
  switch (status.phase) {
    case SyncPhase.disabled:
      return Icons.cloud_off_outlined;
    case SyncPhase.offline:
      return Icons.cloud_off;
    case SyncPhase.error:
      return Icons.error_outline;
    case SyncPhase.idle:
      return status.pending > 0
          ? Icons.cloud_upload_outlined
          : Icons.cloud_done_outlined;
    case SyncPhase.syncing:
      return Icons.sync;
  }
}

String syncLabel(SyncStatus status) {
  if (status.conflicts > 0) return 'Some changes need attention';
  switch (status.phase) {
    case SyncPhase.disabled:
      return 'Cloud sync is off';
    case SyncPhase.syncing:
      return 'Syncing with the cloud';
    case SyncPhase.offline:
      return 'Working offline';
    case SyncPhase.error:
      return 'Sync needs attention';
    case SyncPhase.idle:
      return status.pending > 0 ? 'Changes waiting to sync' : 'Everything is synced';
  }
}
