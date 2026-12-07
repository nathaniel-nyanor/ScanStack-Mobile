import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../../state/workspace_controller.dart';

class ScannerPickerSheet extends StatelessWidget {
  const ScannerPickerSheet({
    super.key,
    required this.controller,
  });

  final WorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final localDevices = controller.devices
            .where((d) => d.sourceType != ScannerSourceType.escl)
            .toList();
        final esclDevices = controller.devices
            .where((d) => d.sourceType == ScannerSourceType.escl)
            .toList();

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: ScanStackColors.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  'Scanner Source',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: ScanStackColors.ink,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'THIS DEVICE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                    color: ScanStackColors.muted,
                  ),
                ),
                const SizedBox(height: 6),
                for (final device in localDevices)
                  _DeviceTile(
                    device: device,
                    selected: device.id == controller.selectedDeviceId,
                    onTap: () async {
                      await controller.selectDevice(device.id);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'WI-FI SCANNERS (eSCL / AIRSCAN)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                          color: ScanStackColors.muted,
                        ),
                      ),
                    ),
                    if (controller.discoveringScanners)
                      const Padding(
                        padding: EdgeInsets.only(right: 8),
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    TextButton.icon(
                      onPressed: controller.discoveringScanners
                          ? null
                          : () => controller.refreshScanners(),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Refresh'),
                    ),
                  ],
                ),
                if (esclDevices.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: ScanStackColors.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: ScanStackColors.line),
                    ),
                    child: const Text(
                      'No Wi-Fi scanners found automatically yet. Ensure your scanner supports eSCL/AirScan on the same Wi-Fi network, or add one by IP.',
                      style: TextStyle(
                        fontSize: 13,
                        color: ScanStackColors.muted,
                        height: 1.35,
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: esclDevices.length,
                      itemBuilder: (context, index) {
                        final device = esclDevices[index];
                        return _DeviceTile(
                          device: device,
                          selected: device.id == controller.selectedDeviceId,
                          onTap: () async {
                            await controller.selectDevice(device.id);
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          onDelete: device.isManual
                              ? () => controller.removeManualScanner(device.id)
                              : null,
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _openAddManualDialog(context),
                  icon: const Icon(Icons.add_link_rounded, size: 18),
                  label: const Text('Add scanner by IP / URL'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openAddManualDialog(BuildContext context) async {
    final added = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _AddManualScannerDialog(
        onAdd: (url, name) async {
          await controller.addManualScanner(url, customName: name);
        },
      ),
    );
    if (added == true && context.mounted) {
      Navigator.of(context).pop();
    }
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.device,
    required this.selected,
    required this.onTap,
    this.onDelete,
  });

  final ScannerDevice device;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final icon = switch (device.sourceType) {
      ScannerSourceType.camera => Icons.document_scanner_outlined,
      ScannerSourceType.gallery => Icons.photo_library_outlined,
      ScannerSourceType.escl => Icons.wifi_tethering_rounded,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected
            ? ScanStackColors.accent.withValues(alpha: 0.08)
            : ScanStackColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected ? ScanStackColors.accent : ScanStackColors.line,
          ),
        ),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          leading: Icon(
            icon,
            color: selected ? ScanStackColors.accent : ScanStackColors.ink,
          ),
          title: Text(
            device.name,
            style: const TextStyle(
              fontWeight: FontWeight.w500,
              color: ScanStackColors.ink,
            ),
          ),
          subtitle: device.host != null || device.baseUrl != null
              ? Text(
                  device.baseUrl ?? device.host!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: ScanStackColors.muted,
                  ),
                )
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onDelete != null)
                IconButton(
                  tooltip: 'Remove saved scanner',
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: ScanStackColors.danger,
                  ),
                  onPressed: onDelete,
                ),
              if (selected)
                const Icon(
                  Icons.check_circle_rounded,
                  color: ScanStackColors.accent,
                  size: 20,
                ),
            ],
          ),
          onTap: onTap,
        ),
      ),
    );
  }
}

class _AddManualScannerDialog extends StatefulWidget {
  const _AddManualScannerDialog({required this.onAdd});

  final Future<void> Function(String url, String? name) onAdd;

  @override
  State<_AddManualScannerDialog> createState() =>
      _AddManualScannerDialogState();
}

class _AddManualScannerDialogState extends State<_AddManualScannerDialog> {
  final _urlController = TextEditingController();
  final _nameController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onAdd(
        _urlController.text,
        _nameController.text.trim().isEmpty ? null : _nameController.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is ScanStackException
              ? error.message
              : 'Could not connect to scanner.';
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Wi-Fi Scanner'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Enter the scanner IP address or eSCL URL (for example 192.168.1.45 or http://192.168.1.45:8080/eSCL).',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _urlController,
            enabled: !_submitting,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'IP address or URL',
              hintText: '192.168.1.45',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nameController,
            enabled: !_submitting,
            decoration: const InputDecoration(
              labelText: 'Name (optional)',
              hintText: 'Office Brother Scanner',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(
                color: ScanStackColors.danger,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
      actions: [
        OutlinedButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Connect'),
        ),
      ],
    );
  }
}
