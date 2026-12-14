import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tap_na/core/app_constants.dart';
import 'package:tap_na/core/models/profile_data.dart';
import 'package:tap_na/features/home/cards_page.dart';
import 'package:tap_na/features/home/owner_home.dart';
import 'package:tap_na/features/scan/scan_page.dart';

void main() {
  testWidgets('full profile view still shows share and save contact', (tester) async {
    final profile = ProfileData.fromApi({
      'publicProfileUrl': 'https://tapnam.com/c/ada',
      'profile': {
        'name': 'Ada Lovelace',
        'title': 'Director',
        'company': 'Tap Na',
        'phone': '+264811234567',
        'email': 'ada@tapnam.com',
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: OwnerHome(profile: profile),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.ios_share), findsOneWidget);
    expect(find.text('Save Contact'), findsOneWidget);
  });

  testWidgets('cards page shows stacked digital card with preview', (tester) async {
    final profile = ProfileData.fromApi({
      'publicProfileUrl': 'https://tapnam.com/c/ada',
      'shareSlug': 'ada',
      'name': 'Ada Lovelace',
      'title': 'Director',
      'company': 'Tap Na',
      'cards': [
        {'slug': 'ada', 'kind': 'personal', 'status': 'linked'},
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: CardsPage(profile: profile),
      ),
    );
    await tester.pump();

    expect(find.text('Ada Lovelace'), findsWidgets);
    expect(find.text('Digital Business card 1'), findsWidgets);
    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Create new'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Director'), findsWidgets);
    expect(find.text('Tap Na'), findsWidgets);
  });

  testWidgets('scan page renders mode toggle chips and business card frame', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ScanPage(onBack: () {}),
      ),
    );
    await tester.pump();
    // Drain camera open delay so no pending timers remain.
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.text('QR Code'), findsOneWidget);
    expect(find.text('Business Card'), findsOneWidget);
    expect(find.text('Event Badge'), findsOneWidget);
    expect(find.text('Scan contact information'), findsOneWidget);
    expect(
      find.text('Capture name & Company info, we will add the info to your contacts.'),
      findsOneWidget,
    );

    // Default mode is business card.
    expect(find.text('FULL NAME'), findsOneWidget);
    expect(find.text('COMPANY'), findsOneWidget);
  });

  testWidgets('AppConstants resolves theme colors dynamically', (tester) async {
    late Color darkBg;
    late Color lightBg;

    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('dark'),
        theme: ThemeData(
          brightness: Brightness.dark,
          colorScheme: const ColorScheme.dark(),
        ),
        home: Builder(
          builder: (context) {
            darkBg = AppConstants.backgroundColor(context);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();

    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('light'),
        theme: ThemeData(
          brightness: Brightness.light,
          colorScheme: const ColorScheme.light(),
        ),
        home: Builder(
          builder: (context) {
            lightBg = AppConstants.backgroundColor(context);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();

    expect(darkBg, AppConstants.bg);
    expect(lightBg, AppConstants.lightBg);
  });
}
