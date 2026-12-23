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
    if (_selected.isEmpty) {
      setState(() => _error = 'Choose at least one interest to continue.');
      return;
    }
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

  void _toggle(String label, bool on) {
    setState(() {
      if (on) {
        _selected.add(label);
      } else {
        _selected.remove(label);
      }
    });
  }

  void _add(String label) {
    final value = label.trim();
    if (value.isEmpty) return;
    setState(() => _selected.add(value));
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppConstants.textSecondaryColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: AppConstants.textColor(context),
        automaticallyImplyLeading: false,
        title: const _OnboardingProgress(),
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: InterestPicker(
                categories: _categories,
                selected: _selected,
                onToggle: _toggle,
                onAdd: _add,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: muted)),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Saving…' : 'Continue'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingProgress extends StatelessWidget {
  const _OnboardingProgress();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 6,
      decoration: BoxDecoration(
        color: AppConstants.textColor(context),
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}
