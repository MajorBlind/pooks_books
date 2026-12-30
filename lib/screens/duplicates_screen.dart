import 'package:material_ui/material_ui.dart';

import '../models/duplicate_pair.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/panel.dart';

// Asks what to do with books that were added separately on two devices.
// Returns the choices, or null if the user would rather decide later.
class DuplicatesScreen extends StatefulWidget {
  final List<DuplicatePair> pairs;

  const DuplicatesScreen({super.key, required this.pairs});

  @override
  State<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends State<DuplicatesScreen> {
  late final Map<DuplicatePair, DuplicateChoice> _choices = {
    for (final pair in widget.pairs) pair: DuplicateChoice.combineKeepingHere,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(40, 32, 40, 8),
                    itemCount: widget.pairs.length + 1,
                    itemBuilder: (context, index) => index == 0
                        ? _buildIntro()
                        : _buildPair(widget.pairs[index - 1]),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(40, 16, 40, 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Decide later'),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: () => Navigator.pop(context, _choices),
                        child: const Text('Continue'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIntro() => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Books You Have Twice', style: heading(38)),
        const SizedBox(height: 12),
        const Text(
          'These books are on this device and in your online library. '
          'Combining makes one book and keeps the notes, quotes, '
          'characters and feelings from both.',
          style: TextStyle(fontSize: 16),
        ),
      ],
    ),
  );

  Widget _buildPair(DuplicatePair pair) {
    final hasDifferences = pair.differences.isNotEmpty;
    return Panel(
      margin: const EdgeInsets.only(bottom: 16),
      child: RadioGroup<DuplicateChoice>(
        groupValue: _choices[pair],
        onChanged: (choice) => setState(() => _choices[pair] = choice!),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(pair.here.title, style: heading(24)),
            const SizedBox(height: 4),
            Text(
              pair.here.author,
              style: TextStyle(color: context.colors.muted, fontSize: 16),
            ),
            const SizedBox(height: 16),
            if (hasDifferences) ...[
              _buildComparison(pair),
              const SizedBox(height: 12),
              _buildOption(
                "Combine, using this device's details",
                DuplicateChoice.combineKeepingHere,
              ),
              _buildOption(
                'Combine, using the online details',
                DuplicateChoice.combineKeepingOnline,
              ),
            ] else
              _buildOption('Combine', DuplicateChoice.combineKeepingHere),
            _buildOption('Keep both', DuplicateChoice.keepBoth),
          ],
        ),
      ),
    );
  }

  // Only the details that differ, with one copy in each column
  Widget _buildComparison(DuplicatePair pair) {
    Widget cell(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
    Widget text(String text, {bool quiet = false}) => cell(
      Text(
        text,
        style: quiet
            ? TextStyle(color: context.colors.muted)
            : const TextStyle(fontWeight: FontWeight.w800),
      ),
    );

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.colors.page,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(2),
          1: FlexColumnWidth(3),
          2: FlexColumnWidth(3),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(color: context.colors.soft),
            children: [
              const SizedBox.shrink(),
              text('This device'),
              text('Online'),
            ],
          ),
          for (final d in pair.differences)
            TableRow(
              children: [
                text(d.label, quiet: true),
                if (d.label == 'Cover') ...[
                  cell(BookCover(pair.here, width: 56)),
                  cell(BookCover(pair.online, width: 56)),
                ] else ...[
                  text(d.here),
                  text(d.online),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildOption(String label, DuplicateChoice choice) =>
      RadioListTile<DuplicateChoice>(
        value: choice,
        title: Text(label),
        dense: true,
        contentPadding: EdgeInsets.zero,
      );
}
