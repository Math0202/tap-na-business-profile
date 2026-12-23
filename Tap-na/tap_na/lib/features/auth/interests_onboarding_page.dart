import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../events/event_models.dart';
import '../events/events_api.dart';
import '../events/interest_picker.dart';

class InterestsOnboardingPage extends StatefulWidget {
  const InterestsOnboardingPage({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<InterestsOnboardingPage> createState() =>
      _InterestsOnboardingPageState();
}

class _InterestsOnboardingPageState extends State<InterestsOnboardingPage> {
  final _api = EventsApi();
  final _custom = TextEditingController();
  List<String> _presets = const [];
  List<InterestCategory> _categories = const [];
  final Set<String> _selected = {};
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await _api.interests();
      if (!mounted) return;
      setState(() {
        _presets = data.presets;
        _categories = data.categories;
        for (final row in data.interests) {
          final label = '${row['label'] ?? ''}'.trim();
          if (label.isNotEmpty) _selected.add(label);
        }
      });
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = err.toString());
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _api.saveInterests([
        for (final label in _selected)
          {
            'label': label,
            'source': _presets.contains(label) ? 'preset' : 'custom',
          },
      ]);
      widget.onDone();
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
        title: const Text('Interests'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'These personalize the app, including event matchmaking.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 16),
          InterestPicker(
            categories: _categories,
            selected: _selected,
            onToggle: (label, on) {
              setState(() {
                if (on) {
                  _selected.add(label);
                } else {
                  _selected.remove(label);
                }
              });
            },
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _custom,
            style: TextStyle(color: text),
            decoration: InputDecoration(
              labelText: 'Add your own',
              filled: true,
              fillColor: AppConstants.elevatedColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: AppConstants.borderColor(context),
                ),
              ),
            ),
            onSubmitted: (_) => _addCustom(),
          ),
          TextButton(onPressed: _addCustom, child: const Text('Add interest')),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: muted)),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Continue'),
            ),
          ),
        ],
      ),
    );
  }

  void _addCustom() {
    final label = _custom.text.trim();
    if (label.isEmpty) return;
    setState(() {
      _selected.add(label);
      _custom.clear();
    });
  }
}
