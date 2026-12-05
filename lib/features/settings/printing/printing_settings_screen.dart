import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/domain/tenant_settings.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/providers/pos_providers.dart';
import '../../../shared/format/money.dart';
import '../../../shared/ui/widgets.dart';

class PrintingSettingsScreen extends ConsumerStatefulWidget {
  const PrintingSettingsScreen({super.key});

  @override
  ConsumerState<PrintingSettingsScreen> createState() =>
      _PrintingSettingsScreenState();
}

class _PrintingSettingsScreenState
    extends ConsumerState<PrintingSettingsScreen> {
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _pointValue = TextEditingController();
  final _labelWidth = TextEditingController();
  final _labelHeight = TextEditingController();
  String _mode = 'system';
  String _paper = '80mm';
  bool _autoPrint = true;
  bool _negativeStock = false;
  bool _ready = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(tenantSettingsProvider);
    _apply(settings);
    _ready = true;
  }

  void _apply(TenantSettings settings) {
    _mode = settings.printerMode;
    _paper = settings.printerPaper;
    _autoPrint = settings.autoPrintReceipt;
    _negativeStock = settings.allowNegativeStock;
    _host.text = settings.printerHost;
    _port.text = '${settings.printerPort}';
    _pointValue.text = settings.loyaltyPointValue == 0
        ? ''
        : formatQuantity(settings.loyaltyPointValue);
    _labelWidth.text = formatQuantity(settings.labelWidthMm);
    _labelHeight.text = formatQuantity(settings.labelHeightMm);
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _pointValue.dispose();
    _labelWidth.dispose();
    _labelHeight.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final tenant = ref.read(currentTenantProvider).valueOrNull;
    if (tenant == null || _busy) return;
    setState(() => _busy = true);
    try {
      final dao = ref.read(databaseProvider).tenancyDao;
      await dao.mergeSettings(tenant.id, {
        'printer_mode': _mode,
        'printer_host': _host.text.trim(),
        'printer_port': int.tryParse(_port.text.trim()) ?? 9100,
        'printer_paper': _paper,
        'auto_print_receipt': _autoPrint,
        'label_width_mm': parseQuantity(_labelWidth.text) ?? 50,
        'label_height_mm': parseQuantity(_labelHeight.text) ?? 30,
        'loyalty_point_value': parseQuantity(_pointValue.text) ?? 0,
        'allow_negative_stock': _negativeStock,
      });
      if (!mounted) return;
      showToast(context, 'Printing and till settings saved.',
          tone: StatusTone.green);
    } catch (error) {
      if (mounted) showToast(context, '$error', tone: StatusTone.red);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    final tenant = ref.watch(currentTenantProvider).valueOrNull;
    final labelTemplate = ref
        .watch(documentTemplatesForKindProvider('barcode_label'))
        .firstOrNull;

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Printing & till'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Save'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  title: 'Printer path',
                  subtitle:
                      'A system print dialog works with any operating-system '
                      'printer. Network streams raw ESC/POS to a thermal printer.',
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'system',
                      label: Text('System dialog'),
                      icon: Icon(Icons.print_outlined, size: 17),
                    ),
                    ButtonSegment(
                      value: 'network',
                      label: Text('Network ESC/POS'),
                      icon: Icon(Icons.router_outlined, size: 17),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (value) =>
                      setState(() => _mode = value.first),
                ),
                if (_mode == 'network') ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const FormFieldLabel('Printer host'),
                            TextField(
                              controller: _host,
                              decoration: const InputDecoration(
                                hintText: '192.168.1.50',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const FormFieldLabel('Port'),
                            TextField(
                              controller: _port,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'The printer must be reachable on this network. Receipts go '
                    'straight to TCP port 9100 when the template fits raw ESC/POS; '
                    'other documents still open the system dialog.',
                    style: TextStyle(
                      color: AppColors.muted,
                      fontSize: 11,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                const FormFieldLabel('Receipt paper'),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: '58mm', label: Text('58 mm')),
                    ButtonSegment(value: '80mm', label: Text('80 mm')),
                  ],
                  selected: {_paper},
                  onSelectionChanged: (value) =>
                      setState(() => _paper = value.first),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  value: _autoPrint,
                  onChanged: (value) => setState(() => _autoPrint = value),
                  title: const Text('Print a receipt after every sale'),
                  subtitle: const Text(
                    'The receipt is composed from the default receipt template.',
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  title: 'Barcode labels',
                  subtitle:
                      'Label size used by the barcode_label document template.',
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const FormFieldLabel('Width (mm)'),
                          TextField(
                            controller: _labelWidth,
                            keyboardType: TextInputType.number,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const FormFieldLabel('Height (mm)'),
                          TextField(
                            controller: _labelHeight,
                            keyboardType: TextInputType.number,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.info_outline,
                        size: 15, color: AppColors.muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        labelTemplate == null
                            ? 'No barcode_label template exists. Add one in Documents before printing labels.'
                            : 'Labels use “${labelTemplate.name}”.',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  title: 'Loyalty & stock',
                  subtitle:
                      'The value of one point and whether a sale may go below zero.',
                ),
                const SizedBox(height: 12),
                const FormFieldLabel('Value of 1 point (UGX)'),
                TextField(
                  controller: _pointValue,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  decoration: const InputDecoration(hintText: '0'),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Leave at 0 to switch loyalty redemption off. Points are '
                  'earned only through the configured loyalty rules.',
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  value: _negativeStock,
                  onChanged: (value) =>
                      setState(() => _negativeStock = value),
                  title: const Text('Allow stock to go negative'),
                  subtitle: const Text(
                    'Off is safer: checkout stops when the shelf is empty.',
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionHeader(
                  title: 'Where these values live',
                  subtitle:
                      'They are stored in the tenant settings document, so they '
                      'sync to every device that signs into this business.',
                ),
                const SizedBox(height: 8),
                Text(
                  'Tenant: ${tenant?.name ?? '—'}\n'
                  'Currency: ${tenant?.currency ?? '—'}\n'
                  'Documents: receipt_58 · receipt_80 · invoice_a4 · '
                  'quotation_a4 · barcode_label',
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11.5,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
