import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_models.dart';

class InterestPicker extends StatefulWidget {
  const InterestPicker({
    super.key,
    required this.categories,
    required this.selected,
    required this.onToggle,
  });

  final List<InterestCategory> categories;
  final Set<String> selected;
  final void Function(String label, bool selected) onToggle;

  @override
  State<InterestPicker> createState() => _InterestPickerState();
}

class _InterestPickerState extends State<InterestPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Set<String> get _catalogLabels => {
    for (final category in widget.categories) ...category.items,
  };

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    final query = _search.text.trim().toLowerCase();
    final catalog = _catalogLabels;
    final extras = widget.selected
        .where((label) => !catalog.contains(label))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _search,
          style: TextStyle(color: text),
          decoration: InputDecoration(
            labelText: 'Search interests',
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
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Text(
          '${widget.selected.length} selected',
          style: TextStyle(color: muted, fontSize: 13),
        ),
        if (extras.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Your interests',
            style: TextStyle(color: text, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          _chips(extras),
        ],
        for (final category in widget.categories) ...[
          ..._category(category, query, text, muted),
        ],
      ],
    );
  }

  List<Widget> _category(
    InterestCategory category,
    String query,
    Color text,
    Color muted,
  ) {
    final items = query.isEmpty
        ? category.items
        : category.items
              .where((label) => label.toLowerCase().contains(query))
              .toList();
    if (items.isEmpty) return const [];
    return [
      const SizedBox(height: 18),
      Text(
        category.label,
        style: TextStyle(color: text, fontWeight: FontWeight.w700),
      ),
      if (category.hint.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(category.hint, style: TextStyle(color: muted, fontSize: 13)),
      ],
      const SizedBox(height: 8),
      _chips(items),
    ];
  }

  Widget _chips(List<String> items) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final label in items)
          FilterChip(
            label: Text(label),
            selected: widget.selected.contains(label),
            onSelected: (on) => widget.onToggle(label, on),
          ),
      ],
    );
  }
}
