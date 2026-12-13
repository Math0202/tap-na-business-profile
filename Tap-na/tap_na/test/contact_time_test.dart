import 'package:flutter_test/flutter_test.dart';
import 'package:tap_na/features/contacts/contact_time.dart';

void main() {
  final now = DateTime(2026, 12, 13, 15, 0);

  test('buckets today yesterday last week last month and older months', () {
    expect(contactTimeBucketLabel(DateTime(2026, 12, 13, 9), now: now), 'Today');
    expect(contactTimeBucketLabel(DateTime(2026, 12, 12, 22), now: now), 'Yesterday');
    expect(contactTimeBucketLabel(DateTime(2026, 12, 8), now: now), 'Last week');
    expect(contactTimeBucketLabel(DateTime(2026, 12, 1), now: now), 'Last month');
    expect(contactTimeBucketLabel(DateTime(2026, 2, 10), now: now), 'Feb 2026');
    expect(contactTimeBucketLabel(DateTime(2026, 1, 4), now: now), 'Jan 2026');
  });
}