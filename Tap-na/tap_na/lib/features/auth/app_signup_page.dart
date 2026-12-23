import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../events/event_models.dart';
import '../events/events_api.dart';
import '../events/interest_picker.dart';

class AppSignupPage extends StatefulWidget {
  const AppSignupPage({super.key, required this.onSignedUp});

  final Future<void> Function(String token) onSignedUp;

  @override
  State<AppSignupPage> createState() => _AppSignupPageState();
}

class _AppSignupPageState extends State<AppSignupPage> {
  final _api = EventsApi();
  int _step = 1;
  String? _error;
  bool _saving = false;
  final _name = TextEditingController();
  final _role = TextEditingController();
  final _company = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _banner = TextEditingController();
  final _avatar = TextEditingController();
  final _website = TextEditingController();
  final _linkedin = TextEditingController();
  final _address = TextEditingController();
  final Set<String> _interests = {};
  List<InterestCategory> _categories = const [];

  Set<String> get _presets => {
    for (final category in _categories) ...category.items,
  };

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
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    _banner.dispose();
    _avatar.dispose();
    _website.dispose();
    _linkedin.dispose();
    _address.dispose();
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

  Future<void> _finish() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final token = await _api.signup({
        'name': _name.text.trim(),
        'role': _role.text.trim(),
        'company': _company.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'password': _password.text,
        'banner': _banner.text.trim(),
        'avatar': _avatar.text.trim(),
        'website': _website.text.trim(),
        'linkedin': _linkedin.text.trim(),
        'address': _address.text.trim(),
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
        title: Text('App signup · page $_step of 3'),
      ),
      body: _step == 3
          ? Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Interests',
                    style: TextStyle(color: text, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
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
                  if (_error != null)
                    Text(_error!, style: TextStyle(color: muted)),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setState(() => _step = 2),
                        child: const Text('Back'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _saving ? null : _finish,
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
                Text(
                  'This creates an app profile. NFC card claiming on tapnam.com is unchanged.',
                  style: TextStyle(color: muted),
                ),
                const SizedBox(height: 16),
                if (_step == 1) ...[
                  _field(_name, 'Name'),
                  _field(_role, 'Role'),
                  _field(_company, 'Company'),
                  _field(_phone, 'Phone'),
                  _field(_email, 'Email'),
                  _field(_password, 'Password', obscure: true),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => setState(() => _step = 2),
                      child: const Text('Continue'),
                    ),
                  ),
                ] else ...[
                  _field(_banner, 'Banner URL'),
                  _field(_avatar, 'Profile picture URL'),
                  _field(_website, 'Website'),
                  _field(_linkedin, 'LinkedIn'),
                  _field(_address, 'Physical address'),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setState(() => _step = 1),
                        child: const Text('Back'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => setState(() => _step = 3),
                        child: const Text('Continue'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool obscure = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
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
      ),
    );
  }
}
