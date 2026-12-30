import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../models/book.dart';
import '../models/reading_goal.dart';
import '../theme.dart';
import 'panel.dart';

// This year's reading goal, or an invitation to choose one
class GoalPanel extends StatelessWidget {
  final List<Book> books;
  // By year
  final Map<int, int> goals;
  final DateTime now;
  // Null removes the goal
  final ValueChanged<int?> onChanged;

  const GoalPanel({
    super.key,
    required this.books,
    required this.goals,
    required this.now,
    required this.onChanged,
  });

  Future<void> _edit(BuildContext context) async {
    final choice = await showDialog<({int? goal})>(
      context: context,
      builder: (context) => _GoalBox(
        year: now.year,
        current: goals[now.year],
        suggestion: goals[now.year - 1] ?? 12,
      ),
    );
    if (choice != null) onChanged(choice.goal);
  }

  @override
  Widget build(BuildContext context) {
    final goal = goals[now.year];
    final lastGoal = goals[now.year - 1];
    final quiet = TextStyle(color: context.colors.muted, fontSize: 16);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Your ${now.year} reading goal', style: heading(24)),
              ),
              if (goal != null)
                TextButton.icon(
                  onPressed: () => _edit(context),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Change goal'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (goal == null) ...[
            const Text(
              'How many books would you like to read this year?',
              style: TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () => _edit(context),
              icon: const Icon(Icons.flag_outlined),
              label: const Text('Set a goal'),
            ),
          ] else
            ..._buildProgress(
              context,
              GoalProgress.of(books, year: now.year, goal: goal),
            ),
          if (lastGoal != null) ...[
            const SizedBox(height: 14),
            Text(
              _describe(GoalProgress.of(books, year: now.year - 1, goal: lastGoal)),
              style: quiet,
            ),
          ],
        ],
      ),
    );
  }

  static String _describe(GoalProgress progress) =>
      '${progress.year}: ${progress.read} of ${progress.goal} '
      '${progress.goal == 1 ? 'book' : 'books'}';

  List<Widget> _buildProgress(BuildContext context, GoalProgress progress) {
    final colors = context.colors;
    final undated = GoalProgress.countUndated(books);
    final still = MediaQuery.disableAnimationsOf(context);
    return [
      Text(
        '${progress.read} of ${progress.goal} '
        '${progress.goal == 1 ? 'book' : 'books'} in ${progress.year}',
        style: heading(30),
      ),
      const SizedBox(height: 14),
      ExcludeSemantics(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress.fraction),
            duration: still ? Duration.zero : const Duration(milliseconds: 700),
            curve: Curves.easeOut,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 20,
              color: colors.accent,
              backgroundColor: colors.soft,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      if (progress.isReached)
        _buildCelebration(context, progress.describe(now), still)
      else
        Text(progress.describe(now), style: const TextStyle(fontSize: 18)),
      if (undated > 0) ...[
        const SizedBox(height: 8),
        Text(
          undated == 1
              ? "1 book you've read has no finish date, so it isn't counted."
              : "$undated books you've read have no finish date, so they aren't counted.",
          style: TextStyle(color: colors.muted, fontSize: 16),
        ),
      ],
    ];
  }

  // Pops into view when the goal is reached
  Widget _buildCelebration(BuildContext context, String text, bool still) =>
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.6, end: 1),
        duration: still ? Duration.zero : const Duration(milliseconds: 700),
        curve: Curves.elasticOut,
        builder: (context, scale, child) => Transform.scale(
          scale: scale,
          alignment: Alignment.centerLeft,
          child: child,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(
            color: context.colors.soft,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.celebration, color: context.colors.accent),
              const SizedBox(width: 12),
              Flexible(child: Text(text, style: heading(19))),
            ],
          ),
        ),
      );
}

class _GoalBox extends StatefulWidget {
  final int year;
  final int? current;
  final int suggestion;

  const _GoalBox({
    required this.year,
    required this.current,
    required this.suggestion,
  });

  @override
  State<_GoalBox> createState() => _GoalBoxState();
}

class _GoalBoxState extends State<_GoalBox> {
  late final _controller = TextEditingController(
    text: '${widget.current ?? widget.suggestion}',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  // Null while the box holds no usable number
  int? get _goal {
    final number = int.tryParse(_controller.text);
    return number == null || number < 1 || number > mostBooksInGoal ? null : number;
  }

  void _step(int by) {
    final next = ((int.tryParse(_controller.text) ?? 0) + by).clamp(1, mostBooksInGoal);
    setState(() => _controller.text = '$next');
  }

  void _save() {
    if (_goal case final goal?) Navigator.pop(context, (goal: goal));
  }

  @override
  Widget build(BuildContext context) {
    final goal = _goal;
    return AlertDialog(
      title: Text('Books to read in ${widget.year}'),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.outlined(
            tooltip: 'One fewer',
            onPressed: goal == 1 ? null : () => _step(-1),
            icon: const Icon(Icons.remove),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 120,
            child: TextField(
              controller: _controller,
              autofocus: true,
              textAlign: TextAlign.center,
              style: heading(26),
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: roundedField(context),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
          ),
          const SizedBox(width: 12),
          IconButton.outlined(
            tooltip: 'One more',
            onPressed: goal == mostBooksInGoal ? null : () => _step(1),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      actions: [
        if (widget.current != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            onPressed: () => Navigator.pop(context, (goal: null)),
            child: const Text('Remove goal'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: goal == null ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
