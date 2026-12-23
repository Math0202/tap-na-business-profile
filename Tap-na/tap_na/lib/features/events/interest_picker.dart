import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_models.dart';

class InterestPicker extends StatefulWidget {
  const InterestPicker({
    super.key,
    required this.categories,
    required this.selected,
    required this.onToggle,
    required this.onAdd,
  });

  final List<InterestCategory> categories;
  final Set<String> selected;
  final void Function(String label, bool selected) onToggle;
  final void Function(String label) onAdd;

  @override
  State<InterestPicker> createState() => _InterestPickerState();
}

class _InterestPickerState extends State<InterestPicker> {
  static const _previewCount = 10;
  final _search = TextEditingController();
  final Set<String> _expanded = {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<InterestCategory> get _visibleCategories => widget.categories
      .where(
        (category) =>
            category.id != 'cat_intent' &&
            category.label.toLowerCase() != 'looking for',
      )
      .toList();

  Set<String> get _catalogLabels => {
    for (final category in _visibleCategories)
      for (final label in category.items) label.toLowerCase(),
  };

  String get _query => _search.text.trim();

  bool get _exactMatch {
    final query = _query.toLowerCase();
    if (query.isEmpty) return false;
    if (widget.selected.any((label) => label.toLowerCase() == query)) {
      return true;
    }
    return _catalogLabels.contains(query);
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    final query = _query.toLowerCase();
    final categories = _visibleCategories
        .map((category) {
          final items = query.isEmpty
              ? category.items
              : category.items
                    .where((label) => label.toLowerCase().contains(query))
                    .toList();
          return InterestCategory(
            id: category.id,
            label: category.label,
            hint: category.hint,
            items: items,
          );
        })
        .where((category) => category.items.isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _search,
          style: TextStyle(color: text, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Search or add an interest',
            isDense: true,
            filled: true,
            fillColor: AppConstants.elevatedColor(context),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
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
          onSubmitted: (_) {
            if (_query.isNotEmpty && !_exactMatch) _addQuery();
          },
        ),
        if (_query.isNotEmpty && !_exactMatch) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _addQuery,
              child: Text('Add “$_query”'),
            ),
          ),
        ],
        const SizedBox(height: 10),
        _selectedBar(text, muted),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              for (final category in categories)
                ..._category(category, query, text, muted),
            ],
          ),
        ),
      ],
    );
  }

  Widget _selectedBar(Color text, Color muted) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: AppConstants.cardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppConstants.borderColor(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Selected interests',
            style: TextStyle(
              color: text,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 6),
          if (widget.selected.isEmpty)
            Text(
              'Tap interests below to add them here.',
              style: TextStyle(color: muted, fontSize: 12),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 88),
              child: SingleChildScrollView(
                child: _selectedChips(widget.selected.toList()),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _category(
    InterestCategory category,
    String query,
    Color text,
    Color muted,
  ) {
    final expanded = _expanded.contains(category.id);
    final items = _shownItems(category, query, expanded);
    final canExpand = query.isEmpty && category.items.length > _previewCount;
    return [
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: Text(
              category.label,
              style: TextStyle(
                color: text,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
          if (canExpand)
            TextButton(
              onPressed: () {
                setState(() {
                  if (expanded) {
                    _expanded.remove(category.id);
                  } else {
                    _expanded.add(category.id);
                  }
                });
              },
              child: Text(expanded ? 'Show less' : 'View all'),
            ),
        ],
      ),
      if (category.hint.isNotEmpty)
        Text(category.hint, style: TextStyle(color: muted, fontSize: 12)),
      const SizedBox(height: 6),
      _chips(items),
    ];
  }

  List<String> _shownItems(
    InterestCategory category,
    String query,
    bool expanded,
  ) {
    if (query.isNotEmpty ||
        expanded ||
        category.items.length <= _previewCount) {
      return category.items;
    }
    final preview = category.items.take(_previewCount).toList();
    for (final label in category.items) {
      if (widget.selected.contains(label) && !preview.contains(label)) {
        preview.add(label);
      }
    }
    return preview;
  }

  Widget _selectedChips(List<String> items) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final label in items)
          InputChip(
            label: Text(label),
            selected: true,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            labelPadding: const EdgeInsets.only(left: 4, right: 0),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
            labelStyle: const TextStyle(fontSize: 12),
            deleteIcon: const Icon(Icons.close, size: 14),
            onDeleted: () => widget.onToggle(label, false),
          ),
      ],
    );
  }

  Widget _chips(List<String> items) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final label in items)
          FilterChip(
            label: Text(label),
            selected: widget.selected.contains(label),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
            labelStyle: const TextStyle(fontSize: 12),
            onSelected: (on) => widget.onToggle(label, on),
          ),
      ],
    );
  }

  void _addQuery() {
    final label = _query;
    if (label.isEmpty) return;
    widget.onAdd(label);
    _search.clear();
    setState(() {});
  }
}
