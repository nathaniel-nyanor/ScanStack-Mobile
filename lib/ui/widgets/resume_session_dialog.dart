import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/theme.dart';

class ResumeSessionDialog extends StatelessWidget {
  const ResumeSessionDialog({
    super.key,
    required this.unfinished,
    required this.onResume,
    required this.onDiscard,
  });

  final SessionSnapshot unfinished;
  final VoidCallback onResume;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final count = unfinished.pages.length;
    final plural = count == 1 ? '' : 's';

    return AlertDialog(
      title: const Text('Resume unfinished document?'),
      content: Text(
        'ScanStack found $count page$plural from a previous session.',
      ),
      actions: [
        OutlinedButton(
          onPressed: onDiscard,
          child: const Text('Discard'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: ScanStackColors.accent,
          ),
          onPressed: onResume,
          child: const Text('Resume'),
        ),
      ],
    );
  }
}
