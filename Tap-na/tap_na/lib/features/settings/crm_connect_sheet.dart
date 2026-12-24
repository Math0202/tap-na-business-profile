import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/crm_providers.dart';
import '../../core/services/account_api.dart';

Future<void> showCrmConnectSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => const CrmConnectSheet(),
  );
}

class CrmConnectSheet extends StatefulWidget {
  const CrmConnectSheet({super.key});

  @override
  State<CrmConnectSheet> createState() => _CrmConnectSheetState();
}

class _CrmConnectSheetState extends State<CrmConnectSheet> {
  final _api = AccountApi();
  CrmPreference _pref = const CrmPreference();
  bool _loading = true;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final pref = await _api.fetchCrm();
      if (!mounted) return;
      setState(() {
        _pref = pref;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _connect(CrmProvider provider) async {
    setState(() => _busyId = provider.id);
    final error = await _api.saveCrm(provider: provider.id);
    if (!mounted) return;
    setState(() => _busyId = null);
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    setState(() {
      _pref = CrmPreference(usesCrm: true, provider: provider.id);
    });
    await launchUrl(
      Uri.parse(provider.url),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _requestOther() async {
    final name = TextEditingController();
    final notes = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Request another CRM'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'CRM name',
                  hintText: 'Custom or other CRM',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Notes',
                  hintText: 'How should Tap Na connect?',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Send request'),
            ),
          ],
        );
      },
    );
    final crmName = name.text.trim();
    final crmNotes = notes.text.trim();
    name.dispose();
    notes.dispose();
    if (submitted != true || !mounted) return;
    if (crmName.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter the CRM name')),
      );
      return;
    }
    setState(() => _busyId = 'other');
    final error = await _api.requestCustomCrm(crmName: crmName, notes: crmNotes);
    if (!mounted) return;
    setState(() => _busyId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error ?? 'Request sent. We will follow up about $crmName.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'Connect to CRM',
                style: TextStyle(
                  color: text,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Choose the CRM your team already uses.',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              for (final provider in crmProviders)
                _CrmRow(
                  logo: Image.asset(
                    provider.logoAsset,
                    width: 42,
                    height: 42,
                    fit: BoxFit.contain,
                  ),
                  title: provider.label,
                  subtitle: _pref.provider == provider.id ? 'Connected' : null,
                  actionLabel: 'Connect',
                  busy: _busyId == provider.id,
                  enabled: _busyId == null,
                  titleColor: text,
                  mutedColor: muted,
                  onPressed: () => _connect(provider),
                ),
              _CrmRow(
                logo: Image.asset(
                  'public/crm/crm-other.png',
                  width: 42,
                  height: 42,
                  fit: BoxFit.contain,
                ),
                title: 'Request custom or other CRM',
                actionLabel: 'Connect',
                busy: _busyId == 'other',
                enabled: _busyId == null,
                titleColor: text,
                mutedColor: muted,
                onPressed: _requestOther,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CrmRow extends StatelessWidget {
  const _CrmRow({
    required this.logo,
    required this.title,
    required this.actionLabel,
    required this.busy,
    required this.enabled,
    required this.titleColor,
    required this.mutedColor,
    required this.onPressed,
    this.subtitle,
  });

  final Widget logo;
  final String title;
  final String? subtitle;
  final String actionLabel;
  final bool busy;
  final bool enabled;
  final Color titleColor;
  final Color mutedColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: ColoredBox(
              color: Colors.white,
              child: SizedBox(width: 42, height: 42, child: logo),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: titleColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle != null)
                  Text(subtitle!, style: TextStyle(color: mutedColor, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppConstants.mint,
              foregroundColor: Colors.black,
              minimumSize: const Size(92, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: const StadiumBorder(),
            ),
            onPressed: enabled ? onPressed : null,
            child: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : Text(actionLabel),
          ),
        ],
      ),
    );
  }
}
