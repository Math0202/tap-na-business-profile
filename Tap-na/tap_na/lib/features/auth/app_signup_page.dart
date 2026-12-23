import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/app_constants.dart';
import '../../core/services/profile_api_service.dart';
import '../../core/services/session_service.dart';
import '../contacts/country_dial_codes.dart';
import '../home/brand_icons.dart';
import '../events/event_models.dart';
import '../events/events_api.dart';
import '../events/interest_picker.dart';

class AppSignupPage extends StatefulWidget {
  const AppSignupPage({
    super.key,
    required this.onSignedUp,
    this.onCancel,
  });

  final Future<void> Function(String token) onSignedUp;
  final VoidCallback? onCancel;

  @override
  State<AppSignupPage> createState() => _AppSignupPageState();
}

class _AppSignupPageState extends State<AppSignupPage> {
  final _api = EventsApi();
  final _profileApi = ProfileApiService();
  final _picker = ImagePicker();
  int _step = 1;
  String? _error;
  String? _status;
  bool _saving = false;
  CountryDialCode _country = countryByIso2('NA');
  final _name = TextEditingController();
  final _role = TextEditingController();
  final _company = TextEditingController();
  final _phoneLocal = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _website = TextEditingController();
  final _linkedin = TextEditingController();
  final _address = TextEditingController();
  final _instagram = TextEditingController();
  final _facebook = TextEditingController();
  final _x = TextEditingController();
  final _youtube = TextEditingController();
  final _tiktok = TextEditingController();
  final Set<String> _interests = {};
  final Set<String> _openFields = {};
  List<InterestCategory> _categories = const [];
  String? _localAvatarPath;
  String? _localBannerPath;
  String _suggestedPhoto = '';
  String _suggestedBanner = '';
  String _suggestedLogo = '';
  bool _usePhoto = true;
  bool _useLogoBanner = true;

  static const _addFields = <(String, String, String)>[
    ('website', 'Website', 'website'),
    ('address', 'Physical address', 'location'),
    ('linkedin', 'LinkedIn', 'linkedin'),
    ('instagram', 'Instagram', 'instagram'),
    ('facebook', 'Facebook', 'facebook'),
    ('x', 'X', 'x'),
    ('youtube', 'YouTube', 'youtube'),
    ('tiktok', 'TikTok', 'tiktok'),
  ];

  Set<String> get _presets => {
    for (final category in _categories) ...category.items,
  };

  String get _fullPhone {
    final local = _phoneLocal.text.trim().replaceAll(RegExp(r'^0+'), '');
    if (local.isEmpty) return '';
    return '${_country.dialCode}$local';
  }

  TextEditingController _controllerFor(String key) {
    switch (key) {
      case 'website':
        return _website;
      case 'address':
        return _address;
      case 'linkedin':
        return _linkedin;
      case 'instagram':
        return _instagram;
      case 'facebook':
        return _facebook;
      case 'x':
        return _x;
      case 'youtube':
        return _youtube;
      default:
        return _tiktok;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    _company.dispose();
    _phoneLocal.dispose();
    _email.dispose();
    _password.dispose();
    _website.dispose();
    _linkedin.dispose();
    _address.dispose();
    _instagram.dispose();
    _facebook.dispose();
    _x.dispose();
    _youtube.dispose();
    _tiktok.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    try {
      final categories = await _api.interestCatalog();
      if (!mounted) return;
      setState(() => _categories = categories);
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = err.toString());
    }
  }

  Future<void> _pickCountry() async {
    final selected = await showModalBottomSheet<CountryDialCode>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppConstants.cardColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => _SignupCountryDialSheet(current: _country),
    );
    if (selected == null || !mounted) return;
    setState(() => _country = selected);
  }

  Future<void> _pickBanner() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() => _localBannerPath = picked.path);
  }

  Future<void> _pickAvatar() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1280,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    setState(() => _localAvatarPath = picked.path);
  }

  bool _validEmail(String value) {
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value);
  }

  void _continueFromAccount() {
    final name = _name.text.trim();
    final email = _email.text.trim();
    final password = _password.text;
    if (name.isEmpty || _fullPhone.isEmpty || !_validEmail(email) || password.isEmpty) {
      setState(() {
        _error = 'Enter your name, phone, email, and password to continue.';
      });
      return;
    }
    setState(() {
      _error = null;
      _step = 2;
    });
  }

  void _continueFromProfile() {
    for (final key in _openFields) {
      if (_controllerFor(key).text.trim().isEmpty) {
        setState(() {
          _error = 'Fill in each added field, or remove it, before continuing.';
        });
        return;
      }
    }
    setState(() {
      _error = null;
      _step = 3;
    });
  }

  Future<void> _continueFromInterests() async {
    if (_interests.isEmpty) {
      setState(() => _error = 'Choose at least one interest to continue.');
      return;
    }
    await _finish();
  }

  Future<void> _finish() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    if (name.isEmpty || _fullPhone.isEmpty || !_validEmail(email) || _password.text.isEmpty) {
      setState(() {
        _error = 'Enter your name, phone, email, and password to continue.';
        _step = 1;
      });
      return;
    }
    for (final key in _openFields) {
      if (_controllerFor(key).text.trim().isEmpty) {
        setState(() {
          _error = 'Fill in each added field, or remove it, before continuing.';
          _step = 2;
        });
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
      _status = 'Creating your profile…';
    });
    try {
      final token = await _api.signup({
        'name': _name.text.trim(),
        'role': _role.text.trim(),
        'company': _company.text.trim(),
        'phone': _fullPhone,
        'email': _email.text.trim(),
        'password': _password.text,
        'banner': '',
        'avatar': '',
        'website': _website.text.trim(),
        'address': _address.text.trim(),
        'linkedin': _linkedin.text.trim(),
        'instagram': _instagram.text.trim(),
        'facebook': _facebook.text.trim(),
        'x': _x.text.trim(),
        'youtube': _youtube.text.trim(),
        'tiktok': _tiktok.text.trim(),
        'interests': [
          for (final label in _interests)
            {
              'label': label,
              'source': _presets.contains(label) ? 'preset' : 'custom',
            },
        ],
      });
      if (token.isEmpty) {
        throw EventsApiException('Signup did not return a session');
      }
      await SessionService().storeSession(accessToken: token);
      if (!mounted) return;
      setState(() => _status = 'Saving photos and links…');

      String avatar = '';
      String banner = '';
      if (_localAvatarPath != null) {
        final uploaded = await _profileApi.uploadMedia(
          token: token,
          filePath: _localAvatarPath!,
          kind: 'avatar',
        );
        if (uploaded.url == null) {
          throw EventsApiException(uploaded.error ?? 'Could not upload profile photo');
        }
        avatar = uploaded.url!;
      }
      if (_localBannerPath != null) {
        final uploaded = await _profileApi.uploadMedia(
          token: token,
          filePath: _localBannerPath!,
          kind: 'banner',
        );
        if (uploaded.url == null) {
          throw EventsApiException(uploaded.error ?? 'Could not upload banner');
        }
        banner = uploaded.url!;
      }
      await _profileApi.updateProfile(
        token: token,
        body: {
          if (avatar.isNotEmpty) 'avatar': avatar,
          if (banner.isNotEmpty) 'banner': banner,
          'website': _website.text.trim(),
          'address': _address.text.trim(),
          'linkedin': _linkedin.text.trim(),
          'instagram': _instagram.text.trim(),
          'facebook': _facebook.text.trim(),
          'x': _x.text.trim(),
          'youtube': _youtube.text.trim(),
          'tiktok': _tiktok.text.trim(),
        },
      );

      if (avatar.isEmpty || banner.isEmpty) {
        if (!mounted) return;
        setState(() => _status = 'Looking up your photo and company logo…');
        final found = await _api.enrichProfile(
          needPhoto: avatar.isEmpty,
          needBanner: banner.isEmpty,
          country: _country.iso2,
        );
        _suggestedPhoto = avatar.isEmpty ? '${found['photo'] ?? ''}' : '';
        _suggestedLogo = banner.isEmpty ? '${found['logo'] ?? found['banner'] ?? ''}' : '';
        _suggestedBanner = banner.isEmpty ? '${found['banner'] ?? found['logo'] ?? ''}' : '';
        if (_suggestedPhoto.isNotEmpty || _suggestedBanner.isNotEmpty) {
          if (!mounted) return;
          setState(() {
            _step = 4;
            _saving = false;
            _status = null;
          });
          return;
        }
      }
      await widget.onSignedUp(token);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _status = null;
        _saving = false;
      });
    }
  }

  Future<void> _confirmEnrich() async {
    final token = await SessionService().accessToken ?? '';
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{};
      if (_usePhoto && _suggestedPhoto.isNotEmpty) body['avatar'] = _suggestedPhoto;
      if (_useLogoBanner && _suggestedBanner.isNotEmpty) {
        body['banner'] = _suggestedBanner;
        if (_suggestedLogo.isNotEmpty) body['logo'] = _suggestedLogo;
      }
      if (body.isNotEmpty) {
        await _profileApi.updateProfile(token: token, body: body);
      }
      await widget.onSignedUp(token);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: _step == 1 ? 'Back to login' : 'Back',
          onPressed: _saving
              ? null
              : () async {
                  if (_step == 1) {
                    widget.onCancel?.call();
                    return;
                  }
                  if (_step == 4) {
                    final token = await SessionService().accessToken ?? '';
                    await widget.onSignedUp(token);
                    return;
                  }
                  setState(() => _step -= 1);
                },
          icon: Icon(_step == 1 ? Icons.close : Icons.arrow_back),
        ),
        title: _SignupStepProgress(step: _step),
      ),
      body: _step == 3
          ? Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: InterestPicker(
                      categories: _categories,
                      selected: _interests,
                      onToggle: (label, on) {
                        setState(() {
                          if (on) {
                            _interests.add(label);
                          } else {
                            _interests.remove(label);
                          }
                        });
                      },
                      onAdd: (label) {
                        final value = label.trim();
                        if (value.isEmpty) return;
                        setState(() => _interests.add(value));
                      },
                    ),
                  ),
                  if (_status != null) Text(_status!, style: TextStyle(color: muted)),
                  if (_error != null) Text(_error!, style: TextStyle(color: muted)),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _saving ? null : () => setState(() => _step = 2),
                        child: const Text('Back'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _saving ? null : _continueFromInterests,
                        child: Text(_saving ? 'Saving…' : 'Finish'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (_error != null && _step != 3)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_error!, style: TextStyle(color: muted)),
                  ),
                if (_step == 1) ...[
                  _field(_name, 'Name'),
                  _field(_role, 'Role'),
                  _field(_company, 'Company'),
                  _phoneField(text),
                  _field(_email, 'Email'),
                  _field(_password, 'Password', obscure: true),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _continueFromAccount,
                      child: const Text('Continue'),
                    ),
                  ),
                ] else if (_step == 2) ...[
                  _mediaPicker(text, muted),
                  const SizedBox(height: 16),
                  ..._addFieldSection(text),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setState(() => _step = 1),
                        child: const Text('Back'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _continueFromProfile,
                        child: const Text('Continue'),
                      ),
                    ],
                  ),
                ] else ...[
                  Text(
                    'We found a photo and/or company logo you can use on your profile.',
                    style: TextStyle(color: muted),
                  ),
                  const SizedBox(height: 16),
                  if (_suggestedPhoto.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.network(
                        _suggestedPhoto,
                        height: 96,
                        width: 96,
                        fit: BoxFit.cover,
                      ),
                    ),
                    CheckboxListTile(
                      value: _usePhoto,
                      onChanged: (value) => setState(() => _usePhoto = value ?? true),
                      title: Text(
                        'Use this profile photo',
                        style: TextStyle(color: text),
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                  if (_suggestedBanner.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(
                        _suggestedBanner,
                        height: 120,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    CheckboxListTile(
                      value: _useLogoBanner,
                      onChanged: (value) => setState(() => _useLogoBanner = value ?? true),
                      title: Text(
                        'Use the company logo as the profile banner',
                        style: TextStyle(color: text),
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                  if (_error != null) Text(_error!, style: TextStyle(color: muted)),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () async {
                                final token = await SessionService().accessToken ?? '';
                                await widget.onSignedUp(token);
                              },
                        child: const Text('Skip'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _saving ? null : _confirmEnrich,
                        child: Text(_saving ? 'Saving…' : 'Confirm'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  Widget _phoneField(Color text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          InkWell(
            onTap: _pickCountry,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              decoration: BoxDecoration(
                color: AppConstants.elevatedColor(context),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_country.flag, style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 6),
                  Text(
                    _country.dialCode,
                    style: TextStyle(color: text, fontWeight: FontWeight.w700),
                  ),
                  Icon(Icons.expand_more, color: text, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _phoneLocal,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: TextStyle(color: text),
              decoration: InputDecoration(
                labelText: 'Phone',
                filled: true,
                fillColor: AppConstants.elevatedColor(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: AppConstants.borderColor(context)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mediaPicker(Color text, Color muted) {
    final border = AppConstants.borderColor(context);
    ImageProvider? bannerImage;
    ImageProvider? avatarImage;
    if (_localBannerPath != null) {
      bannerImage = FileImage(File(_localBannerPath!));
    }
    if (_localAvatarPath != null) {
      avatarImage = FileImage(File(_localAvatarPath!));
    }
    return Column(
      children: [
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
                    : DecorationImage(image: bannerImage, fit: BoxFit.cover),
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
                          style: TextStyle(color: muted, fontWeight: FontWeight.w700),
                        ),
                      ],
                    )
                  : Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        margin: const EdgeInsets.all(8),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                backgroundColor: AppConstants.elevatedColor(context),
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
                  avatarImage == null ? 'Add profile photo' : 'Change profile photo',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _addFieldSection(Color text) {
    final widgets = <Widget>[];
    for (final field in _addFields) {
      final controller = _controllerFor(field.$1);
      final open = _openFields.contains(field.$1) || controller.text.trim().isNotEmpty;
      if (!open) continue;
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              BrandMark(
                iconKey: field.$3,
                size: 22,
                color: text,
              ),
              const SizedBox(width: 8),
              Expanded(child: _field(controller, field.$2, padded: false)),
              IconButton(
                onPressed: () {
                  setState(() {
                    controller.clear();
                    _openFields.remove(field.$1);
                  });
                },
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      );
    }
    final empty = _addFields
        .where((field) =>
            !_openFields.contains(field.$1) &&
            _controllerFor(field.$1).text.trim().isEmpty)
        .toList();
    if (empty.isNotEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Add', style: TextStyle(color: text, fontWeight: FontWeight.w700)),
        ),
      );
      widgets.add(
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final field in empty)
              OutlinedButton.icon(
                onPressed: () => setState(() => _openFields.add(field.$1)),
                icon: BrandMark(iconKey: field.$3, size: 18, color: text),
                label: Text(field.$2),
              ),
          ],
        ),
      );
      widgets.add(const SizedBox(height: 12));
    }
    return widgets;
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool obscure = false,
    bool padded = true,
  }) {
    final field = TextField(
      controller: controller,
      obscureText: obscure,
      style: TextStyle(color: AppConstants.textColor(context)),
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: AppConstants.elevatedColor(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppConstants.borderColor(context)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppConstants.borderColor(context)),
        ),
      ),
    );
    if (!padded) return field;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: field,
    );
  }
}

class _SignupStepProgress extends StatelessWidget {
  const _SignupStepProgress({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    final active = AppConstants.textColor(context);
    final idle = AppConstants.borderColor(context);
    final current = step >= 4 ? 3 : step.clamp(1, 3);
    return Row(
      children: [
        for (var i = 1; i <= 3; i++) ...[
          if (i > 1) const SizedBox(width: 8),
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              height: 6,
              decoration: BoxDecoration(
                color: i <= current ? active : idle,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SignupCountryDialSheet extends StatefulWidget {
  const _SignupCountryDialSheet({required this.current});

  final CountryDialCode current;

  @override
  State<_SignupCountryDialSheet> createState() => _SignupCountryDialSheetState();
}

class _SignupCountryDialSheetState extends State<_SignupCountryDialSheet> {
  final _search = TextEditingController();
  late List<CountryDialCode> _results;

  @override
  void initState() {
    super.initState();
    _results = kCountryDialCodes;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final height = MediaQuery.sizeOf(context).height * 0.75;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppConstants.borderColor(context),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: _search,
              autofocus: true,
              style: TextStyle(color: text),
              decoration: InputDecoration(
                hintText: 'Search country or code',
                hintStyle: TextStyle(color: AppConstants.textMutedColor(context)),
                prefixIcon: Icon(Icons.search, color: AppConstants.textMutedColor(context)),
                filled: true,
                fillColor: AppConstants.elevatedColor(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (value) {
                setState(() => _results = searchCountryDialCodes(value));
              },
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _results.length,
              itemBuilder: (context, index) {
                final country = _results[index];
                final selected = country.iso2 == widget.current.iso2 &&
                    country.dialCode == widget.current.dialCode;
                return ListTile(
                  leading: Text(country.flag, style: const TextStyle(fontSize: 22)),
                  title: Text(country.name, style: TextStyle(color: text)),
                  trailing: Text(
                    country.dialCode,
                    style: TextStyle(
                      color: AppConstants.textSecondaryColor(context),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  selected: selected,
                  onTap: () => Navigator.pop(context, country),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
