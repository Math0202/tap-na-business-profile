import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tap_na/features/contacts/contact_store.dart';
import 'package:tap_na/features/contacts/saved_contact.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('contact store round trips a saved contact', () async {
    final dir = await Directory.systemTemp.createTemp('tapna_contacts');
    addTearDown(() => dir.delete(recursive: true));

    final store = ContactStore(directory: dir);
    final saved = await store.create(
      source: 'business_card',
      name: 'Ada Lovelace',
      phone: '+264811234567',
      email: 'ada@tapnam.com',
      note: 'Met at the stand',
    );

    final again = ContactStore(directory: dir);
    await again.ensureLoaded();

    expect(again.contacts, hasLength(1));
    expect(again.contacts.single.id, saved.id);
    expect(again.contacts.single.name, 'Ada Lovelace');
    expect(again.contacts.single.phone, '+264811234567');
    expect(again.contacts.single.note, 'Met at the stand');
    expect(again.contacts.single.source, 'business_card');
  });

  test('qr payload parser reads a vcard and a url', () {
    final card = parseQrPayload(
      'BEGIN:VCARD\r\nFN:Ada Lovelace\r\nTEL:+264811234567\r\nEMAIL:ada@tapnam.com\r\nEND:VCARD',
    );
    expect(card.isVcard, isTrue);
    expect(card.name, 'Ada Lovelace');
    expect(card.phone, '+264811234567');

    final url = parseQrPayload('https://tapnam.com/c/ada');
    expect(url.isUrl, isTrue);
    expect(url.isLaunchable, isTrue);
    expect(url.uri.toString(), 'https://tapnam.com/c/ada');

    final tel = parseQrPayload('tel:+264811234567');
    expect(tel.isLaunchable, isTrue);
    expect(tel.uri?.scheme, 'tel');

    final mail = parseQrPayload('mailto:ada@tapnam.com');
    expect(mail.isLaunchable, isTrue);
    expect(mail.uri?.scheme, 'mailto');

    final bare = parseQrPayload('tapnam.com');
    expect(bare.isLaunchable, isTrue);
    expect(bare.uri?.scheme, 'https');
  });
}
