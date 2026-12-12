import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_constants.dart';
import 'contact_store.dart';
import 'enrichment_review_page.dart';

class AddContactPage extends StatefulWidget {
  const AddContactPage({super.key});

  @override
  State<AddContactPage> createState() => _AddContactPageState();
}

class _AddContactPageState extends State<AddContactPage> {
  final _name = TextEditingController();
  final _title = TextEditingController();
  final _company = TextEditingController();
  final _phoneLocal = TextEditingController();
  final _email = TextEditingController();
  final _about = TextEditingController();
  final _location = TextEditingController();
  final _note = TextEditingController();
  String _dialCode = '+264';
  bool _busy = false;
  String? _error;

  static const _dialCodes = ['+264', '+27', '+267', '+260', '+244', '+1', '+44'];

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _company.dispose();
    _phoneLocal.dispose();
    _email.dispose();
    _about.dispose();
    _location.dispose();
    _note.dispose();
    super.dispose();
  }

  String get _fullPhone {
    final local = _phoneLocal.text.trim().replaceAll(RegExp(r'^0+'), '');
    return '$_dialCode$local';
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final company = _company.text.trim();
    final phone = _fullPhone;
    final email = _email.text.trim();
    final title = _title.text.trim();
    final about = _about.text.trim();
    final location = _location.text.trim();
    final note = _note.text.trim();
    if (name.isEmpty || company.isEmpty || _phoneLocal.text.trim().isEmpty) {
      setState(() => _error = 'Full name, company, and phone are required.');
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
        note: note,
        country: _dialCode == '+264' ? 'NA' : 'XX',
        enrichmentStatus: 'enriching',
      );
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => EnrichmentReviewPage(contactId: contact.id),
        ),
      );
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
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text(
            'We’ll look up a richer profile from the web. You confirm what to keep.',
            style: TextStyle(color: AppConstants.textSecondaryColor(context)),
          ),
          const SizedBox(height: 16),
          _labeled(
            'Full name',
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: text),
              decoration: _decoration(context, 'Jane Doe'),
            ),
          ),
          _labeled(
            'Position',
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: text),
              decoration: _decoration(context, 'Audit Partner'),
            ),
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
          _labeled(
            'Phone',
            Row(
              children: [
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _dialCode,
                    dropdownColor: AppConstants.cardColor(context),
                    style: TextStyle(color: text, fontWeight: FontWeight.w600),
                    items: [
                      for (final code in _dialCodes)
                        DropdownMenuItem(value: code, child: Text(code)),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) {
                            if (value == null) return;
                            setState(() => _dialCode = value);
                          },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _phoneLocal,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: TextStyle(color: text),
                    decoration: _decoration(context, '81 234 5678'),
                  ),
                ),
              ],
            ),
          ),
          _labeled(
            'Email (optional)',
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              style: TextStyle(color: text),
              decoration: _decoration(context, 'name@company.com'),
            ),
          ),
          _labeled(
            'About (optional, max 160)',
            TextField(
              controller: _about,
              maxLength: 160,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              style: TextStyle(color: text),
              decoration: _decoration(context, 'Short bio'),
            ),
          ),
          _labeled(
            'Location (optional)',
            TextField(
              controller: _location,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: text),
              decoration: _decoration(context, 'Windhoek, Namibia'),
            ),
          ),
          _labeled(
            'Private note (optional)',
            TextField(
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
                : const Text('Create & enrich'),
          ),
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
