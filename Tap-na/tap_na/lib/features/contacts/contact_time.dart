const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String contactTimeBucketLabel(DateTime when, {DateTime? now}) {
  final local = when.toLocal();
  final clock = (now ?? DateTime.now()).toLocal();
  final today = DateTime(clock.year, clock.month, clock.day);
  final day = DateTime(local.year, local.month, local.day);
  if (day == today) return 'Today';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
  final lastWeekStart = today.subtract(const Duration(days: 6));
  if (!day.isBefore(lastWeekStart)) return 'Last week';
  if (day.year == today.year && day.month == today.month) return 'Last month';
  return '${_months[day.month - 1]} ${day.year}';
}

class ContactTimeGroup<T> {
  ContactTimeGroup(this.label, this.items);

  final String label;
  final List<T> items;
}

List<ContactTimeGroup<T>> groupByContactTime<T>(
  Iterable<T> items,
  DateTime Function(T item) createdAt, {
  DateTime? now,
}) {
  final groups = <ContactTimeGroup<T>>[];
  for (final item in items) {
    final label = contactTimeBucketLabel(createdAt(item), now: now);
    if (groups.isEmpty || groups.last.label != label) {
      groups.add(ContactTimeGroup<T>(label, [item]));
    } else {
      groups.last.items.add(item);
    }
  }
  return groups;
}