import 'package:flutter/material.dart';

import 'contact_detail_page.dart';

/// Thin redirect — enrichment review now lives on [ContactDetailPage] edit form.
class EnrichmentReviewPage extends StatefulWidget {
  const EnrichmentReviewPage({super.key, required this.contactId});

  final String contactId;

  @override
  State<EnrichmentReviewPage> createState() => _EnrichmentReviewPageState();
}

class _EnrichmentReviewPageState extends State<EnrichmentReviewPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ContactDetailPage(
            contactId: widget.contactId,
            startInReview: true,
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
