import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tap_na/core/models/profile_data.dart';
import 'package:tap_na/features/contacts/saved_contact.dart';
import 'package:tap_na/features/home/card_preview_sheet.dart';

void main() {
  testWidgets('tap preview shows banner and actions, then profile and undo', (
    tester,
  ) async {
    final load = Completer<TappedCardPreviewData>();
    var undoneId = '';
    final profile = ProfileData.fromApi({
      'publicProfileUrl': 'https://tapnam.com/c/ada123',
      'profile': {
        'name': 'Ada Lovelace',
        'title': 'Director',
        'company': 'Tap Na',
        'phone': '+264811234567',
        'email': 'ada@tapnam.com',
        'banner': 'https://tapnam.com/images/background.png',
      },
    });
    final contact = SavedContact(
      id: 'lead_ada',
      name: 'Ada Lovelace',
      phone: '+264811234567',
      email: 'ada@tapnam.com',
      company: 'Tap Na',
      title: 'Director',
      note: '',
      source: 'exchange',
      createdAt: DateTime(2026, 12, 24),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () {
                  showTappedDigitalCardPreview(
                    context,
                    load: () => load.future,
                    onUndoLead: (item) async {
                      undoneId = item.id;
                    },
                  );
                },
                child: const Text('Open tap preview'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open tap preview'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('digital-card-preview-skeleton')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Save to phone book'), findsOneWidget);
    expect(find.text('Create note'), findsOneWidget);
    expect(find.text('Book meeting'), findsOneWidget);
    expect(find.text('Add tag'), findsOneWidget);
    expect(find.text('AI Notetaker'), findsOneWidget);
    expect(find.text('Ada Lovelace'), findsNothing);

    load.complete(
      TappedCardPreviewData(profile: profile, contact: contact),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Ada Lovelace'), findsWidgets);
    expect(find.text('Save to phone book'), findsOneWidget);
    expect(find.text('Create note'), findsOneWidget);
    expect(find.text('Added to leads'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(undoneId, 'lead_ada');

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Added to leads'), findsNothing);
  });
}
