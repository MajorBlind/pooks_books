import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../models/library_view.dart';
import '../theme.dart';

// The shelves change right away, so the result can be seen behind the box
Future<void> showFilterBox(
  BuildContext context, {
  required List<Book> books,
  required BookFilter filter,
  required ValueChanged<BookFilter> onChanged,
}) => showDialog<void>(
  context: context,
  barrierColor: Colors.black26,
  builder: (context) => StatefulBuilder(
    builder: (context, setState) {
      void change(BookFilter changed) {
        setState(() => filter = changed);
        onChanged(changed);
      }

      BookFilter edited({
        String? Function()? author,
        String? Function()? series,
        String? Function()? feeling,
        int? Function()? minRating,
      }) => BookFilter(
        author: author == null ? filter.author : author(),
        series: series == null ? filter.series : series(),
        feeling: feeling == null ? filter.feeling : feeling(),
        minRating: minRating == null ? filter.minRating : minRating(),
      );

      Widget pick<T>(
        String label,
        String any,
        T? value,
        List<(T, String)> choices,
        ValueChanged<T?> onPicked,
      ) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: DropdownButtonFormField<T?>(
          // Starts over when the filters are cleared
          key: ValueKey((label, value)),
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: label,
            filled: true,
            fillColor: context.colors.page,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
          items: [
            DropdownMenuItem(value: null, child: Text(any)),
            for (final (choice, text) in choices)
              DropdownMenuItem(
                value: choice,
                child: Text(text, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: onPicked,
        ),
      );

      // Keeps the current choice in the list even if no book has it any more
      List<(String, String)> texts(Iterable<String?> values, String? current) {
        final all = BookFilter.choices(values);
        return [
          if (current != null && !all.contains(current)) (current, current),
          for (final text in all) (text, text),
        ];
      }

      return AlertDialog(
        title: const Text('Filter books'),
        scrollable: true,
        content: SizedBox(
          width: 320,
          child: Column(
            children: [
              pick('Author', 'Any author', filter.author,
                  texts(books.map((b) => b.author), filter.author),
                  (v) => change(edited(author: () => v))),
              pick('Series', 'Any series', filter.series,
                  texts(books.map((b) => b.series), filter.series),
                  (v) => change(edited(series: () => v))),
              pick('Feeling', 'Any feeling', filter.feeling,
                  texts(books.expand((b) => b.feelings), filter.feeling),
                  (v) => change(edited(feeling: () => v))),
              pick('Rating', 'Any rating', filter.minRating, [
                for (var i = 5; i > 0; i--) (i, i == 5 ? '5 hearts' : '$i or more hearts'),
              ], (v) => change(edited(minRating: () => v))),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: filter.isEmpty ? null : () => change(const BookFilter()),
            child: const Text('Clear all'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      );
    },
  ),
);
