import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../contacts/saved_contact.dart';
import 'owner_home.dart';

class TappedCardPreviewData {
  const TappedCardPreviewData({
    this.profile,
    this.contact,
    this.handoffUrl = '',
    this.error = '',
  });

  final ProfileData? profile;
  final SavedContact? contact;
  final String handoffUrl;
  final String error;

  bool get canPreview => contact != null && profile != null;
}

ProfileData pendingTappedCardProfile() {
  return ProfileData.fromApi({
    'profile': {
      'name': '',
      'banner': '${AppConstants.baseUrl}/images/background.png',
    },
  });
}

Future<void> showDigitalCardPreview(
  BuildContext context, {
  required ProfileData profile,
  String label = 'Digital business card',
  bool showEdit = false,
  String? errorMessage,
  bool offline = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) {
      return DigitalCardPreviewSheet(
        profile: profile,
        label: label,
        showEdit: showEdit,
        errorMessage: errorMessage,
        offline: offline,
      );
    },
  );
}

Future<TappedCardPreviewData?> showTappedDigitalCardPreview(
  BuildContext context, {
  required Future<TappedCardPreviewData> Function() load,
  Future<void> Function(SavedContact contact)? onUndoLead,
}) {
  return showModalBottomSheet<TappedCardPreviewData>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) {
      return DigitalCardPreviewSheet(
        load: load,
        onUndoLead: onUndoLead,
      );
    },
  );
}

class DigitalCardPreviewSheet extends StatefulWidget {
  const DigitalCardPreviewSheet({
    super.key,
    this.profile,
    this.label = 'Digital business card',
    this.showEdit = false,
    this.errorMessage,
    this.offline = false,
    this.load,
    this.onUndoLead,
  });

  final ProfileData? profile;
  final String label;
  final bool showEdit;
  final String? errorMessage;
  final bool offline;
  final Future<TappedCardPreviewData> Function()? load;
  final Future<void> Function(SavedContact contact)? onUndoLead;

  @override
  State<DigitalCardPreviewSheet> createState() => _DigitalCardPreviewSheetState();
}

class _DigitalCardPreviewSheetState extends State<DigitalCardPreviewSheet> {
  ProfileData? _profile;
  SavedContact? _contact;
  bool _showLeadAlert = false;
  Timer? _leadAlertTimer;

  @override
  void initState() {
    super.initState();
    _profile = widget.profile ?? (widget.load != null ? pendingTappedCardProfile() : null);
    final load = widget.load;
    if (load != null) {
      _runLoad(load);
    }
  }

  Future<void> _runLoad(Future<TappedCardPreviewData> Function() load) async {
    TappedCardPreviewData result;
    try {
      result = await load();
    } catch (err) {
      result = TappedCardPreviewData(error: err.toString());
    }
    if (!mounted) return;
    if (!result.canPreview) {
      Navigator.of(context).pop(result);
      return;
    }
    setState(() {
      _profile = result.profile;
      _contact = result.contact;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showAddedToLeads();
    });
  }

  void _showAddedToLeads() {
    if (_contact == null) return;
    _leadAlertTimer?.cancel();
    setState(() => _showLeadAlert = true);
    _leadAlertTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() => _showLeadAlert = false);
    });
  }

  Future<void> _undoLead() async {
    final contact = _contact;
    _leadAlertTimer?.cancel();
    if (mounted) setState(() => _showLeadAlert = false);
    if (contact == null) return;
    await widget.onUndoLead?.call(contact);
  }

  @override
  void dispose() {
    _leadAlertTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.92;
    final profile = _profile ?? pendingTappedCardProfile();
    final named = profile.safeName.trim().isNotEmpty && profile.name.trim().isNotEmpty;
    final label = named ? profile.safeName : widget.label;
    return SizedBox(
      height: height,
      child: Material(
        color: AppConstants.backgroundColor(context),
        child: Stack(
          children: [
            Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppConstants.borderColor(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: Row(
                    children: [
                      const SizedBox(width: 48),
                      Expanded(
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppConstants.textSecondaryColor(context),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.close,
                          color: AppConstants.textColor(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: OwnerProfileView(
                    profile: profile,
                    errorMessage: widget.errorMessage,
                    offline: widget.offline,
                    showEdit: widget.showEdit,
                    contact: _contact,
                    padding: EdgeInsets.fromLTRB(
                      0,
                      0,
                      0,
                      widget.load != null ? 96 : 32,
                    ),
                  ),
                ),
              ],
            ),
            if (_showLeadAlert)
              Positioned(
                left: 16,
                right: 16,
                bottom: 18,
                child: Material(
                  color: AppConstants.isDark(context)
                      ? const Color(0xFF2A2A2A)
                      : const Color(0xFF111111),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Added to leads',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _undoLead,
                          style: TextButton.styleFrom(
                            foregroundColor: AppConstants.mint,
                          ),
                          child: const Text('Undo'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
