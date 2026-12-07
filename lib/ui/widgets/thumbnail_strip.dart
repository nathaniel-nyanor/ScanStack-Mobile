import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/theme.dart';

class ThumbnailStrip extends StatelessWidget {
  const ThumbnailStrip({
    super.key,
    required this.pages,
    required this.selectedPageId,
    required this.busy,
    required this.onSelect,
    required this.onReorder,
    required this.onAddPage,
  });

  final List<PageRecord> pages;
  final String? selectedPageId;
  final bool busy;
  final ValueChanged<String> onSelect;
  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onAddPage;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 110,
      decoration: const BoxDecoration(
        color: ScanStackColors.surface,
        border: Border(
          top: BorderSide(color: ScanStackColors.line),
        ),
      ),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 10, right: 6),
            child: InkWell(
              onTap: busy ? null : onAddPage,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 62,
                height: 86,
                decoration: BoxDecoration(
                  color: ScanStackColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: ScanStackColors.line),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.add_rounded,
                      color: busy
                          ? ScanStackColors.muted
                          : ScanStackColors.accent,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Add',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: busy
                            ? ScanStackColors.muted
                            : ScanStackColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              itemCount: pages.length,
              onReorderItem: busy ? (_, _) {} : onReorder,
              proxyDecorator: (child, index, animation) => Material(
                color: Colors.transparent,
                elevation: 4,
                borderRadius: BorderRadius.circular(8),
                child: child,
              ),
              itemBuilder: (context, index) {
                final page = pages[index];
                final active = page.id == selectedPageId;
                return Padding(
                  key: ValueKey(page.id),
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => onSelect(page.id),
                    child: Container(
                      width: 68,
                      height: 88,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: ScanStackColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: active
                              ? ScanStackColors.accent
                              : ScanStackColors.line,
                          width: active ? 2 : 1,
                        ),
                      ),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                color: ScanStackColors.thumbPlaceholder,
                                child: RotatedBox(
                                  quarterTurns: page.rotation ~/ 90,
                                  child: Image.file(
                                    File(page.path),
                                    cacheWidth: 240,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Center(
                                      child: Text(
                                        '${index + 1}',
                                        style: const TextStyle(
                                          color: ScanStackColors.muted,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            right: 2,
                            bottom: 2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: active
                                    ? ScanStackColors.accent
                                    : ScanStackColors.ink.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${index + 1}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
