import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../../state/workspace_controller.dart';

typedef ShareFilesCallback = Future<ShareResult> Function(ShareParams params);

class ExportSheet extends StatefulWidget {
  const ExportSheet({
    super.key,
    required this.controller,
    this.shareFiles,
  });

  final WorkspaceController controller;
  final ShareFilesCallback? shareFiles;

  @override
  State<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<ExportSheet> {
  late final TextEditingController _filenameController;
  late ExportPageSize _pageSize;
  late double _jpegQuality;
  bool _startNewAfterExport = true;
  bool _exporting = false;
  final GlobalKey _exportButtonKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final dateTag =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    _filenameController = TextEditingController(text: 'ScanStack_$dateTag');
    _pageSize = widget.controller.exportPageSize;
    _jpegQuality = widget.controller.jpegQuality;
  }

  @override
  void dispose() {
    _filenameController.dispose();
    super.dispose();
  }

  Future<void> _exportAndShare() async {
    final pagesCount = widget.controller.pages.length;
    if (pagesCount == 0) return;

    final box =
        _exportButtonKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box != null
        ? (box.localToGlobal(Offset.zero) & box.size)
        : const Rect.fromLTWH(0, 0, 1, 1);

    setState(() => _exporting = true);
    try {
      final file = await widget.controller.exportDocument(
        filename: _filenameController.text,
        pageSize: _pageSize,
        jpegQuality: _jpegQuality,
      );
      if (file == null) return;

      final share = widget.shareFiles ?? SharePlus.instance.share;
      final result = await share(
        ShareParams(
          files: [XFile(file.path)],
          title: _filenameController.text.trim(),
          sharePositionOrigin: origin,
        ),
      );

      if (_startNewAfterExport &&
          result.status != ShareResultStatus.dismissed) {
        await widget.controller.clearSessionAfterExport();
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pageCount = widget.controller.pages.length;
    final plural = pageCount == 1 ? '' : 's';

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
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
                'Save PDF',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: ScanStackColors.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                pageCount > 0
                    ? 'Export $pageCount page$plural in the current order.'
                    : 'Scan at least one page before saving a PDF.',
                style: const TextStyle(
                  fontSize: 13,
                  color: ScanStackColors.muted,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _filenameController,
                enabled: !_exporting,
                decoration: const InputDecoration(
                  labelText: 'File name',
                  suffixText: '.pdf',
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Page size',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: ScanStackColors.muted,
                ),
              ),
              const SizedBox(height: 6),
              SegmentedButton<ExportPageSize>(
                segments: const [
                  ButtonSegment(
                    value: ExportPageSize.fit,
                    label: Text('Fit'),
                  ),
                  ButtonSegment(
                    value: ExportPageSize.a4,
                    label: Text('A4'),
                  ),
                  ButtonSegment(
                    value: ExportPageSize.letter,
                    label: Text('Letter'),
                  ),
                ],
                selected: {_pageSize},
                onSelectionChanged: _exporting
                    ? null
                    : (selection) => setState(() => _pageSize = selection.first),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'JPEG quality',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: ScanStackColors.muted,
                    ),
                  ),
                  Text(
                    '${(_jpegQuality * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ScanStackColors.ink,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _jpegQuality,
                min: 0.5,
                max: 1.0,
                divisions: 10,
                onChanged: _exporting
                    ? null
                    : (value) => setState(() => _jpegQuality = value),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _startNewAfterExport,
                onChanged: _exporting
                    ? null
                    : (checked) => setState(
                          () => _startNewAfterExport = checked ?? true,
                        ),
                title: const Text(
                  'Start new document after sharing',
                  style: TextStyle(fontSize: 14),
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed:
                        _exporting ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    key: _exportButtonKey,
                    onPressed: (_exporting || pageCount == 0)
                        ? null
                        : _exportAndShare,
                    icon: _exporting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.ios_share_rounded, size: 18),
                    label: const Text('Export & Share PDF'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
