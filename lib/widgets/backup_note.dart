import 'package:material_ui/material_ui.dart';

import '../services/auto_backup.dart';
import '../theme.dart';

// Shown in the library once backups have been failing for a while
class BackupNote extends StatelessWidget {
  final AutoBackup backup;
  final VoidCallback? onOpenAccount;

  const BackupNote(this.backup, {super.key, this.onOpenAccount});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: backup,
    builder: (context, _) => !backup.showNote
        ? const SizedBox.shrink()
        : Container(
            margin: const EdgeInsets.only(top: 20),
            padding: const EdgeInsets.fromLTRB(20, 10, 10, 10),
            decoration: BoxDecoration(
              color: context.colors.soft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                const Icon(Icons.save_outlined),
                const SizedBox(width: 14),
                Expanded(child: Text(backup.problem!)),
                const SizedBox(width: 8),
                if (onOpenAccount != null)
                  TextButton(
                    onPressed: onOpenAccount,
                    child: const Text('See backups'),
                  ),
                IconButton(
                  tooltip: 'Dismiss',
                  icon: const Icon(Icons.close),
                  onPressed: backup.dismissNote,
                ),
              ],
            ),
          ),
  );
}
