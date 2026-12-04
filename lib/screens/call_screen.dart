import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:provider/provider.dart';

import '../models.dart';
import '../services/app_state.dart';
import '../services/sip_service.dart';
import '../widgets/ui.dart';
import 'messages_screen.dart';

/// Full-screen call UI. Shows the incoming screen (ringing pulse +
/// slide-to-answer) for incoming calls, and the in-call screen otherwise.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  bool _showDtmf = false;
  final TextEditingController _transferNumber = TextEditingController();

  @override
  void dispose() {
    _transferNumber.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final call = state.currentCall;
    if (call == null) return const SizedBox.shrink();
    final incoming = call.direction == CallDirection.incoming &&
        call.state != ActiveCallState.connected &&
        call.state != ActiveCallState.held;
    return Scaffold(
      backgroundColor: XColors.darkBg,
      // Scrollable with a min-height: on short / landscape windows the
      // fixed-size content (128 px avatar, slider, control grid) used to
      // overflow with yellow stripes. The min-height keeps the Spacers
      // working on tall screens; the scroll view takes over on short ones.
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: incoming
                    ? _IncomingView(call: call)
                    : _InCallView(
                        call: call,
                        showDtmf: _showDtmf,
                        onToggleDtmf: () =>
                            setState(() => _showDtmf = !_showDtmf),
                        onTransfer: () =>
                            _showTransferSheet(context, state, call),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showTransferSheet(
      BuildContext context, AppState state, ActiveCall call) {
    _transferNumber.clear();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
            left: 20,
            right: 20,
            top: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Transfer call',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text(
                'Blind transfer sends the caller straight to the number. Attended transfer puts the caller on hold, you talk to the second person first, then complete.',
                style: TextStyle(fontSize: 13)),
            const SizedBox(height: 14),
            TextField(
              controller: _transferNumber,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Transfer to (number or SIP address)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      if (_transferNumber.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Enter a number to transfer to.')));
                        return;
                      }
                      final err = await state
                          .blindTransfer(_transferNumber.text);
                      if (context.mounted) {
                        Navigator.pop(context);
                        if (err != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(err)));
                        }
                      }
                    },
                    child: const Text('Blind transfer'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      if (_transferNumber.text.trim().isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(
                                    'Enter a number to transfer to.')));
                        return;
                      }
                      final err = await state
                          .startAttendedTransfer(_transferNumber.text);
                      if (context.mounted) {
                        Navigator.pop(context);
                        if (err != null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(err)));
                        }
                      }
                    },
                    child: const Text('Attended'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class _IncomingView extends StatelessWidget {
  const _IncomingView({required this.call});
  final ActiveCall call;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    return Stack(
      children: [
        // Soft blurred glow behind the avatar — one static blur layer,
        // never re-blurred per frame (see BUILD_RECORD smoothness notes).
        const Center(
          child: _IncomingGlow(),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            children: [
              const SizedBox(height: 20),
              Text(
                call.isDemo ? 'Incoming call · DEMO' : 'Incoming call',
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 14,
                    letterSpacing: 1.2),
              ),
          if (call.accountId != null) ...[
            const SizedBox(height: 6),
            Text(
              'via ${state.accounts.where((a) => a.id == call.accountId).firstOrNull?.displayName ?? 'account'}',
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.45), fontSize: 12),
            ),
          ],
          const Spacer(),
          RingPulse(
            child: XAvatar(name: call.displayName, size: 128, showMark: true),
          ),
          const SizedBox(height: 28),
          Text(
            call.displayName,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w800),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            call.remoteNumber,
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6), fontSize: 17),
          ),
          const Spacer(),
          SlideToAnswer(onAnswered: () => state.answerCurrent()),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _RoundAction(
                icon: Icons.message_rounded,
                label: 'Message',
                color: Colors.white24,
                onTap: () {
                  // Decline, then open the conversation with this caller
                  // so the reply can be typed right away — previously it
                  // only showed "Reply from the Messages tab." and went
                  // nowhere.
                  final peer = call.remoteNumber;
                  state.declineCurrent();
                  Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                          builder: (_) => ConversationScreen(peer: peer)));
                },
              ),
              _RoundAction(
                icon: Icons.call_end_rounded,
                label: 'Decline',
                color: XColors.danger,
                onTap: () => state.declineCurrent(),
              ),
              _RoundAction(
                icon: Icons.phone_rounded,
                label: 'Answer',
                color: XColors.emerald,
                onTap: () => state.answerCurrent(),
              ),
            ],
          ),
          const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }
}

/// One static blurred glow behind the incoming-call avatar. It is a single
/// blur layer painted once — never re-blurred per frame.
class _IncomingGlow extends StatelessWidget {
  const _IncomingGlow();

  @override
  Widget build(BuildContext context) {
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: 70, sigmaY: 70),
      child: Container(
        width: 220,
        height: 220,
        decoration: BoxDecoration(
          color: XColors.emerald.withValues(alpha: 0.35),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _InCallView extends StatelessWidget {
  const _InCallView({
    required this.call,
    required this.showDtmf,
    required this.onToggleDtmf,
    required this.onTransfer,
  });
  final ActiveCall call;
  final bool showDtmf;
  final VoidCallback onToggleDtmf;
  final VoidCallback onTransfer;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final hasVideo = call.isVideo && call.remoteStream != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        children: [
          if (call.isDemo)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: XColors.amber.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(20),
                border:
                    Border.all(color: XColors.amber.withValues(alpha: 0.5)),
              ),
              child: const Text('DEMO CALL — no real SIP connection',
                  style: TextStyle(
                      color: XColors.amber,
                      fontWeight: FontWeight.w800,
                      fontSize: 11)),
            ),
          const SizedBox(height: 16),
          if (hasVideo) ...[
            Text(
              call.displayName,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            _CallTimer(call: call),
            const SizedBox(height: 14),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: _RemoteVideo(stream: call.remoteStream!),
              ),
            ),
          ] else ...[
            const SizedBox(height: 24),
            XAvatar(name: call.displayName, size: 110, showMark: true),
            const SizedBox(height: 22),
            Text(
              call.displayName,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w800),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(call.remoteNumber,
                style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 16)),
            const SizedBox(height: 14),
            // Own 1s ticker: only this line rebuilds, never the whole
            // call screen (v1 rebuilt everything every second).
            _CallTimer(call: call),
            // A video call whose remote stream has not arrived yet used
            // to look exactly like an audio call, with no hint.
            if (call.isVideo) ...[
              const SizedBox(height: 8),
              const Text('Connecting video…',
                  style: TextStyle(color: Colors.white70, fontSize: 13)),
            ],
            const Spacer(),
          ],
          if (showDtmf) _DtmfPad(onTone: (t) => state.sendDtmf(t)),
          if (state.heldCalls.isNotEmpty) ...[
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.pause_circle,
                      color: XColors.amber, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${state.heldCalls.length} call(s) on hold — ${state.heldCalls.map((c) => c.displayName).join(', ')}',
                      style:
                          const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  TextButton(
                    onPressed: state.swapCalls,
                    child: const Text('Swap',
                        style: TextStyle(color: XColors.emerald)),
                  ),
                  // "Complete transfer" only while an attended transfer
                  // is actually in progress — not for any held call
                  // (plain Hold / Add-call showed it too, and it would
                  // blind-transfer the held caller unexpectedly).
                  if (state.transferInProgress)
                    TextButton(
                      onPressed: () async {
                        final err = await state.completeAttendedTransfer();
                        if (err != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(err)));
                        }
                      },
                      child: const Text('Complete transfer',
                          style: TextStyle(color: XColors.emerald)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 18,
            runSpacing: 14,
            alignment: WrapAlignment.center,
            children: [
              _CallControl(
                icon: call.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                label: call.muted ? 'Unmute' : 'Mute',
                active: call.muted,
                onTap: state.toggleMute,
              ),
              _CallControl(
                icon: Icons.volume_up_rounded,
                label: 'Speaker',
                active: call.speaker,
                onTap: state.toggleSpeaker,
              ),
              _CallControl(
                icon: Icons.dialpad_rounded,
                label: 'Keypad',
                active: showDtmf,
                onTap: onToggleDtmf,
              ),
              _CallControl(
                icon: call.held
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
                label: call.held ? 'Resume' : 'Hold',
                active: call.held,
                onTap: state.toggleHold,
              ),
              _CallControl(
                icon: Icons.phone_forwarded_rounded,
                label: 'Transfer',
                onTap: onTransfer,
              ),
              _CallControl(
                icon: Icons.person_add_rounded,
                label: 'Add call',
                onTap: () => _showAddCall(context, state),
              ),
              _CallControl(
                icon: Icons.group_rounded,
                label: 'Merge',
                enabled: false,
                disabledMessage:
                    'Conference merge needs a server bridge — v2.',
                onTap: () => _showMergeInfo(context),
              ),
              _CallControl(
                icon: call.recording
                    ? Icons.stop_circle_rounded
                    : Icons.fiber_manual_record_rounded,
                label: call.recording ? 'Stop rec' : 'Record',
                active: call.recording,
                onTap: () async {
                  // Capture BEFORE the await: toggleRecording mutates
                  // call.recording, so checking it afterwards inverted
                  // the message (stop said "Recording started").
                  final wasRecording = call.recording;
                  final err = await state.toggleRecording();
                  if (err != null && context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(err)));
                  } else if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(wasRecording
                            ? 'Recording stopped — saved to Settings → Recordings.'
                            : 'Recording started — microphone only in v1 (see Settings → Recordings). Tell the other party you are recording.')));
                  }
                },
              ),
              _CallControl(
                icon: Icons.videocam_rounded,
                label: 'Video',
                active: call.isVideo,
                enabled: false,
                disabledMessage:
                    'Mid-call video upgrade needs a re-INVITE — v2. Place video calls from the dialpad.',
                onTap: () {},
              ),
            ],
          ),
          const SizedBox(height: 26),
          XPressable(
            onTap: () => state.endCurrent(),
            child: Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: XColors.danger,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: XColors.danger.withValues(alpha: 0.45),
                    blurRadius: 20,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(Icons.call_end_rounded,
                  color: Colors.white, size: 34),
            ),
          ),
          const SizedBox(height: 8),
          const Text('End call',
              style: TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  void _showAddCall(BuildContext context, AppState state) {
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add call'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Number or SIP address',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final err = await state.addCall(controller.text);
              if (context.mounted) {
                Navigator.pop(context);
                if (err != null) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(err)));
                }
              }
            },
            child: const Text('Call'),
          ),
        ],
      ),
    );
  }

  void _showMergeInfo(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Conference merge'),
        content: const Text(
            'Merging two calls into a conference needs server-side mixing (or a SIP conference bridge). Neither engine exposes a merge API, so Merge is disabled in v1.1.\n\nYou can still hold one call and talk on the other, and swap between them.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK')),
        ],
      ),
    );
  }
}

/// Call status + timer line with its own 1-second ticker, so only this
/// line rebuilds — v1 ticked the whole CallScreen every second.
class _CallTimer extends StatefulWidget {
  const _CallTimer({required this.call});
  final ActiveCall call;

  @override
  State<_CallTimer> createState() => _CallTimerState();
}

class _CallTimerState extends State<_CallTimer> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    final connected = call.state == ActiveCallState.connected;
    final status = switch (call.state) {
      ActiveCallState.initiating => 'Calling…',
      ActiveCallState.ringing => 'Ringing…',
      ActiveCallState.connected => fmtDuration(call.durationSeconds),
      ActiveCallState.held =>
        'On hold · ${fmtDuration(call.durationSeconds)}',
      ActiveCallState.ended => 'Call ended',
      ActiveCallState.failed =>
        'Call failed${call.endReason != null ? ' — ${call.endReason}' : ''}',
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(status,
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.8),
                fontSize: 16,
                fontWeight: FontWeight.w600)),
        if (!connected) ...[
          const SizedBox(width: 10),
          const TypingDots(),
        ],
      ],
    );
  }
}

class _RemoteVideo extends StatefulWidget {
  const _RemoteVideo({required this.stream});
  final MediaStream stream;

  @override
  State<_RemoteVideo> createState() => _RemoteVideoState();
}

class _RemoteVideoState extends State<_RemoteVideo> {
  final RTCVideoRenderer _renderer = RTCVideoRenderer();
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      await _renderer.initialize();
      _renderer.srcObject = widget.stream;
    } catch (e) {
      // A failed renderer used to leave a black box with no error and no
      // recovery — an unhandled async exception.
      _error = '$e';
    }
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _RemoteVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stream != widget.stream) {
      _renderer.srcObject = widget.stream;
    }
  }

  @override
  void dispose() {
    _renderer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Container(
        color: Colors.black,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.videocam_off,
                    color: Colors.white54, size: 40),
                const SizedBox(height: 10),
                Text('Video unavailable: $_error',
                    style:
                        const TextStyle(color: Colors.white70, fontSize: 13),
                    textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () {
                    setState(() => _error = null);
                    _init();
                  },
                  child: const Text('Retry video'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return RTCVideoView(_renderer,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover);
  }
}

class _DtmfPad extends StatelessWidget {
  const _DtmfPad({required this.onTone});
  final void Function(String) onTone;

  @override
  Widget build(BuildContext context) {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.center,
        children: keys
            .map((k) => SizedBox(
                  width: 56,
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white12,
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => onTone(k),
                    child: Text(k,
                        style: const TextStyle(
                            fontSize: 20, color: Colors.white)),
                  ),
                ))
            .toList(),
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.enabled = true,
    this.disabledMessage,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool enabled;

  /// Shown when the control is tapped while disabled, so a greyed-out
  /// button never silently does nothing — it explains itself.
  final String? disabledMessage;

  @override
  Widget build(BuildContext context) {
    final color = !enabled
        ? Colors.white24
        : active
            ? XColors.emerald
            : Colors.white;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: XPressable(
        onTap: () {
          if (enabled) {
            onTap();
          } else if (disabledMessage != null) {
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(disabledMessage!)));
          }
        },
        child: SizedBox(
          width: 72,
          child: Column(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: active
                      ? XColors.emerald.withValues(alpha: 0.16)
                      : Colors.white10,
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: active
                          ? XColors.emerald.withValues(alpha: 0.6)
                          : Colors.white24),
                ),
                child: Icon(icon, color: color, size: 27),
              ),
              const SizedBox(height: 5),
              Text(label,
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        XPressable(
          onTap: onTap,
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.4),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 30),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
      ],
    );
  }
}
