import 'package:flutter_test/flutter_test.dart';
import 'package:tap_na/core/models/profile_data.dart';
import 'package:tap_na/core/models/vcard.dart';
import 'package:tap_na/features/home/owner_home.dart';
import 'package:tap_na/features/settings/settings_page.dart';
import 'package:tap_na/features/shell/app_shell.dart';
import 'package:flutter/material.dart';

void main() {
  test('share vcard includes contact fields for the contacts app', () {
    final profile = ProfileData.fromApi({
      'publicProfileUrl': 'https://tapnam.com/c/ada',
      'profile': {
        'name': 'Ada Lovelace',
        'title': 'Director',
        'company': 'Tap Na',
        'phone': '+264811234567',
        'email': 'ada@tapnam.com',
        'address': 'Erf 62, Windhoek',
      },
    });
    final vcard = buildShareVcard(profile);
    expect(vcard, contains('BEGIN:VCARD'));
    expect(vcard, contains('FN:Ada Lovelace'));
    expect(vcard, contains('TEL;TYPE=CELL:+264811234567'));
    expect(vcard, contains('EMAIL:ada@tapnam.com'));
    expect(vcard, contains('ADR;TYPE=WORK:;;Erf 62\\, Windhoek;;;;'));
    expect(vcard, contains('URL:https://tapnam.com/c/ada'));
    expect(vcard, contains('END:VCARD'));
  });

  testWidgets('home shows the web card layout', (tester) async {
    final profile = ProfileData.fromApi({
      'publicProfileUrl': 'https://tapnam.com/c/ada',
      'profile': {
        'name': 'Ada',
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
    expect(find.text('Ada'), findsOneWidget);
    expect(find.text('Director'), findsOneWidget);
    expect(find.text('Tap Na'), findsOneWidget);
    expect(find.text('Share'), findsNothing);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Edit profile'), findsNothing);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Meeting'), findsOneWidget);
    expect(find.text('Save Contact'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('NUMBER'), findsNothing);
    expect(find.text('EMAIL'), findsNothing);
    expect(find.text('Add 2x2 widget'), findsNothing);
    expect(find.text('Add 4x2 widget'), findsNothing);
  });

  testWidgets('home keeps website and location under the social icons', (tester) async {
    final profile = ProfileData.fromApi({
      'publicProfileUrl': 'https://tapnam.com/c/ada',
      'profile': {
        'name': 'Ada',
        'title': 'Director',
        'company': 'Tap Na',
        'instagram': 'https://instagram.com/ada',
        'website': 'https://tapnam.com',
        'address': 'Windhoek',
      },
    });
    await tester.pumpWidget(MaterialApp(home: OwnerHome(profile: profile)));
    await tester.pump();
    expect(find.text('INSTAGRAM'), findsNothing);
    expect(find.text('WEBSITE'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('LOCATION'), 80);
    expect(find.text('LOCATION'), findsOneWidget);
    expect(find.text('https://tapnam.com'), findsOneWidget);
    expect(find.text('Windhoek'), findsOneWidget);
  });

  testWidgets('settings is the only place to pin widgets', (tester) async {
    final profile = ProfileData.fromApi({
      'publicProfileUrl': 'https://tapnam.com/c/ada',
      'profile': {
        'name': 'Ada',
        'title': 'Director',
        'company': 'Tap Na',
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(profile: profile, onLogout: () async {}),
      ),
    );
    await tester.pump();
    expect(find.text('Add 2x2 widget'), findsOneWidget);
    expect(find.text('Add 4x2 widget'), findsOneWidget);
    expect(find.text('Add 2x4 Widget'), findsNothing);
    expect(find.text('Log out'), findsOneWidget);
  });

  testWidgets('shell uses the floating glass navigation labels', (tester) async {
    final profile = ProfileData.fromApi({
      'publicProfileUrl': 'https://tapnam.com/c/ada',
      'profile': {
        'name': 'Ada',
        'title': 'Director',
        'company': 'Tap Na',
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        home: AppShell(profile: profile, onLogout: () async {}),
      ),
    );
    await tester.pump();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Contacts'), findsOneWidget);
    expect(find.text('Profile'), findsNothing);
    expect(find.byTooltip('Notifications'), findsOneWidget);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('Home screen widgets'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
  });
}
