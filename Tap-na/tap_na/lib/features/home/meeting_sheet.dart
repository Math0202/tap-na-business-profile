import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import 'card_api.dart';

Future<void> showMeetingSheet(BuildContext context, ProfileData profile) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => MeetingSheet(profile: profile),
  );
}

class MeetingSheet extends StatefulWidget {
  const MeetingSheet({super.key, required this.profile});

  final ProfileData profile;

  @override
  State<MeetingSheet> createState() => _MeetingSheetState();
}

class _MeetingSheetState extends State<MeetingSheet> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _message = TextEditingController();
  DateTime? _when;
  String? _error;
  bool _submitting = false;
  bool _success = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _message.dispose();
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
                        'Book a meeting',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Request time with $owner',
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
            if (_success)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0x1A10B981),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0x4D10B981)),
                ),
                child: const Text(
                  'Request sent. Check your email to add it to Google Calendar, Outlook, or your calendar — they got one too.',
                  style: TextStyle(color: Color(0xFF6EE7B7), fontSize: 14),
                ),
              )
            else ...[
              _field('Your name', _name),
              _field('Email', _email, keyboard: TextInputType.emailAddress),
              _field('Phone', _phone, keyboard: TextInputType.phone),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _pickDate,
                      child: Text(_when == null
                          ? 'Date'
                          : '${_when!.year}-${_when!.month.toString().padLeft(2, '0')}-${_when!.day.toString().padLeft(2, '0')}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _pickTime,
                      child: Text(_when == null
                          ? 'Time'
                          : '${_when!.hour.toString().padLeft(2, '0')}:${_when!.minute.toString().padLeft(2, '0')}'),
                    ),
                  ),
                ],
              ),
              _field('Message', _message, maxLines: 3),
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
                onPressed: _submitting ? null : _submit,
                child: Text(_submitting ? 'Sending…' : 'Request meeting'),
              ),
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
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        maxLines: maxLines,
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

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _when ?? now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      final time = _when;
      _when = DateTime(
        picked.year,
        picked.month,
        picked.day,
        time?.hour ?? 9,
        time?.minute ?? 0,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when ?? DateTime.now()),
    );
    if (picked == null) return;
    final base = _when ?? DateTime.now();
    setState(() {
      _when = DateTime(base.year, base.month, base.day, picked.hour, picked.minute);
    });
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your name.');
      return;
    }
    if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'A valid email is required so we can send the calendar invite.');
      return;
    }
    final when = _when;
    if (when == null) {
      setState(() => _error = 'Pick a preferred date and time for the calendar invite.');
      return;
    }
    final profileId = widget.profile.profileId;
    if (profileId.isEmpty) {
      setState(() => _error = 'This card is not ready for bookings yet.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await postCardJson('/api/meetings', {
        'profileId': profileId,
        'name': name,
        'email': email,
        'phone': _phone.text.trim(),
        'preferredAt': when.toUtc().toIso8601String(),
        'message': _message.text.trim(),
      });
      if (!mounted) return;
      setState(() {
        _success = true;
        _submitting = false;
      });
      await Future<void>.delayed(const Duration(milliseconds: 1600));
      if (mounted) Navigator.pop(context);
    } on CardRequestException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _submitting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not send meeting request.';
        _submitting = false;
      });
    }
  }
}
