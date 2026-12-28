import 'package:flutter/material.dart';

import '../models/duplicate_pair.dart';
import '../widgets/journal_card.dart';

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
      backgroundColor: const Color.fromARGB(255, 247, 195, 212),
      appBar: AppBar(
        backgroundColor: Colors.pink.shade200,
        title: const Text('Books You Have Twice'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  'These books are on this device and in your online library. '
                  'Combining makes one book and keeps the notes, quotes, '
                  'characters and feelings from both.',
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: widget.pairs.length,
                  itemBuilder: (context, index) => _buildPair(widget.pairs[index]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Decide later'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context, _choices),
                        child: const Text('Continue'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPair(DuplicatePair pair) {
    final differences = pair.differences;
    return JournalCard(
      title: pair.here.title,
      tagColor: const Color(0xFFD98D74),
      child: RadioGroup<DuplicateChoice>(
        groupValue: _choices[pair],
        onChanged: (choice) => setState(() => _choices[pair] = choice!),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(pair.here.author),
            for (final d in differences)
              Text('${d.label}: ${d.here} here, ${d.online} online'),
            if (differences.isEmpty)
              _buildOption('Combine', DuplicateChoice.combineKeepingHere)
            else ...[
              _buildOption(
                "Combine, using this device's details",
                DuplicateChoice.combineKeepingHere,
              ),
              _buildOption(
                'Combine, using the online details',
                DuplicateChoice.combineKeepingOnline,
              ),
            ],
            _buildOption('Keep both', DuplicateChoice.keepBoth),
          ],
        ),
      ),
    );
  }

  Widget _buildOption(String label, DuplicateChoice choice) =>
      // Without its own Material, the card would hide the click highlight
      Material(
        type: MaterialType.transparency,
        child: RadioListTile<DuplicateChoice>(
          value: choice,
          title: Text(label),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      );
}
