# NFC share

While a share sheet is open on Android, Host Card Emulation broadcasts the public card URL as a URI NDEF record. Another phone that taps this device can open the digital business card in a browser.

- Entry points: Share card / Share profile → **Tap phones to share**
- Android: HCE via `NdefHostApduService` (armed only while the share UI is open)
- iOS: cannot broadcast phone-to-phone; use QR, or write the link to an NFC tag from the tap sheet
