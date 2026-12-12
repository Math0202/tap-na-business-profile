import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tap_na/core/app_constants.dart';
import 'package:tap_na/core/models/profile_data.dart';
import 'package:tap_na/features/home/owner_home.dart';
import 'package:tap_na/features/scan/scan_page.dart';

void main() {
  testWidgets('home displays iOS share icon and save contact button', (tester) async {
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

  testWidgets('scan page renders mode toggle chips and business card frame', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ScanPage(onBack: () {}),
      ),
    );
    await tester.pump();

    expect(find.text('QR Code'), findsOneWidget);
    expect(find.text('Business Card'), findsOneWidget);
    expect(find.text('Event Badge'), findsOneWidget);
    expect(find.text('Scan contact information'), findsOneWidget);
    expect(
      find.text('Capture name & Company info, we will add the info to your contacts.'),
      findsOneWidget,
    );

    // Switch to Business Card mode
    await tester.tap(find.text('Business Card'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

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
