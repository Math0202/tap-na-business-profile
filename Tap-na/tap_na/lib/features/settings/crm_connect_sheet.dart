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
                ListTile(
                  title: Text(provider.label, style: TextStyle(color: text)),
                  subtitle: _pref.provider == provider.id
                      ? Text('Connected', style: TextStyle(color: muted))
                      : null,
                  trailing: _busyId == provider.id
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.chevron_right, color: muted),
                  onTap: _busyId == null ? () => _connect(provider) : null,
                ),
              ListTile(
                title: Text(
                  'Request custom or other CRM',
                  style: TextStyle(color: text),
                ),
                trailing: _busyId == 'other'
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.chevron_right, color: muted),
                onTap: _busyId == null ? _requestOther : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
