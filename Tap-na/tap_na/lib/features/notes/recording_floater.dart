import 'package:flutter/material.dart';

import 'note_recording_session.dart';
import 'note_waveform.dart';

/// Global draggable recording control shown while [NoteRecordingSession] is active.
class RecordingFloater extends StatefulWidget {
  const RecordingFloater({
    super.key,
    required this.onOpenRecorder,
    this.bottomInset = 96,
  });

  final VoidCallback onOpenRecorder;
  final double bottomInset;

  @override
  State<RecordingFloater> createState() => RecordingFloaterState();
}

class RecordingFloaterState extends State<RecordingFloater> {
  bool _expanded = true;
  Offset? _offset;

  void minimize() {
    if (!_expanded) return;
    setState(() => _expanded = false);
  }

  void expand() {
    if (_expanded) return;
    setState(() => _expanded = true);
  }

  Offset _clamp(Offset value, Size area, {required bool expanded}) {
    final width = expanded ? (area.width - 40).clamp(200.0, 360.0) : 56.0;
    final height = 56.0;
    final maxDx = (area.width - width).clamp(0.0, double.infinity);
    final maxDy = (area.height - height - widget.bottomInset).clamp(
      0.0,
      double.infinity,
    );
    return Offset(
      value.dx.clamp(0.0, maxDx),
      value.dy.clamp(0.0, maxDy),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NoteRecordingSession.instance,
      builder: (context, _) {
        final session = NoteRecordingSession.instance;
        if (!session.isActive) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            final area = Size(constraints.maxWidth, constraints.maxHeight);
            final expandedWidth = (area.width - 40).clamp(200.0, 360.0);
            final defaultOffset = Offset(
              _expanded ? 20 : area.width - 72,
              area.height - widget.bottomInset - 72,
            );
            final pos = _clamp(
              _offset ?? defaultOffset,
              area,
              expanded: _expanded,
            );
            return Stack(
              children: [
                if (_expanded)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: minimize,
                      child: const ColoredBox(color: Colors.transparent),
                    ),
                  ),
                Positioned(
                  left: pos.dx,
                  top: pos.dy,
                  child: GestureDetector(
                    onPanUpdate: (details) {
                      setState(() {
                        _offset = _clamp(
                          pos + details.delta,
                          area,
                          expanded: _expanded,
                        );
                      });
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: _expanded ? expandedWidth : 56,
                      height: 56,
                      child: _expanded
                          ? _ExpandedBar(
                              session: session,
                              onOpen: widget.onOpenRecorder,
                              onMinimize: minimize,
                            )
                          : _MinimizedPill(
                              session: session,
                              onExpand: expand,
                              onOpen: widget.onOpenRecorder,
                            ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ExpandedBar extends StatelessWidget {
  const _ExpandedBar({
    required this.session,
    required this.onOpen,
    required this.onMinimize,
  });

  final NoteRecordingSession session;
  final VoidCallback onOpen;
  final VoidCallback onMinimize;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: GlassRecorderBar(
        child: Row(
          children: [
            const Icon(Icons.fiber_manual_record, color: Color(0xFFB91C1C)),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: onOpen,
                child: Text(
                  session.paused
                      ? 'Paused · ${session.clock}'
                      : 'Recording · ${session.clock}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF0A0A0A),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: session.paused ? 'Resume' : 'Pause',
              onPressed: session.busy ? null : session.togglePause,
              icon: Icon(
                session.paused ? Icons.play_arrow : Icons.pause,
                color: const Color(0xFF0A0A0A),
              ),
            ),
            IconButton(
              tooltip: 'Minimize',
              onPressed: onMinimize,
              icon: const Icon(
                Icons.keyboard_arrow_down,
                color: Color(0xFF0A0A0A),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MinimizedPill extends StatelessWidget {
  const _MinimizedPill({
    required this.session,
    required this.onExpand,
    required this.onOpen,
  });

  final NoteRecordingSession session;
  final VoidCallback onExpand;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      elevation: 8,
      shadowColor: const Color(0x40000000),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onExpand,
        onLongPress: onOpen,
        child: Ink(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x8CFFFFFF), Color(0x2EFFFFFF), Color(0x47FFFFFF)],
            ),
            border: Border.all(color: const Color(0x73FFFFFF)),
          ),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.mic, size: 18, color: Color(0xFFB91C1C)),
                Text(
                  session.clock,
                  style: const TextStyle(
                    color: Color(0xFF0A0A0A),
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}