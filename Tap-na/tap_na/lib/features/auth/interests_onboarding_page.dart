import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../events/events_api.dart';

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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final label in _presets)
                FilterChip(
                  label: Text(label),
                  selected: _selected.contains(label),
                  onSelected: (on) {
                    setState(() {
                      if (on) {
                        _selected.add(label);
                      } else {
                        _selected.remove(label);
                      }
                    });
                  },
                ),
            ],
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
            onSubmitted: (_) {
              final label = _custom.text.trim();
              if (label.isEmpty) return;
              setState(() {
                _selected.add(label);
                _custom.clear();
              });
            },
          ),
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
}
