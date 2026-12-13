import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import 'card_api.dart';

Future<void> showConnectSheet(
  BuildContext context, {
  required ProfileData profile,
  required String ownerPhone,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => ConnectSheet(profile: profile, ownerPhone: ownerPhone),
  );
}

class ConnectSheet extends StatefulWidget {
  const ConnectSheet({
    super.key,
    required this.profile,
    required this.ownerPhone,
  });

  final ProfileData profile;
  final String ownerPhone;

  @override
  State<ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<ConnectSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _company = TextEditingController();
  String? _error;
  String? _connectionId;
  bool _chooseChannel = false;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _company.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final owner = widget.profile.safeName;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Connect',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Share your details with $owner',
                        style: const TextStyle(
                          color: AppConstants.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ],
            ),
            if (!_chooseChannel) ...[
              _field('Name', _name),
              _field('Phone number', _phone, keyboard: TextInputType.phone),
              _field('Email', _email, keyboard: TextInputType.emailAddress),
              _field('Company name', _company),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Color(0xFFF87171))),
              ],
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                onPressed: _saving ? null : _continue,
                child: Text(_saving ? 'Saving…' : 'Share my details'),
              ),
            ] else ...[
              Text(
                'Choose how to send your details to $owner.',
                style: const TextStyle(color: Color(0xFFD4D4D8), fontSize: 14),
              ),
              const SizedBox(height: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => _share('whatsapp'),
                child: const Text('Share via WhatsApp'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: AppConstants.border),
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                onPressed: () => _share('sms'),
                child: const Text('Share via SMS'),
              ),
              TextButton(
                onPressed: () => setState(() => _chooseChannel = false),
                child: const Text('Back'),
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: Color(0xFFF87171))),
            ],
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    TextInputType? keyboard,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: AppConstants.textSecondary),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppConstants.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.white),
          ),
        ),
      ),
    );
  }

  Future<void> _continue() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your name.');
      return;
    }
    if (widget.ownerPhone.trim().isEmpty) {
      setState(() => _error = 'This profile has no phone number to share with yet.');
      return;
    }
    final profileId = widget.profile.profileId;
    if (profileId.isEmpty) {
      setState(() => _error = 'This card is not ready to connect yet.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final json = await postCardJson('/api/connections', {
        'profileId': profileId,
        'name': name,
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'company': _company.text.trim(),
      });
      final connection = json['connection'];
      final id = connection is Map ? connection['id']?.toString() : null;
      if (!mounted) return;
      setState(() {
        _connectionId = id;
        _chooseChannel = true;
        _saving = false;
      });
    } on CardRequestException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _saving = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not save your details.';
        _saving = false;
      });
    }
  }

  Future<void> _share(String channel) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() {
        _error = 'Please enter your name.';
        _chooseChannel = false;
      });
      return;
    }
    final digits = widget.ownerPhone.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      setState(() => _error = 'Could not open share — check the profile phone number.');
      return;
    }

    final message = _message(name);
    final href = channel == 'whatsapp'
        ? 'https://wa.me/$digits?text=${Uri.encodeComponent(message)}'
        : 'sms:$digits?body=${Uri.encodeComponent(message)}';

    final connectionId = _connectionId;
    final profileId = widget.profile.profileId;
    if (connectionId != null && connectionId.isNotEmpty && profileId.isNotEmpty) {
      try {
        await postCardJson('/api/connections', {
          'profileId': profileId,
          'connectionId': connectionId,
          'shareChannel': channel,
        });
      } catch (_) {}
    }

    final opened = await launchUrl(
      Uri.parse(href),
      mode: LaunchMode.externalApplication,
    );
    if (!mounted) return;
    if (!opened) {
      setState(() => _error = 'Could not open share — check the profile phone number.');
      return;
    }
    Navigator.pop(context);
  }

  String _message(String guestName) {
    final first = widget.profile.safeName.trim().split(RegExp(r'\s+')).first;
    final lines = <String>[
      "Hi${first.isEmpty ? '' : ' $first'}, I'd like to connect.",
      '',
      'Name: $guestName',
    ];
    final phone = _phone.text.trim();
    final email = _email.text.trim();
    final company = _company.text.trim();
    if (phone.isNotEmpty) lines.add('Phone: $phone');
    if (email.isNotEmpty) lines.add('Email: $email');
    if (company.isNotEmpty) lines.add('Company: $company');
    return lines.join('\n');
  }
}
