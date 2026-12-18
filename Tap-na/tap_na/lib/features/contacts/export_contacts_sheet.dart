import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_constants.dart';
import 'saved_contact.dart';

class ExportablePerson {
  const ExportablePerson({
    required this.name,
    this.company = '',
    this.title = '',
    this.email = '',
    this.phone = '',
    this.note = '',
  });

  final String name;
  final String company;
  final String title;
  final String email;
  final String phone;
  final String note;

  factory ExportablePerson.fromContact(SavedContact c) => ExportablePerson(
        name: c.displayName,
        company: c.company,
        title: c.title,
        email: c.email,
        phone: c.phone,
        note: c.note.isNotEmpty ? c.note : c.about,
      );
}

Future<void> showExportContactsSheet({
  required BuildContext context,
  required List<ExportablePerson> people,
  String fileStem = 'contacts-export',
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppConstants.backgroundColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) {
      final text = AppConstants.textColor(sheetContext);
      final muted = AppConstants.textSecondaryColor(sheetContext);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  'Export (${people.length})',
                  style: TextStyle(
                    color: text,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              ListTile(
                leading: Icon(Icons.hub_outlined, color: text),
                title: Text('Export to CRM', style: TextStyle(color: text)),
                subtitle: Text(
                  'HubSpot / Salesforce (demo)',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _handleEmptyOr(
                    context,
                    people,
                    () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Queued ${people.length} contact${people.length == 1 ? '' : 's'} for CRM sync',
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
              ListTile(
                leading: Icon(Icons.table_chart_outlined, color: text),
                title: Text('Export CSV file', style: TextStyle(color: text)),
                subtitle: Text(
                  'Share a spreadsheet-friendly file',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _handleEmptyOrAsync(context, people, () async {
                    final csv = _toCsv(people);
                    final file = await _writeTemp('$fileStem.csv', csv);
                    await SharePlus.instance.share(
                      ShareParams(
                        files: [XFile(file.path, mimeType: 'text/csv')],
                        subject: 'Contacts export',
                      ),
                    );
                  });
                },
              ),
              ListTile(
                leading: Icon(Icons.contact_page_outlined, color: text),
                title: Text('Export vCard (.vcf)', style: TextStyle(color: text)),
                subtitle: Text(
                  'Import into address books',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _handleEmptyOrAsync(context, people, () async {
                    final vcf = _toVCard(people);
                    final file = await _writeTemp('$fileStem.vcf', vcf);
                    await SharePlus.instance.share(
                      ShareParams(
                        files: [
                          XFile(file.path, mimeType: 'text/vcard'),
                        ],
                        subject: 'vCard export',
                      ),
                    );
                  });
                },
              ),
              ListTile(
                leading: Icon(Icons.copy_all_outlined, color: text),
                title: Text('Copy to clipboard', style: TextStyle(color: text)),
                subtitle: Text(
                  'Tab-separated summary',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _handleEmptyOrAsync(context, people, () async {
                    await Clipboard.setData(
                      ClipboardData(text: _toTsv(people)),
                    );
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied to clipboard')),
                    );
                  });
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

void _handleEmptyOr(
  BuildContext context,
  List<ExportablePerson> people,
  VoidCallback action,
) {
  if (people.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Nothing to export')),
    );
    return;
  }
  action();
}

Future<void> _handleEmptyOrAsync(
  BuildContext context,
  List<ExportablePerson> people,
  Future<void> Function() action,
) async {
  if (people.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Nothing to export')),
    );
    return;
  }
  try {
    await action();
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Export failed: $e')),
    );
  }
}

Future<File> _writeTemp(String name, String contents) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$name');
  await file.writeAsString(contents);
  return file;
}

String _csvEscape(String value) {
  final needsQuotes =
      value.contains(',') || value.contains('"') || value.contains('\n');
  final escaped = value.replaceAll('"', '""');
  return needsQuotes ? '"$escaped"' : escaped;
}

String _toCsv(List<ExportablePerson> people) {
  final buf = StringBuffer('Name,Company,Title,Email,Phone,Note\n');
  for (final p in people) {
    buf.writeln(
      [
        p.name,
        p.company,
        p.title,
        p.email,
        p.phone,
        p.note,
      ].map(_csvEscape).join(','),
    );
  }
  return buf.toString();
}

String _toTsv(List<ExportablePerson> people) {
  final buf = StringBuffer('Name\tCompany\tTitle\tEmail\tPhone\tNote\n');
  for (final p in people) {
    buf.writeln(
      [
        p.name,
        p.company,
        p.title,
        p.email,
        p.phone,
        p.note,
      ].join('\t'),
    );
  }
  return buf.toString();
}

String _toVCard(List<ExportablePerson> people) {
  final buf = StringBuffer();
  for (final p in people) {
    buf.writeln('BEGIN:VCARD');
    buf.writeln('VERSION:3.0');
    buf.writeln('FN:${p.name}');
    if (p.company.isNotEmpty) buf.writeln('ORG:${p.company}');
    if (p.title.isNotEmpty) buf.writeln('TITLE:${p.title}');
    if (p.email.isNotEmpty) buf.writeln('EMAIL:${p.email}');
    if (p.phone.isNotEmpty) buf.writeln('TEL:${p.phone}');
    if (p.note.isNotEmpty) buf.writeln('NOTE:${p.note}');
    buf.writeln('END:VCARD');
  }
  return buf.toString();
}
