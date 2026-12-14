import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../../core/services/local_card_faces_store.dart';
import '../../core/services/wallet_card_service.dart';
import 'digital_business_card.dart';
import 'edit_profile_page.dart';
import 'owner_home.dart';
import 'share_card_sheet.dart';

class CardsPage extends StatefulWidget {
  const CardsPage({
    super.key,
    required this.profile,
    this.errorMessage,
    this.offline = false,
    this.onProfileUpdated,
  });

  final ProfileData profile;
  final String? errorMessage;
  final bool offline;
  final ValueChanged<ProfileData>? onProfileUpdated;

  @override
  State<CardsPage> createState() => _CardsPageState();
}

class _CardsPageState extends State<CardsPage> {
  late final PageController _pageController;
  int _index = 0;
  List<BusinessCardFace> _localFaces = const [];
  bool _localsLoaded = false;

  String get _profileKey =>
      widget.profile.profileId.isEmpty ? 'me' : widget.profile.profileId;

  List<BusinessCardFace> get _faces {
    final linked = BusinessCardFace.facesFor(widget.profile);
    final linkedIds = linked.map((f) => f.id).toSet();
    final extras = _localFaces.where((f) => !linkedIds.contains(f.id)).toList();
    return BusinessCardFace.numberLabels([...linked, ...extras]);
  }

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
    _loadLocalFaces();
  }

  @override
  void didUpdateWidget(covariant CardsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.profileId != widget.profile.profileId) {
      _loadLocalFaces();
    }
  }

  Future<void> _loadLocalFaces() async {
    final loaded = await LocalCardFacesStore.instance.load(_profileKey);
    if (!mounted) return;
    setState(() {
      _localFaces = loaded;
      _localsLoaded = true;
      final max = _faces.length;
      if (max > 0 && _index >= max) _index = max - 1;
    });
  }

  Future<void> _persistLocals(List<BusinessCardFace> locals) async {
    setState(() => _localFaces = locals);
    await LocalCardFacesStore.instance.save(_profileKey, locals);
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

  Future<void> _openShare(BusinessCardFace face) {
    return showShareCardSheet(
      context,
      profile: widget.profile,
      face: face,
    );
  }

  Future<void> _editProfile() async {
    final updated = await Navigator.of(context).push<ProfileData>(
      MaterialPageRoute(
        builder: (_) => EditProfilePage(profile: widget.profile),
      ),
    );
    if (updated != null) {
      widget.onProfileUpdated?.call(updated);
    }
  }

  Future<void> _goToCard(int index) async {
    if (!mounted) return;
    setState(() => _index = index < 0 ? 0 : index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_pageController.hasClients) return;
      _pageController.animateToPage(
        _index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _addNewCard() async {
    final base = _selectedFace ??
        (_faces.isEmpty ? null : _faces.first) ??
        BusinessCardFace.facesFor(widget.profile).firstOrNull;
    if (base == null) return;

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final next = BusinessCardFace(
      id: 'local:$stamp',
      kind: 'personal',
      label: '',
      shareSlug: base.shareSlug,
      publicUrl: base.publicUrl,
    );
    final locals = [..._localFaces, next];
    await _persistLocals(locals);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('New digital business card created')),
    );
    await _goToCard(_faces.length - 1);
  }

  Future<void> _duplicateCard(BusinessCardFace face) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final next = BusinessCardFace(
      id: 'local:dup:$stamp',
      kind: face.kind,
      label: '',
      shareSlug: face.shareSlug,
      publicUrl: face.publicUrl,
    );
    final locals = [..._localFaces, next];
    await _persistLocals(locals);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Card duplicated')),
    );
    await _goToCard(_faces.length - 1);
  }

  Future<void> _addToWallet(BusinessCardFace face) {
    return WalletCardService.instance.addToWallet(
      context,
      profile: widget.profile,
      face: face,
    );
  }

  /// Peek cards behind the active face (slight offset + rotation).
  List<Widget> _stackUnderlays(List<BusinessCardFace> faces) {
    final top = faces[_index.clamp(0, faces.length - 1)];
    BusinessCardFace backOf(int depth) {
      if (faces.length == 1) return top;
      final i = (_index + depth) % faces.length;
      return faces[i];
    }

    Widget layer({
      required BusinessCardFace face,
      required Offset offset,
      required double angle,
      required double scale,
      required double opacity,
    }) {
      return IgnorePointer(
        child: Transform.translate(
          offset: offset,
          child: Transform.rotate(
            angle: angle,
            child: Transform.scale(
              scale: scale,
              child: Opacity(
                opacity: opacity,
                child: DigitalBusinessCard(
                  profile: widget.profile,
                  face: face,
                  elevated: false,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return [
      layer(
        face: backOf(2),
        offset: const Offset(18, 26),
        angle: 0.075,
        scale: 0.9,
        opacity: 0.32,
      ),
      layer(
        face: backOf(1),
        offset: const Offset(-14, 14),
        angle: -0.05,
        scale: 0.95,
        opacity: 0.5,
      ),
    ];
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
                      label: 'Share',
                      onPressed: selected == null
                          ? null
                          : () => _openShare(selected),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CardActionButton(
                      label: 'Add new',
                      onPressed: _localsLoaded ? _addNewCard : null,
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
                        // Skewed underlays so the deck is visible behind the top card.
                        ..._stackUnderlays(faces),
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
                                vertical: 28,
                              ),
                              child: AnimatedScale(
                                scale: isSelected ? 1 : 0.94,
                                duration: const Duration(milliseconds: 200),
                                child: Align(
                                  alignment: Alignment.center,
                                  child: DigitalBusinessCard(
                                    profile: widget.profile,
                                    face: face,
                                    onAddToWallet: () => _addToWallet(face),
                                    onDuplicate: () => _duplicateCard(face),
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
