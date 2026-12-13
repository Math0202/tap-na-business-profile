import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tap_na/features/contacts/contact_media.dart';
import 'package:tap_na/features/contacts/saved_contact.dart';

SavedContact contact({
  String source = 'manual',
  String? photoPath,
  String? cardImagePath,
  String photoUrl = '',
  String logoUrl = '',
}) {
  return SavedContact(
    id: '1',
    name: 'Ada Lovelace',
    phone: '',
    email: '',
    company: 'Tapnam',
    title: '',
    note: '',
    source: source,
    createdAt: DateTime.utc(2026, 1, 1),
    photoPath: photoPath,
    cardImagePath: cardImagePath,
    photoUrl: photoUrl,
    logoUrl: logoUrl,
  );
}

void main() {
  test('legacy card scans keep the photo as a card, not an avatar', () {
    final saved = SavedContact.fromJson({
      'id': '1',
      'name': 'Ada',
      'phone': '',
      'email': '',
      'company': 'Tapnam',
      'title': '',
      'note': '',
      'source': 'business_card',
      'createdAt': '2026-01-01T00:00:00.000Z',
      'photoPath': '/tmp/card.jpg',
    });
    expect(saved.cardImagePath, '/tmp/card.jpg');
    expect(saved.photoPath, isNull);
    expect(contactHasPhoto(saved), isFalse);
    expect(contactUsesLogoAsAvatar(saved), isFalse);
  });

  test('found profile photo is the avatar and banner; logo is fallback avatar', () {
    final withPhoto = contact(
      photoUrl: 'https://cdn.example.com/ada.jpg',
      logoUrl: 'https://img.logo.dev/tapnam.com?token=x',
    );
    expect(contactHasPhoto(withPhoto), isTrue);
    expect(contactUsesLogoAsAvatar(withPhoto), isFalse);
    expect(contactAvatarProvider(withPhoto), isA<NetworkImage>());
    expect(contactBannerProvider(withPhoto), isA<NetworkImage>());

    final logoOnly = contact(logoUrl: 'https://img.logo.dev/tapnam.com?token=x');
    expect(contactHasPhoto(logoOnly), isFalse);
    expect(contactUsesLogoAsAvatar(logoOnly), isTrue);
    expect(contactBannerProvider(logoOnly), isNull);
    expect(contactAvatarProvider(logoOnly), isA<NetworkImage>());
  });
}