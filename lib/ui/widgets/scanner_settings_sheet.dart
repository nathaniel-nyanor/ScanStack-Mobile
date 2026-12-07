import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../../state/workspace_controller.dart';

class ScannerSettingsSheet extends StatelessWidget {
  const ScannerSettingsSheet({
    super.key,
    required this.controller,
  });

  final WorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final caps = controller.capabilities ?? const DeviceCapabilities.empty();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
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
                Text(
                  controller.selectedDevice?.name ?? 'Scanner Settings',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: ScanStackColors.ink,
                  ),
                ),
                const SizedBox(height: 14),
                if (caps.inputSources.length > 1) ...[
                  const _SectionLabel('Input source'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final src in caps.inputSources)
                        ChoiceChip(
                          label: Text(src.label),
                          selected: controller.inputSource == src,
                          onSelected: (_) =>
                              controller.updateScanSettings(inputSource: src),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                if (caps.colorModes.isNotEmpty) ...[
                  const _SectionLabel('Colour mode'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mode in caps.colorModes)
                        ChoiceChip(
                          label: Text(mode.label),
                          selected: controller.colorMode == mode,
                          onSelected: (_) =>
                              controller.updateScanSettings(colorMode: mode),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                if (caps.resolutions.isNotEmpty) ...[
                  const _SectionLabel('Resolution (DPI)'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final dpi in caps.resolutions)
                        ChoiceChip(
                          label: Text('$dpi DPI'),
                          selected: controller.resolution == dpi,
                          onSelected: (_) =>
                              controller.updateScanSettings(resolution: dpi),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                if (caps.paperSizes.isNotEmpty) ...[
                  const _SectionLabel('Paper size'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final size in caps.paperSizes)
                        ChoiceChip(
                          label: Text(size.name),
                          selected: controller.paperSizeId == size.id,
                          onSelected: (_) =>
                              controller.updateScanSettings(paperSizeId: size.id),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: ScanStackColors.muted,
        ),
      ),
    );
  }
}
