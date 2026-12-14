import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../../core/services/session_service.dart';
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

  BusinessCardFace? get _selectedFace {
    final faces = _faces;
    if (faces.isEmpty) return null;
    final i = _index.clamp(0, faces.length - 1);
    return faces[i];
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.78);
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

  Future<void> _editProfile() async {
    final profile = widget.profile;
    final token = await SessionService().accessToken;
    final uri = Uri.parse(profile.ownerHomeUrl).replace(
      queryParameters: {
        if (token != null && token.isNotEmpty) 'appToken': token,
      },
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _addNewCard() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Link another NFC card to this account to add it to your stack.',
        ),
      ),
    );
  }

  void _addToWallet() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Add to wallet is coming soon.')),
    );
  }

  void _duplicateCard() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Duplicate card is coming soon.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final faces = _faces;
    final message = widget.errorMessage;
    final text = AppConstants.textColor(context);
    final selected = _selectedFace;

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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Row(
                children: [
                  Expanded(
                    child: _CardActionButton(
                      label: 'Preview',
                      onPressed: selected == null
                          ? null
                          : () => _openPreview(selected),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CardActionButton(
                      label: 'Add new',
                      onPressed: _addNewCard,
                    ),
                  ),
                ],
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
                        if (faces.length == 1) ...[
                          Transform.translate(
                            offset: const Offset(0, 22),
                            child: Transform.scale(
                              scale: 0.9,
                              child: Opacity(
                                opacity: 0.3,
                                child: IgnorePointer(
                                  child: DigitalBusinessCard(
                                    profile: widget.profile,
                                    face: faces.first,
                                    elevated: false,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Transform.translate(
                            offset: const Offset(0, 11),
                            child: Transform.scale(
                              scale: 0.95,
                              child: Opacity(
                                opacity: 0.5,
                                child: IgnorePointer(
                                  child: DigitalBusinessCard(
                                    profile: widget.profile,
                                    face: faces.first,
                                    elevated: false,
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
                            final isSelected = i == _index;
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 20,
                              ),
                              child: AnimatedScale(
                                scale: isSelected ? 1 : 0.94,
                                duration: const Duration(milliseconds: 200),
                                child: Align(
                                  alignment: Alignment.center,
                                  child: DigitalBusinessCard(
                                    profile: widget.profile,
                                    face: face,
                                    onAddToWallet: _addToWallet,
                                    onDuplicate: _duplicateCard,
                                    onEdit: _editProfile,
                                  ),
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

class _CardActionButton extends StatelessWidget {
  const _CardActionButton({required this.label, this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final muted = AppConstants.textMutedColor(context);
    final text = AppConstants.textColor(context);
    final border = AppConstants.borderColor(context);

    return SizedBox(
      height: 34,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          disabledForegroundColor: muted,
          side: BorderSide(color: border),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
