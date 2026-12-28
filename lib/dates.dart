const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July',
  'August', 'September', 'October', 'November', 'December',
];

String shortMonth(int month) => _months[month - 1].substring(0, 3);

// Leaves the year out when it's the current one
String friendlyDate(DateTime date, {DateTime? now}) {
  final day = '${_months[date.month - 1]} ${date.day}';
  return date.year == (now ?? DateTime.now()).year ? day : '$day, ${date.year}';
}
