import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../../core/services/profile_api_service.dart';
import '../../core/services/profile_cache_service.dart';
import '../../core/services/session_service.dart';
import '../../core/services/widget_sync_service.dart';
import 'owner_home.dart';

enum CardEditorMode { edit, create }

class CardEditorResult {
  const CardEditorResult({
    this.profile,
    this.face,
  });

  final ProfileData? profile;
  final BusinessCardFace? face;
}

Future<CardEditorResult?> showCardEditorSheet(
  BuildContext context, {
  required ProfileData profile,
  required CardEditorMode mode,
  BusinessCardFace? face,
}) {
  return showModalBottomSheet<CardEditorResult>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => CardEditorSheet(
      profile: profile,
      mode: mode,
      face: face,
    ),
  );
}

class CardEditorSheet extends StatefulWidget {
  const CardEditorSheet({
    super.key,
    required this.profile,
    required this.mode,
    this.face,
  });

  final ProfileData profile;
  final CardEditorMode mode;
  final BusinessCardFace? face;

  @override
  State<CardEditorSheet> createState() => _CardEditorSheetState();
}

class _CardEditorSheetState extends State<CardEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _title;
  late final TextEditingController _company;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _bio;
  late final TextEditingController _website;
  late final TextEditingController _address;
  late final TextEditingController _country;

  final _picker = ImagePicker();
  String? _avatarUrl;
  String? _bannerUrl;
  String? _localAvatarPath;
  String? _localBannerPath;
  bool _saving = false;
  String? _error;

  bool get _isCreate => widget.mode == CardEditorMode.create;
  bool get _editLocalFace =>
      !_isCreate && (widget.face?.isLocal ?? false);

  String _pickProfile(String key) {
    final raw = widget.profile.raw[key];
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    final nested = widget.profile.raw['profile'];
    if (nested is Map) {
      final value = nested[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    final face = widget.face;
    final p = widget.profile;
    if (_isCreate) {
      _name = TextEditingController();
      _title = TextEditingController();
      _company = TextEditingController();
      _phone = TextEditingController();
      _email = TextEditingController();
      _bio = TextEditingController();
      _website = TextEditingController();
      _address = TextEditingController();
      _country = TextEditingController();
    } else {
      _name = TextEditingController(text: face?.name ?? p.name);
      _title = TextEditingController(text: face?.title ?? p.title);
      _company = TextEditingController(text: face?.company ?? p.company);
      _phone = TextEditingController(text: face?.phone ?? p.phone);
      _email = TextEditingController(text: face?.email ?? p.email);
      _bio = TextEditingController(text: face?.bio ?? p.bio);
      _website = TextEditingController(
        text: face?.website ?? _pickProfile('website'),
      );
      _address = TextEditingController(
        text: face?.address ??
            (_pickProfile('address').isNotEmpty
                ? _pickProfile('address')
                : _pickProfile('location')),
      );
      _country = TextEditingController(
        text: face?.country ?? _pickProfile('country'),
      );
      _avatarUrl = face?.avatarUrl ?? p.profileImageUrl;
      _bannerUrl = face?.bannerUrl ?? profileBannerUrl(p);
      _localAvatarPath = face?.localAvatarPath;
      _localBannerPath = face?.localBannerPath;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _company.dispose();
    _phone.dispose();
    _email.dispose();
    _bio.dispose();
    _website.dispose();
    _address.dispose();
    _country.dispose();
    super.dispose();
  }

  Future<void> _pickBanner() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _localBannerPath = picked.path;
      _bannerUrl = null;
    });
  }

  Future<void> _pickAvatar() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _localAvatarPath = picked.path;
      _avatarUrl = null;
    });
  }

  Future<String?> _uploadIfNeeded({
    required String token,
    required String kind,
    String? localPath,
    String? existingUrl,
  }) async {
    if (localPath == null || localPath.isEmpty) return existingUrl;
    final uploaded = await ProfileApiService().uploadMedia(
      token: token,
      filePath: localPath,
      kind: kind,
    );
    if (uploaded.unauthorized) {
      throw StateError('unauthorized');
    }
    if (uploaded.error != null || uploaded.url == null) {
      throw StateError(uploaded.error ?? 'Upload failed');
    }
    return uploaded.url;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    final token = await SessionService().accessToken;
    if (token == null || token.isEmpty) {
      setState(() {
        _saving = false;
        _error = 'Not signed in';
      });
      return;
    }

    try {
      final avatar = await _uploadIfNeeded(
        token: token,
        kind: 'avatar',
        localPath: _localAvatarPath,
        existingUrl: _avatarUrl,
      );
      final banner = await _uploadIfNeeded(
        token: token,
        kind: 'banner',
        localPath: _localBannerPath,
        existingUrl: _bannerUrl,
      );

      final fields = <String, dynamic>{
        'name': _name.text.trim(),
        'title': _title.text.trim(),
        'company': _company.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'website': _website.text.trim(),
        'address': _address.text.trim(),
        'country': _country.text.trim(),
        'bio': _bio.text.trim(),
        if (avatar != null) 'avatar': avatar,
        if (banner != null) 'banner': banner,
      };

      if (_isCreate || _editLocalFace) {
        final base = widget.face ??
            BusinessCardFace.facesFor(widget.profile).firstOrNull;
        final stamp = DateTime.now().millisecondsSinceEpoch;
        final face = BusinessCardFace(
          id: _editLocalFace
              ? widget.face!.id
              : 'local:$stamp',
          kind: widget.face?.kind ?? 'personal',
          label: widget.face?.label ?? '',
          shareSlug: base?.shareSlug ?? widget.profile.shareSlug,
          publicUrl: base?.publicUrl ?? widget.profile.publicProfileUrl,
          name: fields['name'] as String?,
          title: fields['title'] as String?,
          company: fields['company'] as String?,
          phone: fields['phone'] as String?,
          email: fields['email'] as String?,
          bio: fields['bio'] as String?,
          website: fields['website'] as String?,
          address: fields['address'] as String?,
          country: fields['country'] as String?,
          avatarUrl: avatar,
          bannerUrl: banner,
          localAvatarPath: avatar == null ? _localAvatarPath : null,
          localBannerPath: banner == null ? _localBannerPath : null,
        );
        if (!mounted) return;
        Navigator.of(context).pop(CardEditorResult(face: face));
        return;
      }

      // Edit linked/server card → update shared profile.
      final result = await ProfileApiService().updateProfile(
        token: token,
        body: fields,
      );
      if (!mounted) return;
      if (result.unauthorized) {
        setState(() {
          _saving = false;
          _error = 'Session expired. Please sign in again.';
        });
        return;
      }
      if (result.error != null && result.profile == null) {
        setState(() {
          _saving = false;
          _error = result.error;
        });
        return;
      }

      var updated = result.profile ?? widget.profile;
      final raw = Map<String, dynamic>.from(updated.raw);
      raw.addAll(fields);
      updated = updated.copyWith(
        name: fields['name'] as String,
        title: fields['title'] as String,
        company: fields['company'] as String,
        bio: fields['bio'] as String,
        profileImageUrl: avatar ?? updated.profileImageUrl,
        raw: raw,
        lastUpdated: DateTime.now(),
      );
      final saved = await ProfileCacheService().saveProfile(updated);
      await WidgetSyncService().sync(saved);
      if (!mounted) return;
      Navigator.of(context).pop(CardEditorResult(profile: saved));
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = err.toString().contains('unauthorized')
            ? 'Session expired. Please sign in again.'
            : err.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textMutedColor(context);
    final border = AppConstants.borderColor(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final title = _isCreate ? 'Create digital business card' : 'Edit card';

    ImageProvider? bannerImage;
    if (_localBannerPath != null && File(_localBannerPath!).existsSync()) {
      bannerImage = FileImage(File(_localBannerPath!));
    } else if (_bannerUrl != null && _bannerUrl!.trim().isNotEmpty) {
      bannerImage = NetworkImage(_bannerUrl!.trim());
    }

    ImageProvider? avatarImage;
    if (_localAvatarPath != null && File(_localAvatarPath!).existsSync()) {
      avatarImage = FileImage(File(_localAvatarPath!));
    } else if (_avatarUrl != null && _avatarUrl!.trim().isNotEmpty) {
      avatarImage = NetworkImage(_avatarUrl!.trim());
    }

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.92,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    const SizedBox(width: 48),
                    Expanded(
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: text,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close, color: text),
                    ),
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Color(0xFFF87171)),
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    Text(
                      _isCreate
                          ? 'Create a new card. Duplicate keeps a copy without opening this form.'
                          : 'Update this card’s details, banner, and photo.',
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: _pickBanner,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          height: 120,
                          decoration: BoxDecoration(
                            color: AppConstants.elevatedColor(context),
                            border: Border.all(color: border),
                            image: bannerImage == null
                                ? null
                                : DecorationImage(
                                    image: bannerImage,
                                    fit: BoxFit.cover,
                                  ),
                          ),
                          alignment: Alignment.center,
                          child: bannerImage == null
                              ? Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.image_outlined, color: muted),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Add banner',
                                      style: TextStyle(
                                        color: muted,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                )
                              : Align(
                                  alignment: Alignment.bottomRight,
                                  child: Container(
                                    margin: const EdgeInsets.all(8),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black54,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Text(
                                      'Change banner',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        GestureDetector(
                          onTap: _pickAvatar,
                          child: CircleAvatar(
                            radius: 36,
                            backgroundColor:
                                AppConstants.elevatedColor(context),
                            backgroundImage: avatarImage,
                            child: avatarImage == null
                                ? Icon(Icons.person_outline, color: muted)
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _pickAvatar,
                            icon: const Icon(Icons.photo_camera_outlined),
                            label: Text(
                              avatarImage == null
                                  ? 'Add profile photo'
                                  : 'Change profile photo',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _field(_name, 'Name'),
                    _field(_title, 'Title / role'),
                    _field(_company, 'Company'),
                    _field(_phone, 'Phone', keyboard: TextInputType.phone),
                    _field(
                      _email,
                      'Email',
                      keyboard: TextInputType.emailAddress,
                    ),
                    _field(_website, 'Website', keyboard: TextInputType.url),
                    _field(_address, 'Address'),
                    _field(_country, 'Country'),
                    _field(_bio, 'About', maxLines: 4),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        minimumSize: const Size.fromHeight(48),
                        shape: const StadiumBorder(),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_isCreate ? 'Create card' : 'Save changes'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboard,
    int maxLines = 1,
  }) {
    final text = AppConstants.textColor(context);
    final border = AppConstants.borderColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        maxLines: maxLines,
        style: TextStyle(color: text),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: AppConstants.textMutedColor(context)),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: text),
          ),
        ),
      ),
    );
  }
}
