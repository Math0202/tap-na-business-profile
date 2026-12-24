import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'saved_contact.dart';

class ContactStore extends ChangeNotifier {
  ContactStore({Directory? directory}) : _directory = directory;

  static final ContactStore instance = ContactStore();

  final Directory? _directory;
  final List<SavedContact> _contacts = [];
  bool _loaded = false;
  bool _notifyScheduled = false;
  String _profileId = '';

  List<SavedContact> get contacts => List.unmodifiable(_contacts);

  SavedContact? find(String id) {
    for (final contact in _contacts) {
      if (contact.id == id) return contact;
    }
    return null;
  }

  void _safeNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    final phase = SchedulerBinding.instance.schedulerPhase;
    final defer =
        phase == SchedulerPhase.transientCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks ||
        phase == SchedulerPhase.persistentCallbacks;
    void fire() {
      _notifyScheduled = false;
      notifyListeners();
    }

    if (defer) {
      WidgetsBinding.instance.addPostFrameCallback((_) => fire());
    } else {
      scheduleMicrotask(fire);
    }
  }

  Future<void> bindProfile(String profileId) async {
    if (_directory != null) {
      await ensureLoaded();
      return;
    }
    final next = profileId.trim();
    if (_loaded && _profileId == next) return;
    _profileId = next;
    _loaded = false;
    _contacts.clear();
    if (next.isEmpty) {
      _safeNotify();
      return;
    }
    await ensureLoaded();
  }

  Future<void> dropRemoteContactsMissingFrom(Set<String> remoteIds) async {
    await ensureLoaded();
    final before = _contacts.length;
    _contacts.removeWhere((contact) {
      final id = contact.id.trim();
      if (id.isEmpty) return true;
      if (remoteIds.contains(id)) return false;
      return !RegExp(r'^\d+$').hasMatch(id);
    });
    if (_contacts.length == before) return;
    await _write();
    _safeNotify();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    if (_directory == null && _profileId.isEmpty) {
      _loaded = true;
      _safeNotify();
      return;
    }
    final file = await _file();
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        final rows = decoded is Map ? decoded['contacts'] : null;
        if (rows is List) {
          _contacts
            ..clear()
            ..addAll(
              rows.whereType<Map>().map(
                (row) => SavedContact.fromJson(Map<String, dynamic>.from(row)),
              ),
            );
        }
      } catch (_) {}
    }
    _contacts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _loaded = true;
    _safeNotify();
  }

  Future<void> upsertRemote(SavedContact contact) async {
    await ensureLoaded();
    final index = _contacts.indexWhere((item) => item.id == contact.id);
    if (index < 0) {
      _contacts.insert(0, contact);
    } else {
      final existing = _contacts[index];
      _contacts[index] = contact.copyWith(
        note: contact.note.isNotEmpty ? contact.note : existing.note,
        tags: contact.tags.isNotEmpty ? contact.tags : existing.tags,
        photoPath: contact.photoPath ?? existing.photoPath,
        cardImagePath: contact.cardImagePath ?? existing.cardImagePath,
        audioPath: contact.audioPath ?? existing.audioPath,
        logoPath: contact.logoPath ?? existing.logoPath,
        bannerPath: contact.bannerPath ?? existing.bannerPath,
        peerProfileId: contact.peerProfileId.isNotEmpty
            ? contact.peerProfileId
            : existing.peerProfileId,
      );
    }
    _contacts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _write();
    _safeNotify();
  }

  Future<SavedContact> create({
    required String source,
    String name = '',
    String phone = '',
    String email = '',
    String company = '',
    String title = '',
    String note = '',
    String about = '',
    String location = '',
    String website = '',
    String country = 'NA',
    String enrichmentStatus = 'idle',
    String enrichmentStage = '',
    List<String> tags = const [],
    String? photoPath,
    String? cardImagePath,
    String? audioPath,
  }) async {
    await ensureLoaded();
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final contact = SavedContact(
      id: id,
      name: name.trim(),
      phone: phone.trim(),
      email: email.trim(),
      company: company.trim(),
      title: title.trim(),
      note: note.trim(),
      about: about.trim(),
      location: location.trim(),
      website: website.trim(),
      source: source,
      createdAt: DateTime.now(),
      country: country.trim().isEmpty ? 'NA' : country.trim(),
      enrichmentStatus: enrichmentStatus,
      enrichmentStage: enrichmentStage,
      tags: tags
          .map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty)
          .toList(),
      photoPath: await _copyMedia(photoPath, 'photo_$id'),
      cardImagePath: await _copyMedia(cardImagePath, 'card_$id'),
      audioPath: await _copyMedia(audioPath, 'audio_$id'),
    );
    _contacts.insert(0, contact);
    await _write();
    _safeNotify();
    return contact;
  }

  List<SavedContact> findDuplicates({
    required String name,
    required String phone,
    required String company,
  }) {
    final normalizedPhone = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final normalizedName = name.trim().toLowerCase();
    final normalizedCompany = company.trim().toLowerCase();
    return _contacts.where((contact) {
      final phoneMatch =
          normalizedPhone.isNotEmpty &&
          contact.phone.replaceAll(RegExp(r'[^\d+]'), '') == normalizedPhone;
      final identityMatch =
          contact.name.trim().toLowerCase() == normalizedName &&
          contact.company.trim().toLowerCase() == normalizedCompany &&
          normalizedName.isNotEmpty;
      return phoneMatch || identityMatch;
    }).toList();
  }

  Future<void> update(SavedContact contact) async {
    await ensureLoaded();
    final index = _contacts.indexWhere((item) => item.id == contact.id);
    if (index < 0) return;
    _contacts[index] = contact;
    await _write();
    _safeNotify();
  }

  Future<SavedContact?> attachAudio(String id, String audioPath) async {
    await ensureLoaded();
    final current = find(id);
    if (current == null) return null;
    final next = current.copyWith(
      audioPath: await _copyMedia(audioPath, 'audio_$id'),
    );
    await update(next);
    return next;
  }

  /// Copy a picked gallery/camera file into local contact media (photo/logo).
  Future<String?> attachLocalImage({
    required String contactId,
    required String kind,
    required String sourcePath,
  }) async {
    final safeKind = kind == 'logo' ? 'logo' : 'photo';
    return _copyMedia(sourcePath, '${safeKind}_$contactId');
  }

  /// Download a remote image into local contact media (photo/logo/banner).
  Future<String?> cacheRemoteImage({
    required String contactId,
    required String kind,
    required String url,
  }) async {
    final source = url.trim();
    if (source.isEmpty || !source.startsWith('http')) return null;
    try {
      final client = HttpClient();
      final request = await client.getUrl(Uri.parse(source));
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        client.close(force: true);
        return null;
      }
      final bytes = await response.fold<List<int>>(
        <int>[],
        (prev, chunk) => prev..addAll(chunk),
      );
      client.close(force: true);
      if (bytes.length < 200) return null;
      final contentType = response.headers.contentType?.mimeType ?? '';
      final ext = contentType.contains('png')
          ? '.png'
          : contentType.contains('webp')
          ? '.webp'
          : '.jpg';
      final media = await mediaDirectory();
      final dest = File('${media.path}/${kind}_$contactId$ext');
      await dest.writeAsBytes(bytes, flush: true);
      return dest.path;
    } catch (_) {
      return null;
    }
  }

  Future<void> delete(String id) async {
    await ensureLoaded();
    _contacts.removeWhere((item) => item.id == id);
    await _write();
    _safeNotify();
  }

  Future<Directory> mediaDirectory() async {
    final root = await _root();
    final media = Directory('${root.path}/media');
    if (!await media.exists()) await media.create(recursive: true);
    return media;
  }

  String _safeTenant(String id) =>
      id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  Future<Directory> _root() async {
    final override = _directory;
    if (override != null) {
      if (!await override.exists()) await override.create(recursive: true);
      return override;
    }
    final base = await getApplicationDocumentsDirectory();
    final tenant = _profileId.isEmpty ? 'unbound' : _safeTenant(_profileId);
    final dir = Directory('${base.path}/tapna_contacts/$tenant');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _file() async {
    final root = await _root();
    return File('${root.path}/contacts.json');
  }

  Future<void> _write() async {
    final file = await _file();
    final payload = {
      'contacts': _contacts.map((item) => item.toJson()).toList(),
    };
    await file.writeAsString(jsonEncode(payload));
  }

  Future<String?> _copyMedia(String? sourcePath, String name) async {
    final path = sourcePath?.trim() ?? '';
    if (path.isEmpty) return null;
    final source = File(path);
    if (!await source.exists()) return path;
    final media = await mediaDirectory();
    final dot = path.lastIndexOf('.');
    final slash = path.lastIndexOf(Platform.pathSeparator);
    final ext = dot > slash ? path.substring(dot) : '';
    final dest = File('${media.path}/$name$ext');
    if (source.absolute.path == dest.absolute.path) return dest.path;
    await source.copy(dest.path);
    return dest.path;
  }
}
