import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/theme.dart';
import '../state/workspace_controller.dart';
import 'widgets/export_sheet.dart';
import 'widgets/resume_session_dialog.dart';
import 'widgets/scanner_picker_sheet.dart';
import 'widgets/scanner_settings_sheet.dart';
import 'widgets/thumbnail_strip.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    super.key,
    required this.controller,
    this.shareFiles,
  });

  final WorkspaceController controller;
  final ShareFilesCallback? shareFiles;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  String? _promptedUnfinishedId;
  String? _lastShownError;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_handleControllerChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleControllerChange());
  }

  @override
  void didUpdateWidget(covariant WorkspaceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChange);
      widget.controller.addListener(_handleControllerChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChange);
    super.dispose();
  }

  void _handleControllerChange() {
    if (!mounted) return;

    final unfinished = widget.controller.unfinishedSession;
    if (unfinished != null &&
        unfinished.manifest.id != _promptedUnfinishedId) {
      _promptedUnfinishedId = unfinished.manifest.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final currentUnfinished = widget.controller.unfinishedSession;
        if (currentUnfinished == null) return;
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => ResumeSessionDialog(
            unfinished: currentUnfinished,
            onDiscard: () {
              Navigator.of(dialogContext).pop();
              widget.controller.discardUnfinished();
            },
            onResume: () {
              Navigator.of(dialogContext).pop();
              widget.controller.resumeUnfinished();
            },
          ),
        );
      });
    }

    final error = widget.controller.errorMessage;
    if (error != null && error != _lastShownError) {
      _lastShownError = error;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(error)));
        widget.controller.clearError();
      });
    } else if (error == null) {
      _lastShownError = null;
    }
  }

  void _openScannerPicker() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScannerPickerSheet(controller: widget.controller),
    );
  }

  void _openScannerSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScannerSettingsSheet(controller: widget.controller),
    );
  }

  void _openExportSheet() {
    if (widget.controller.pages.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Scan at least one page before saving a PDF.'),
          ),
        );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExportSheet(
        controller: widget.controller,
        shareFiles: widget.shareFiles,
      ),
    );
  }

  Future<void> _confirmNewDocument() async {
    if (widget.controller.pages.isEmpty) {
      await widget.controller.newDocument();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Start a new document?'),
        content: const Text(
          'This discards the current unsaved pages in this session.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ScanStackColors.danger,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard & New'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.newDocument();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final pages = ctrl.pages;
        final selected = ctrl.selectedPage;
        final selectedIdx = ctrl.selectedPageIndex;
        final device = ctrl.selectedDevice;
        final showSettings = device?.sourceType == ScannerSourceType.escl &&
            (ctrl.capabilities?.hasConfigurableSettings ?? false);

        return Scaffold(
          appBar: AppBar(
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1),
            ),
            titleSpacing: 12,
            title: Row(
              children: [
                const Text('ScanStack'),
                if (pages.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: ScanStackColors.bg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ScanStackColors.line),
                    ),
                    child: Text(
                      '${pages.length}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: ScanStackColors.muted,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 10),
                Flexible(
                  child: _SourcePill(
                    device: device,
                    onTap: ctrl.busy ? null : _openScannerPicker,
                  ),
                ),
              ],
            ),
            actions: [
              if (showSettings)
                IconButton(
                  tooltip: 'Scanner settings',
                  icon: const Icon(Icons.tune_rounded),
                  onPressed: ctrl.busy ? null : _openScannerSettings,
                ),
              IconButton(
                tooltip: 'New Document',
                icon: const Icon(Icons.note_add_outlined),
                onPressed: ctrl.busy ? null : _confirmNewDocument,
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: OutlinedButton(
                  onPressed: ctrl.busy ? null : _openExportSheet,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  child: const Text('Save PDF'),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    if (selected == null)
                      _EmptyStage(
                        busy: ctrl.busy,
                        selectedDevice: device,
                        onScan: ctrl.scanNext,
                        onChooseSource: _openScannerPicker,
                      )
                    else
                      _PreviewStage(
                        page: selected,
                        pageNumber: selectedIdx + 1,
                        totalPages: pages.length,
                      ),
                    if (ctrl.busy)
                      Container(
                        color: ScanStackColors.ink.withValues(alpha: 0.25),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 16,
                            ),
                            decoration: BoxDecoration(
                              color: ScanStackColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: ScanStackColors.line),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  ctrl.statusMessage ?? 'Working...',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w500,
                                    color: ScanStackColors.ink,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (pages.isNotEmpty)
                ThumbnailStrip(
                  pages: pages,
                  selectedPageId: selected?.id,
                  busy: ctrl.busy,
                  onSelect: ctrl.selectPage,
                  onReorder: ctrl.reorderPages,
                  onAddPage: ctrl.scanNext,
                ),
            ],
          ),
          bottomNavigationBar: _BottomActionBar(
            busy: ctrl.busy,
            hasSelection: selected != null,
            hasPages: pages.isNotEmpty,
            onScan: ctrl.scanNext,
            onRotateLeft: () => ctrl.rotateSelected(-90),
            onRotateRight: () => ctrl.rotateSelected(90),
            onRescan: ctrl.rescanSelected,
            onDelete: ctrl.deleteSelected,
          ),
        );
      },
    );
  }
}

class _SourcePill extends StatelessWidget {
  const _SourcePill({
    required this.device,
    required this.onTap,
  });

  final ScannerDevice? device;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final icon = switch (device?.sourceType) {
      ScannerSourceType.gallery => Icons.photo_library_outlined,
      ScannerSourceType.escl => Icons.wifi_tethering_rounded,
      ScannerSourceType.camera || null => Icons.document_scanner_outlined,
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: ScanStackColors.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: ScanStackColors.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: ScanStackColors.accent),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                device?.name ?? 'Camera',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: ScanStackColors.ink,
                ),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: ScanStackColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyStage extends StatelessWidget {
  const _EmptyStage({
    required this.busy,
    required this.selectedDevice,
    required this.onScan,
    required this.onChooseSource,
  });

  final bool busy;
  final ScannerDevice? selectedDevice;
  final VoidCallback onScan;
  final VoidCallback onChooseSource;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: ScanStackColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ScanStackColors.line),
              ),
              child: const Icon(
                Icons.document_scanner_outlined,
                size: 30,
                color: ScanStackColors.muted,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Scan a page to start a document.\nPages stay in this session until you save a PDF.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ScanStackColors.muted,
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: busy ? null : onScan,
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: Text(
                    selectedDevice?.sourceType == ScannerSourceType.escl
                        ? 'Scan from Scanner'
                        : 'Scan with Camera',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: busy ? null : onChooseSource,
                  icon: const Icon(Icons.wifi_tethering_rounded, size: 18),
                  label: const Text('Wi-Fi Scanner / Sources'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewStage extends StatelessWidget {
  const _PreviewStage({
    required this.page,
    required this.pageNumber,
    required this.totalPages,
  });

  final PageRecord page;
  final int pageNumber;
  final int totalPages;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: Container(
              decoration: BoxDecoration(
                color: ScanStackColors.surfaceElevated,
                border: Border.all(color: ScanStackColors.line),
                boxShadow: [
                  BoxShadow(
                    color: ScanStackColors.ink.withValues(alpha: 0.05),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: RotatedBox(
                    quarterTurns: page.rotation ~/ 90,
                    child: Image.file(
                      File(page.path),
                      key: ValueKey(page.id),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'Unable to preview page image.',
                          style: TextStyle(color: ScanStackColors.muted),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 24,
          right: 24,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: ScanStackColors.ink.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Page $pageNumber of $totalPages',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.busy,
    required this.hasSelection,
    required this.hasPages,
    required this.onScan,
    required this.onRotateLeft,
    required this.onRotateRight,
    required this.onRescan,
    required this.onDelete,
  });

  final bool busy;
  final bool hasSelection;
  final bool hasPages;
  final VoidCallback onScan;
  final VoidCallback onRotateLeft;
  final VoidCallback onRotateRight;
  final VoidCallback onRescan;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final canEdit = !busy && hasSelection;

    return Container(
      decoration: const BoxDecoration(
        color: ScanStackColors.surface,
        border: Border(
          top: BorderSide(color: ScanStackColors.line),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              FilledButton.icon(
                onPressed: busy ? null : onScan,
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: Text(hasPages ? 'Scan Next' : 'Scan'),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Rotate left',
                onPressed: canEdit ? onRotateLeft : null,
                icon: const Icon(Icons.rotate_left_rounded),
              ),
              IconButton(
                tooltip: 'Rotate right',
                onPressed: canEdit ? onRotateRight : null,
                icon: const Icon(Icons.rotate_right_rounded),
              ),
              IconButton(
                tooltip: 'Rescan page',
                onPressed: canEdit ? onRescan : null,
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: 'Delete page',
                onPressed: canEdit ? onDelete : null,
                color: ScanStackColors.danger,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
