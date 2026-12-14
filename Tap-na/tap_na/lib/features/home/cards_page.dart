import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../../core/services/local_card_faces_store.dart';
import '../../core/services/wallet_card_service.dart';
import 'card_editor_sheet.dart';
import 'digital_business_card.dart';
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
    _pageController = PageController(viewportFraction: 0.82);
    _pageController.addListener(() {
      if (mounted) setState(() {});
    });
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

  Future<void> _editCard(BusinessCardFace face) async {
    final result = await showCardEditorSheet(
      context,
      profile: widget.profile,
      mode: CardEditorMode.edit,
      face: face,
    );
    if (result == null || !mounted) return;

    if (result.profile != null) {
      widget.onProfileUpdated?.call(result.profile!);
    }

    final edited = result.face;
    if (edited != null) {
      final locals = [
        for (final local in _localFaces)
          if (local.id == edited.id) edited else local,
      ];
      if (!_localFaces.any((f) => f.id == edited.id)) {
        locals.add(edited);
      }
      await _persistLocals(locals);
    }
  }

  Future<void> _createCard() async {
    final result = await showCardEditorSheet(
      context,
      profile: widget.profile,
      mode: CardEditorMode.create,
      face: _selectedFace,
    );
    if (result?.face == null || !mounted) return;
    final locals = [..._localFaces, result!.face!];
    await _persistLocals(locals);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Digital business card created')),
    );
    await _goToCard(_faces.length - 1);
  }

  Future<void> _duplicateCard(BusinessCardFace face) async {
    // Silent copy — not the same as Edit / Create.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final next = face.copyWith(
      id: 'local:dup:$stamp',
      label: '',
    );
    final locals = [..._localFaces, next];
    await _persistLocals(locals);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Card duplicated')),
    );
    await _goToCard(_faces.length - 1);
  }

  Future<void> _deleteCard(BusinessCardFace face) async {
    // Primary / linked NFC cards cannot be deleted — only created/duplicated locals.
    if (!face.isLocal) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Your primary card can’t be deleted'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final text = AppConstants.textColor(context);
        return AlertDialog(
          title: Text('Delete card?', style: TextStyle(color: text)),
          content: Text(
            'This removes ${face.label.isEmpty ? 'this card' : face.label} from your stack. Your primary card stays.',
            style: TextStyle(color: AppConstants.textMutedColor(context)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: const Color(0xFFEF4444)),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final locals = _localFaces.where((f) => f.id != face.id).toList();
    await _persistLocals(locals);
    if (!mounted) return;
    final nextIndex = _index.clamp(0, (_faces.length - 1).clamp(0, 1 << 30));
    setState(() => _index = nextIndex);
    if (_pageController.hasClients && _faces.isNotEmpty) {
      _pageController.jumpToPage(_index);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Card deleted')),
    );
  }

  Future<void> _addToWallet(BusinessCardFace face) {
    return WalletCardService.instance.addToWallet(
      context,
      profile: widget.profile,
      face: face,
    );
  }

  double get _page {
    if (_pageController.hasClients && _pageController.page != null) {
      return _pageController.page!;
    }
    return _index.toDouble();
  }

  /// Transform each real card so neighbors sit skewed behind the active one.
  Widget _stackedCard({
    required int index,
    required BusinessCardFace face,
    required int count,
  }) {
    final delta = index - _page;
    final abs = delta.abs().clamp(0.0, 1.5);
    final dir = delta == 0 ? 0.0 : delta.sign;
    final depth = abs.clamp(0.0, 1.0);

    final active = depth < 0.18;
    final matrix = Matrix4.identity();
    matrix.translateByDouble(delta * 18.0, depth * 18.0, 0, 1);
    matrix.rotateZ(dir * depth * 0.085);
    final s = 1.0 - depth * 0.07;
    matrix.scaleByDouble(s, s, 1, 1);

    return Transform(
      alignment: Alignment.center,
      transform: matrix,
      child: Opacity(
        opacity: (1.0 - depth * 0.28).clamp(0.45, 1.0),
        child: DigitalBusinessCard(
          profile: widget.profile,
          face: face,
          elevated: active,
          onAddToWallet: active ? () => _addToWallet(face) : null,
          onDuplicate: active ? () => _duplicateCard(face) : null,
          onEdit: active ? () => _editCard(face) : null,
          onDelete: active && face.isLocal ? () => _deleteCard(face) : null,
        ),
      ),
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
                      label: 'Share',
                      onPressed: selected == null
                          ? null
                          : () => _openShare(selected),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _CardActionButton(
                      label: 'Create new',
                      onPressed: _localsLoaded ? _createCard : null,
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
                        // Solo deck: fake skewed copies so a single card still
                        // reads as a stack. Multi-card stacks use real neighbors.
                        if (faces.length == 1) ...[
                          IgnorePointer(
                            child: Transform.translate(
                              offset: const Offset(16, 22),
                              child: Transform.rotate(
                                angle: 0.07,
                                child: Transform.scale(
                                  scale: 0.9,
                                  child: Opacity(
                                    opacity: 0.35,
                                    child: DigitalBusinessCard(
                                      profile: widget.profile,
                                      face: faces.first,
                                      elevated: false,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          IgnorePointer(
                            child: Transform.translate(
                              offset: const Offset(-12, 12),
                              child: Transform.rotate(
                                angle: -0.045,
                                child: Transform.scale(
                                  scale: 0.95,
                                  child: Opacity(
                                    opacity: 0.55,
                                    child: DigitalBusinessCard(
                                      profile: widget.profile,
                                      face: faces.first,
                                      elevated: false,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                        PageView.builder(
                          controller: _pageController,
                          itemCount: faces.length,
                          padEnds: true,
                          physics: faces.length == 1
                              ? const NeverScrollableScrollPhysics()
                              : const BouncingScrollPhysics(),
                          onPageChanged: (i) => setState(() => _index = i),
                          itemBuilder: (context, i) {
                            final face = faces[i];
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 28,
                              ),
                              child: Align(
                                alignment: Alignment.center,
                                child: _stackedCard(
                                  index: i,
                                  face: face,
                                  count: faces.length,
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
