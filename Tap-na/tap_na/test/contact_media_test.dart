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

  test('logo is banner; headshot is avatar when both exist', () {
    final both = contact(
      photoUrl: 'https://cdn.example.com/ada.jpg',
      logoUrl: 'https://img.logo.dev/tapnam.com?token=x',
    );
    expect(contactHasPhoto(both), isTrue);
    expect(contactUsesLogoAsAvatar(both), isFalse);
    expect((contactAvatarProvider(both) as NetworkImage).url, 'https://cdn.example.com/ada.jpg');
    expect((contactBannerProvider(both) as NetworkImage).url, 'https://img.logo.dev/tapnam.com?token=x');
  });

  test('headshot fills avatar only when there is no logo', () {
    final photoOnly = contact(photoUrl: 'https://cdn.example.com/ada.jpg');
    expect(contactUsesLogoAsAvatar(photoOnly), isFalse);
    expect((contactAvatarProvider(photoOnly) as NetworkImage).url, 'https://cdn.example.com/ada.jpg');
    expect(contactBannerProvider(photoOnly), isNull);
  });

  test('logo fills banner and avatar when there is no headshot', () {
    final logoOnly = contact(logoUrl: 'https://img.logo.dev/tapnam.com?token=x');
    expect(contactHasPhoto(logoOnly), isFalse);
    expect(contactUsesLogoAsAvatar(logoOnly), isTrue);
    expect((contactAvatarProvider(logoOnly) as NetworkImage).url, 'https://img.logo.dev/tapnam.com?token=x');
    expect((contactBannerProvider(logoOnly) as NetworkImage).url, 'https://img.logo.dev/tapnam.com?token=x');
  });

  test('rejects LinkedIn aero static sprites as photos', () {
    expect(isJunkPhotoUrl('https://static.licdn.com/aero-v1/sc/h/9c8pery4andzj6ohjkjp54ma2'), isTrue);
    expect(isRasterImageUrl('https://static.licdn.com/aero-v1/sc/h/9c8pery4andzj6ohjkjp54ma2'), isFalse);
    expect(isRasterImageUrl('https://cdn.example.com/ada.jpg'), isTrue);
  });

  test('does not load Brave or LinkedIn hotlink photos', () {
    const brave =
        'https://imgs.search.brave.com/WxwLDnCILf3rEwnCVHVh35jj3NPVjlj68EG1BMsqoTs/rs:fit:200:200:1:0/g:ce/abc';
    const linkedin =
        'https://media.licdn.com/dms/image/v2/example/profile-displayphoto-shrink_200_200/0/1';
    expect(isJunkPhotoUrl(brave), isTrue);
    expect(isRasterImageUrl(brave), isFalse);
    expect(isJunkPhotoUrl(linkedin), isTrue);
    expect(contactAvatarProvider(contact(photoUrl: brave)), isNull);
  });
}