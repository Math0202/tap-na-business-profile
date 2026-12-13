import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import 'digital_business_card.dart';
import 'owner_home.dart';

class CardsPage extends StatefulWidget {
  const CardsPage({
    super.key,
    required this.profile,
    this.errorMessage,
    this.offline = false,
  });

  final ProfileData profile;
  final String? errorMessage;
  final bool offline;

  @override
  State<CardsPage> createState() => _CardsPageState();
}

class _CardsPageState extends State<CardsPage> {
  late final PageController _pageController;
  int _index = 0;

  List<BusinessCardFace> get _faces => widget.profile.businessCardFaces;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.92);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openPreview(BusinessCardFace face) async {
    final profile = widget.profile;
    final previewUrl = face.publicUrl.trim().isNotEmpty
        ? face.publicUrl
        : profile.publicProfileUrl;
    final previewProfile = profile.copyWith(publicProfileUrl: previewUrl);

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppConstants.backgroundColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final height = MediaQuery.sizeOf(context).height * 0.92;
        return SizedBox(
          height: height,
          child: Column(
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
                        face.label,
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
                  profile: previewProfile,
                  errorMessage: widget.errorMessage,
                  offline: widget.offline,
                  padding: const EdgeInsets.fromLTRB(0, 0, 0, 32),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final faces = _faces;
    final message = widget.errorMessage;
    final text = AppConstants.textColor(context);

    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.offline || (message != null && message.isNotEmpty))
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Text(
                  message ?? 'Offline — view only',
                  style: const TextStyle(
                    color: Color(0xFFFCD34D),
                    fontSize: 13,
                  ),
                ),
              ),
            Expanded(
              child: faces.isEmpty
                  ? Center(
                      child: Text(
                        'No cards yet',
                        style: TextStyle(color: text),
                      ),
                    )
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        // Decorative underlays so a single card still feels stacked.
                        if (faces.length == 1) ...[
                          Transform.translate(
                            offset: const Offset(0, 28),
                            child: Transform.scale(
                              scale: 0.92,
                              child: Opacity(
                                opacity: 0.35,
                                child: IgnorePointer(
                                  child: DigitalBusinessCard(
                                    profile: widget.profile,
                                    face: faces.first,
                                    elevated: false,
                                    onPreview: () {},
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Transform.translate(
                            offset: const Offset(0, 14),
                            child: Transform.scale(
                              scale: 0.96,
                              child: Opacity(
                                opacity: 0.55,
                                child: IgnorePointer(
                                  child: DigitalBusinessCard(
                                    profile: widget.profile,
                                    face: faces.first,
                                    elevated: false,
                                    onPreview: () {},
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                        PageView.builder(
                          controller: _pageController,
                          itemCount: faces.length,
                          onPageChanged: (i) => setState(() => _index = i),
                          itemBuilder: (context, i) {
                            final face = faces[i];
                            final selected = i == _index;
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 28,
                              ),
                              child: AnimatedScale(
                                scale: selected ? 1 : 0.94,
                                duration: const Duration(milliseconds: 200),
                                child: DigitalBusinessCard(
                                  profile: widget.profile,
                                  face: face,
                                  onPreview: () => _openPreview(face),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
            ),
            if (faces.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < faces.length; i++)
                      Container(
                        width: i == _index ? 16 : 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: i == _index
                              ? text
                              : AppConstants.textMutedColor(context),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
