import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_constants.dart';
import 'contact_media.dart';
import 'contact_scan_page.dart';
import 'contact_store.dart';
import 'contacts_api.dart';
import 'country_dial_codes.dart';
import 'saved_contact.dart';

class AddContactPage extends StatefulWidget {
  const AddContactPage({super.key});

  @override
  State<AddContactPage> createState() => _AddContactPageState();
}

class _AddContactPageState extends State<AddContactPage> {
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _title = TextEditingController();
  final _company = TextEditingController();
  final _phoneLocal = TextEditingController();
  final _email = TextEditingController();
  final _about = TextEditingController();
  final _location = TextEditingController();
  final _note = TextEditingController();
  final _website = TextEditingController();

  CountryDialCode _country = countryByIso2('NA');
  bool _busy = false;
  String? _error;

  bool _showEmail = false;
  bool _showTitle = false;
  bool _showAddress = false;
  bool _showPhone = false;
  bool _showWebsite = false;
  bool _showAbout = false;
  bool _showNote = false;

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _title.dispose();
    _company.dispose();
    _phoneLocal.dispose();
    _email.dispose();
    _about.dispose();
    _location.dispose();
    _note.dispose();
    _website.dispose();
    super.dispose();
  }

  String get _fullName {
    final parts = [_firstName.text.trim(), _lastName.text.trim()]
        .where((p) => p.isNotEmpty)
        .toList();
    return parts.join(' ');
  }

  String get _fullPhone {
    final local = _phoneLocal.text.trim().replaceAll(RegExp(r'^0+'), '');
    if (local.isEmpty) return '';
    return '${_country.dialCode}$local';
  }

  Future<void> _scan() async {
    final payload = await Navigator.of(context).push<QrPayload>(
      MaterialPageRoute(builder: (_) => const ContactScanPage()),
    );
    if (!mounted || payload == null) return;
    _applyPayload(payload);
  }

  void _applyPayload(QrPayload payload) {
    final name = payload.name.trim();
    if (name.isNotEmpty) {
      final parts = name.split(RegExp(r'\s+'));
      _firstName.text = parts.first;
      _lastName.text = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    }
    if (payload.company.trim().isNotEmpty) {
      _company.text = payload.company.trim();
    }
    if (payload.title.trim().isNotEmpty) {
      _title.text = payload.title.trim();
      _showTitle = true;
    }
    if (payload.email.trim().isNotEmpty) {
      _email.text = payload.email.trim();
      _showEmail = true;
    }
    if (payload.note.trim().isNotEmpty && !payload.isVcard) {
      _note.text = payload.note.trim();
      _showNote = true;
    }
    final phone = payload.phone.trim();
    if (phone.isNotEmpty) {
      _showPhone = true;
      final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
      CountryDialCode? matched;
      for (final c in kCountryDialCodes) {
        if (digits.startsWith(c.dialCode.replaceAll('+', ''))) {
          if (matched == null ||
              c.dialCode.length > matched.dialCode.length) {
            matched = c;
          }
        }
        if (digits.startsWith(c.dialCode)) {
          if (matched == null ||
              c.dialCode.length > matched.dialCode.length) {
            matched = c;
          }
        }
      }
      if (matched != null) {
        _country = matched;
        var local = digits;
        if (local.startsWith(matched.dialCode)) {
          local = local.substring(matched.dialCode.length);
        } else if (local.startsWith(matched.dialCode.replaceAll('+', ''))) {
          local = local.substring(matched.dialCode.length - 1);
        }
        _phoneLocal.text = local.replaceAll(RegExp(r'^0+'), '');
      } else {
        _phoneLocal.text = digits.replaceAll(RegExp(r'^\+?0*'), '');
      }
    }
    setState(() {});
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
      builder: (context) => _CountryDialSheet(current: _country),
    );
    if (selected == null || !mounted) return;
    setState(() => _country = selected);
  }

  Future<void> _submit() async {
    final name = _fullName;
    final company = _company.text.trim();
    final phone = _fullPhone;
    final email = _email.text.trim();
    final title = _title.text.trim();
    final about = _about.text.trim();
    final location = _location.text.trim();
    final note = _note.text.trim();
    final website = _website.text.trim();
    if (name.isEmpty || company.isEmpty) {
      setState(() => _error = 'First/last name and company are required.');
      return;
    }

    final duplicates = ContactStore.instance.findDuplicates(
      name: name,
      phone: phone,
      company: company,
    );
    if (duplicates.isNotEmpty && mounted) {
      final action = await showDialog<String>(
        context: context,
        useRootNavigator: true,
        builder: (context) => AlertDialog(
          title: const Text('Possible duplicate'),
          content: Text(
            'A similar contact already exists (${duplicates.first.displayName}). '
            'Open it, or create another?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, 'cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'open'),
              child: const Text('Open existing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'create'),
              child: const Text('Create anyway'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (action == null || action == 'cancel') return;
      if (action == 'open') {
        Navigator.of(context).pop(duplicates.first);
        return;
      }
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final contact = await ContactStore.instance.create(
        source: 'manual',
        name: name,
        company: company,
        phone: phone,
        email: email,
        title: title,
        about: about.length > 160 ? '${about.substring(0, 157)}…' : about,
        location: location,
        website: website,
        note: note,
        country: _country.iso2,
        enrichmentStatus: 'enriching',
        enrichmentStage: 'Starting…',
      );
      unawaited(() async {
        try {
          // Same OpenAI research brain as card scan — seed transcript stands in for OCR raw.
          final seedTranscript = [
            'source: manual',
            'name: ${contact.name}',
            'company: ${contact.company}',
            if (contact.title.trim().isNotEmpty) 'title: ${contact.title}',
            if (contact.phone.trim().isNotEmpty) 'phone: ${contact.phone}',
            if (contact.email.trim().isNotEmpty) 'email: ${contact.email}',
            if (contact.website.trim().isNotEmpty) 'website: ${contact.website}',
            if (contact.location.trim().isNotEmpty)
              'location: ${contact.location}',
            if (contact.about.trim().isNotEmpty) 'about: ${contact.about}',
            'country: ${contact.country}',
          ].join('\n');
          final snap = await ContactsApi().enrich(
            id: contact.id,
            name: contact.name,
            company: contact.company,
            phone: contact.phone,
            email: contact.email,
            country: contact.country,
            title: contact.title,
            about: contact.about,
            location: contact.location,
            website: contact.website,
            ocrRaw: seedTranscript,
            force: true,
          );
          final latest = ContactStore.instance.find(contact.id) ?? contact;
          await ContactStore.instance.update(
            latest.copyWith(
              enrichmentStatus: snap.status,
              enrichmentStage: snap.enrichmentStage,
              enrichment: snap.enrichment,
              website:
                  snap.website.isNotEmpty ? snap.website : latest.website,
              linkedinUrl: snap.linkedinUrl.isNotEmpty
                  ? snap.linkedinUrl
                  : latest.linkedinUrl,
              logoUrl: snap.logoUrl.isNotEmpty ? snap.logoUrl : latest.logoUrl,
              photoUrl:
                  snap.photoUrl.isNotEmpty ? snap.photoUrl : latest.photoUrl,
              bannerUrl: resolvedContactBannerUrl(
                logoUrl: snap.logoUrl.isNotEmpty ? snap.logoUrl : latest.logoUrl,
                photoUrl: '',
              ),
            ),
          );
        } catch (_) {
          /* list poller continues enrichment status */
        }
      }());
      if (!mounted) return;
      Navigator.of(context).pop(contact);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = err.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        title: const Text('Add contact'),
        actions: [
          IconButton(
            tooltip: 'Scan',
            onPressed: _busy ? null : _scan,
            icon: const Icon(Icons.qr_code_scanner),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text(
            'Create the contact now. We’ll enrich the profile in the background.',
            style: TextStyle(color: AppConstants.textSecondaryColor(context)),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _labeled(
                  'First name',
                  TextField(
                    controller: _firstName,
                    textCapitalization: TextCapitalization.words,
                    style: TextStyle(color: text),
                    decoration: _decoration(context, 'Jane'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _labeled(
                  'Last name',
                  TextField(
                    controller: _lastName,
                    textCapitalization: TextCapitalization.words,
                    style: TextStyle(color: text),
                    decoration: _decoration(context, 'Doe'),
                  ),
                ),
              ),
            ],
          ),
          _labeled(
            'Company',
            TextField(
              controller: _company,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: text),
              decoration: _decoration(context, 'Company name'),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!_showEmail)
                _fieldChip('+ Email', () => setState(() => _showEmail = true)),
              if (!_showTitle)
                _fieldChip(
                  '+ Job Title',
                  () => setState(() => _showTitle = true),
                ),
              if (!_showAddress)
                _fieldChip(
                  '+ Address',
                  () => setState(() => _showAddress = true),
                ),
              if (!_showPhone)
                _fieldChip('+ Phone', () => setState(() => _showPhone = true)),
              if (!_showWebsite)
                _fieldChip(
                  '+ Website',
                  () => setState(() => _showWebsite = true),
                ),
              if (!_showAbout)
                _fieldChip('+ About', () => setState(() => _showAbout = true)),
              if (!_showNote)
                _fieldChip('+ Note', () => setState(() => _showNote = true)),
            ],
          ),
          const SizedBox(height: 12),
          if (_showPhone)
            _expandableField(
              label: 'Phone',
              onRemove: () => setState(() {
                _showPhone = false;
                _phoneLocal.clear();
              }),
              child: Row(
                children: [
                  InkWell(
                    onTap: _busy ? null : _pickCountry,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 14,
                      ),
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
                            style: TextStyle(
                              color: text,
                              fontWeight: FontWeight.w700,
                            ),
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
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      style: TextStyle(color: text),
                      decoration: _decoration(context, '81 234 5678'),
                    ),
                  ),
                ],
              ),
            ),
          if (_showEmail)
            _expandableField(
              label: 'Email',
              onRemove: () => setState(() {
                _showEmail = false;
                _email.clear();
              }),
              child: TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'name@company.com'),
              ),
            ),
          if (_showTitle)
            _expandableField(
              label: 'Job Title',
              onRemove: () => setState(() {
                _showTitle = false;
                _title.clear();
              }),
              child: TextField(
                controller: _title,
                textCapitalization: TextCapitalization.words,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'Audit Partner'),
              ),
            ),
          if (_showAddress)
            _expandableField(
              label: 'Address',
              onRemove: () => setState(() {
                _showAddress = false;
                _location.clear();
              }),
              child: TextField(
                controller: _location,
                textCapitalization: TextCapitalization.words,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'Windhoek, Namibia'),
              ),
            ),
          if (_showWebsite)
            _expandableField(
              label: 'Website',
              onRemove: () => setState(() {
                _showWebsite = false;
                _website.clear();
              }),
              child: TextField(
                controller: _website,
                keyboardType: TextInputType.url,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'company.com'),
              ),
            ),
          if (_showAbout)
            _expandableField(
              label: 'About',
              onRemove: () => setState(() {
                _showAbout = false;
                _about.clear();
              }),
              child: TextField(
                controller: _about,
                maxLength: 160,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'Short bio'),
              ),
            ),
          if (_showNote)
            _expandableField(
              label: 'Private note',
              onRemove: () => setState(() {
                _showNote = false;
                _note.clear();
              }),
              child: TextField(
                controller: _note,
                maxLines: 3,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'Notes only you see'),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5))),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
            ),
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Create'),
          ),
        ],
      ),
    );
  }

  Widget _fieldChip(String label, VoidCallback onTap) {
    return ActionChip(
      onPressed: _busy ? null : onTap,
      avatar: const Icon(Icons.add, size: 16),
      label: Text(label.replaceFirst('+ ', '')),
      side: BorderSide(color: AppConstants.borderColor(context)),
      backgroundColor: AppConstants.elevatedColor(context),
      labelStyle: TextStyle(
        color: AppConstants.textColor(context),
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _expandableField({
    required String label,
    required Widget child,
    required VoidCallback onRemove,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: AppConstants.textSecondaryColor(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: _busy ? null : onRemove,
                icon: Icon(
                  Icons.close,
                  size: 18,
                  color: AppConstants.textMutedColor(context),
                ),
              ),
            ],
          ),
          child,
        ],
      ),
    );
  }

  Widget _labeled(String label, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppConstants.textSecondaryColor(context),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }

  InputDecoration _decoration(BuildContext context, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: AppConstants.textMutedColor(context)),
      filled: true,
      fillColor: AppConstants.elevatedColor(context),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    );
  }
}

class _CountryDialSheet extends StatefulWidget {
  const _CountryDialSheet({required this.current});

  final CountryDialCode current;

  @override
  State<_CountryDialSheet> createState() => _CountryDialSheetState();
}

class _CountryDialSheetState extends State<_CountryDialSheet> {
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
                hintStyle: TextStyle(
                  color: AppConstants.textMutedColor(context),
                ),
                prefixIcon: Icon(
                  Icons.search,
                  color: AppConstants.textMutedColor(context),
                ),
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
