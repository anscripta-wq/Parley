import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/app_models.dart';
import '../../services/sound_service.dart';
import '../../services/supabase_client.dart';
import '../notifications/notifications_screen.dart';

class PracticeScreen extends StatefulWidget {
  final UserProfile currentProfile;
  const PracticeScreen({super.key, required this.currentProfile});
  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> with SingleTickerProviderStateMixin {
  bool _isSearching = false;
  bool _preferVideo = false;
  int _waitingCount = 0;
  Timer? _pollTimer;
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _refreshQueueCount();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _pulseCtrl.dispose();
    if (_isSearching) {
      supabase.from('practice_queue').delete().eq('user_id', widget.currentProfile.id);
    }
    super.dispose();
  }

  Future<void> _refreshQueueCount() async {
    try {
      final rows = await supabase.from('practice_queue').select('user_id').eq('status', 'waiting');
      if (mounted) setState(() => _waitingCount = (rows as List).length);
    } catch (_) {}
  }

  Future<void> _startSearching() async {
    final me = widget.currentProfile;
    SoundService.playMessageChime();
    setState(() => _isSearching = true);

    try {
      await supabase.from('practice_queue').upsert({
        'user_id': me.id,
        'handle': me.handle,
        'gender': me.gender,
        'country': me.country,
        'native_lang': me.nativeLang,
        'learning_lang': me.learningLang,
        'status': 'waiting',
        'room_id': null,
        'partner_id': null,
        'partner_handle': null,
        'is_caller': false,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });

      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _checkMatch());
      await _checkMatch();
    } catch (e) {
      if (mounted) {
        setState(() => _isSearching = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Matchmaking error: $e')));
      }
    }
  }

  Future<void> _cancelSearching() async {
    _pollTimer?.cancel();
    setState(() => _isSearching = false);
    try {
      await supabase.from('practice_queue').delete().eq('user_id', widget.currentProfile.id);
    } catch (_) {}
    _refreshQueueCount();
  }

  Future<void> _checkMatch() async {
    if (!_isSearching || !mounted) return;
    final me = widget.currentProfile;

    try {
      final myRow = await supabase.from('practice_queue').select().eq('user_id', me.id).maybeSingle();
      if (myRow != null && myRow['status'] == 'matched' && myRow['room_id'] != null) {
        _pollTimer?.cancel();
        setState(() => _isSearching = false);
        SoundService.playMatchRing();
        final roomId = myRow['room_id'].toString();
        final partnerId = (myRow['partner_id'] ?? '').toString();
        final isVideoRoom = roomId.startsWith('vid_') || _preferVideo;
        final deterministicCaller = partnerId.isNotEmpty
            ? me.id.toString().compareTo(partnerId) < 0
            : ((myRow['is_caller'] as bool?) ?? false);

        await supabase.from('practice_queue').delete().eq('user_id', me.id);
        if (!mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => RandomCallScreen(
              roomId: roomId,
              currentProfile: me,
              partnerHandle: (myRow['partner_handle'] ?? '@partner').toString(),
              isCaller: deterministicCaller,
              isVideo: isVideoRoom,
            ),
          ),
        );
        _refreshQueueCount();
        return;
      }

      final waiting = await supabase
          .from('practice_queue')
          .select()
          .eq('status', 'waiting')
          .neq('user_id', me.id)
          .order('updated_at', ascending: true)
          .limit(1);

      final list = waiting as List;
      if (mounted) setState(() => _waitingCount = list.length + 1);

      if (list.isNotEmpty) {
        final other = list.first as Map;
        final otherId = other['user_id'].toString();
        final otherHandle = (other['handle'] ?? '@partner').toString();
        final prefix = _preferVideo ? 'vid' : 'aud';
        final ids = [me.id.toString(), otherId]..sort();
        final roomId = '${prefix}_${ids[0]}_${ids[1]}_${DateTime.now().millisecondsSinceEpoch ~/ 10000}';
        final deterministicCaller = me.id.toString().compareTo(otherId) < 0;

        final claimed = await supabase
            .from('practice_queue')
            .update({
              'status': 'matched',
              'room_id': roomId,
              'partner_id': me.id,
              'partner_handle': '${me.handle} ${me.countryFlag}',
              'is_caller': !deterministicCaller,
            })
            .eq('user_id', otherId)
            .eq('status', 'waiting')
            .select();

        if ((claimed as List).isNotEmpty) {
          _pollTimer?.cancel();
          setState(() => _isSearching = false);
          SoundService.playMatchRing();
          await supabase.from('practice_queue').delete().eq('user_id', me.id);
          if (!mounted) return;
          final otherFlag = countryToFlag((other['country'] ?? '').toString());
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RandomCallScreen(
                roomId: roomId,
                currentProfile: me,
                partnerHandle: '$otherHandle $otherFlag',
                isCaller: deterministicCaller,
                isVideo: _preferVideo,
              ),
            ),
          );
          _refreshQueueCount();
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.currentProfile;
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Spoken Practice'),
        actions: [NotificationBellButton(currentProfile: me)],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.circle, size: 10, color: Colors.green),
                    const SizedBox(width: 8),
                    Text(
                      _isSearching
                          ? 'Matching you with a live speaker...'
                          : '$_waitingCount speaker(s) in queue right now',
                      style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 36),
              ScaleTransition(
                scale: _isSearching
                    ? Tween<double>(begin: 0.94, end: 1.08).animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut))
                    : const AlwaysStoppedAnimation<double>(1.0),
                child: Container(
                  width: 170,
                  height: 170,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: _isSearching
                          ? [Colors.deepOrange, Colors.amber.shade700]
                          : [primary, const Color(0xFF1B4332)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: (_isSearching ? Colors.deepOrange : primary).withValues(alpha: 0.35),
                        blurRadius: 28,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _isSearching ? _cancelSearching : _startSearching,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(_isSearching ? Icons.close : Icons.record_voice_over, size: 48, color: Colors.white),
                        const SizedBox(height: 10),
                        Text(
                          _isSearching ? 'Cancel' : 'Start Random\nPractice',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                _isSearching
                    ? 'Searching for an online partner...\nKeep this screen open; you will connect automatically!'
                    : 'Tap the button to connect 1-on-1 with a random online speaker practicing ${me.learningLang}.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).disabledColor, fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 24),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(value: false, icon: Icon(Icons.call), label: Text('Voice Call')),
                  ButtonSegment<bool>(value: true, icon: Icon(Icons.videocam), label: Text('Video Call')),
                ],
                selected: {_preferVideo},
                onSelectionChanged: _isSearching ? null : (s) => setState(() => _preferVideo = s.first),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RandomCallScreen extends StatefulWidget {
  final String roomId;
  final UserProfile currentProfile;
  final String partnerHandle;
  final bool isCaller;
  final bool isVideo;

  const RandomCallScreen({
    super.key,
    required this.roomId,
    required this.currentProfile,
    required this.partnerHandle,
    required this.isCaller,
    required this.isVideo,
  });

  @override
  State<RandomCallScreen> createState() => _RandomCallScreenState();
}

class _RandomCallScreenState extends State<RandomCallScreen> {
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _fallbackRemoteStream;
  RealtimeChannel? _signalChannel;
  Timer? _signalPollTimer;
  Timer? _offerRetryTimer;
  final Set<String> _processedIds = {};
  final List<RTCIceCandidate> _pendingRemoteIce = [];
  RTCSessionDescription? _cachedOffer;
  bool _remoteDescSet = false;
  bool _closed = false;

  String _statusText = 'Initializing audio...';
  bool _isConnected = false;
  bool _isMuted = false;
  bool _isSpeakerOn = true;
  bool _isCameraOff = false;
  Timer? _timer;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _startWebRtc();
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _signalPollTimer?.cancel();
    _offerRetryTimer?.cancel();
    _cleanup();
    super.dispose();
  }

  Future<void> _cleanup() async {
    try {
      if (_signalChannel != null) await supabase.removeChannel(_signalChannel!);
      _localStream?.getTracks().forEach((t) => t.stop());
      await _localStream?.dispose();
      await _fallbackRemoteStream?.dispose();
      await _pc?.close();
      await _localRenderer.dispose();
      await _remoteRenderer.dispose();
    } catch (_) {}
  }

  Future<void> _sendSignal(String type, Map<String, dynamic> payload) async {
    try {
      await supabase.from('call_signals').insert({
        'room_id': widget.roomId,
        'sender_id': widget.currentProfile.id.toString(),
        'type': type,
        'payload': payload,
      });
    } catch (e) {
      if (mounted && !_isConnected) {
        setState(() => _statusText = 'DB Signal error ($type): $e');
      }
    }
  }

  Future<void> _applyAudioRouting() async {
    if (kIsWeb) return;
    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}
  }

  void _markConnected() {
    _offerRetryTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _isConnected = true;
      _statusText = 'Connected';
    });
    _startClock();
  }

  Future<void> _startWebRtc() async {
    try {
      await _localRenderer.initialize();
      await _remoteRenderer.initialize();

      _localStream = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': widget.isVideo ? {'facingMode': 'user'} : false,
      });
      for (final track in _localStream!.getAudioTracks()) {
        track.enabled = true;
      }
      _localRenderer.srcObject = _localStream;
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _statusText = 'Mic/Camera error: $e');
      return;
    }

    try {
      _pc = await createPeerConnection({
        'iceServers': [
          {'urls': 'stun:stun.l.google.com:19302'},
          {'urls': 'stun:stun1.l.google.com:19302'},
          {'urls': 'stun:stun.cloudflare.com:3478'},
          {
            'urls': [
              'turn:openrelay.metered.ca:80',
              'turn:openrelay.metered.ca:443',
              'turn:openrelay.metered.ca:443?transport=tcp',
            ],
            'username': 'openrelayproject',
            'credential': 'openrelayproject',
          },
          {
            'urls': [
              'turn:standard.relay.metered.ca:80',
              'turn:standard.relay.metered.ca:443',
              'turn:standard.relay.metered.ca:443?transport=tcp',
            ],
            'username': 'openrelayproject',
            'credential': 'openrelayproject',
          },
        ],
        'iceTransportPolicy': 'all',
        'iceCandidatePoolSize': 4,
        'sdpSemantics': 'unified-plan',
      });

      for (final track in _localStream!.getTracks()) {
        await _pc!.addTrack(track, _localStream!);
      }

      // Attach remote stream in onTrack, but wait for real ICE connection before starting timer
      _pc!.onTrack = (RTCTrackEvent event) async {
        await _applyAudioRouting();
        event.track.enabled = true;
        if (event.streams.isNotEmpty) {
          _remoteRenderer.srcObject = event.streams[0];
        } else {
          _fallbackRemoteStream ??= await createLocalMediaStream('remote_${widget.roomId}');
          await _fallbackRemoteStream!.addTrack(event.track);
          _remoteRenderer.srcObject = _fallbackRemoteStream;
        }
        if (mounted && !_isConnected) {
          setState(() => _statusText = 'Audio track ready, linking ICE...');
        }
      };

      _pc!.onAddStream = (MediaStream stream) async {
        await _applyAudioRouting();
        _remoteRenderer.srcObject = stream;
      };

      _pc!.onIceConnectionState = (RTCIceConnectionState state) async {
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          await _applyAudioRouting();
          _markConnected();
        } else if (mounted && !_isConnected) {
          setState(() => _statusText = 'ICE: ${state.name}');
        }
      };

      _pc!.onConnectionState = (RTCPeerConnectionState state) async {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          await _applyAudioRouting();
          _markConnected();
        } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed && mounted && !_isConnected) {
          setState(() => _statusText = 'ICE failed (TURN blocked by network)');
        }
      };

      _pc!.onIceCandidate = (RTCIceCandidate c) async {
        if (c.candidate != null) {
          await _sendSignal('ice', {
            'candidate': c.candidate,
            'sdpMid': c.sdpMid,
            'sdpMLineIndex': c.sdpMLineIndex,
          });
        }
      };

      _signalChannel = supabase
          .channel('sig_${widget.roomId}')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'call_signals',
            callback: (payload) => _handleSignalRow(payload.newRecord),
          )
          .subscribe();

      _signalPollTimer = Timer.periodic(const Duration(milliseconds: 900), (_) => _pollSignals());

      if (widget.isCaller) {
        if (mounted) setState(() => _statusText = 'Creating offer (Caller)...');
        final offer = await _pc!.createOffer({
          'offerToReceiveAudio': true,
          'offerToReceiveVideo': widget.isVideo,
        });
        await _pc!.setLocalDescription(offer);
        _cachedOffer = offer;
        await _sendSignal('offer', {'sdp': offer.sdp, 'type': offer.type});
        if (mounted && !_isConnected) {
          setState(() => _statusText = 'Offer sent — awaiting answer...');
        }
        _offerRetryTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
          if (_remoteDescSet || _closed || _cachedOffer == null) {
            _offerRetryTimer?.cancel();
            return;
          }
          await _sendSignal('offer', {'sdp': _cachedOffer!.sdp, 'type': _cachedOffer!.type});
        });
      } else {
        if (mounted) setState(() => _statusText = 'Waiting for caller offer...');
        await _pollSignals();
      }
    } catch (e) {
      if (mounted) setState(() => _statusText = 'Call setup error: $e');
    }
  }

  Future<void> _pollSignals() async {
    if (!mounted || _pc == null || _closed) return;
    try {
      final existing = await supabase
          .from('call_signals')
          .select()
          .eq('room_id', widget.roomId)
          .order('created_at', ascending: true);
      for (final row in (existing as List)) {
        await _handleSignalRow(row as Map);
      }
    } catch (e) {
      if (mounted && !_isConnected) {
        setState(() => _statusText = 'Poll error: $e');
      }
    }
  }

  Future<void> _handleSignalRow(Map row) async {
    if (_pc == null || _closed) return;
    if (row['sender_id']?.toString() == widget.currentProfile.id.toString()) return;

    final id = row['id']?.toString() ?? '';
    if (id.isNotEmpty && _processedIds.contains(id)) return;

    final type = row['type']?.toString() ?? '';
    final data = (row['payload'] as Map?) ?? {};

    if (type == 'offer' && !widget.isCaller && !_remoteDescSet) {
      if (id.isNotEmpty) _processedIds.add(id);
      if (mounted && !_isConnected) setState(() => _statusText = 'Offer received, answering...');
      await _pc!.setRemoteDescription(RTCSessionDescription(data['sdp'], data['type']));
      _remoteDescSet = true;
      for (final ice in _pendingRemoteIce) {
        await _pc!.addCandidate(ice);
      }
      _pendingRemoteIce.clear();

      final answer = await _pc!.createAnswer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': widget.isVideo,
      });
      await _pc!.setLocalDescription(answer);
      await _sendSignal('answer', {'sdp': answer.sdp, 'type': answer.type});
      if (mounted && !_isConnected) setState(() => _statusText = 'Answer sent, linking ICE...');
    } else if (type == 'answer' && widget.isCaller && !_remoteDescSet) {
      if (id.isNotEmpty) _processedIds.add(id);
      _offerRetryTimer?.cancel();
      if (mounted && !_isConnected) setState(() => _statusText = 'Answer received, linking ICE...');
      await _pc!.setRemoteDescription(RTCSessionDescription(data['sdp'], data['type']));
      _remoteDescSet = true;
      for (final ice in _pendingRemoteIce) {
        await _pc!.addCandidate(ice);
      }
      _pendingRemoteIce.clear();
    } else if (type == 'ice') {
      if (id.isNotEmpty) _processedIds.add(id);
      final candidate = RTCIceCandidate(
        data['candidate'],
        data['sdpMid'],
        data['sdpMLineIndex'],
      );
      if (_remoteDescSet) {
        await _pc!.addCandidate(candidate);
      } else {
        _pendingRemoteIce.add(candidate);
      }
    } else if (type == 'hangup' && mounted && !_closed) {
      if (id.isNotEmpty) _processedIds.add(id);
      _closed = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${widget.partnerHandle} ended the call.')),
      );
      Navigator.pop(context);
    }
  }

  void _startClock() {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds += 1);
    });
  }

  String _fmt(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  Future<void> _hangUp() async {
    if (_closed) return;
    _closed = true;
    await _sendSignal('hangup', {});
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A2421),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(widget.partnerHandle),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: widget.isVideo
                  ? Stack(
                      children: [
                        Positioned.fill(
                          child: _remoteRenderer.srcObject != null
                              ? RTCVideoView(_remoteRenderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                              : Center(
                                  child: Text(
                                    _statusText,
                                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                                  ),
                                ),
                        ),
                        Positioned(
                          right: 16,
                          top: 16,
                          width: 110,
                          height: 150,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: RTCVideoView(_localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                          ),
                        ),
                      ],
                    )
                  : Stack(
                      children: [
                        SizedBox(
                          width: 1,
                          height: 1,
                          child: RTCVideoView(_remoteRenderer),
                        ),
                        Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                radius: 54,
                                backgroundColor: Theme.of(context).colorScheme.primary,
                                child: const Icon(Icons.person, size: 54, color: Colors.white),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                widget.partnerHandle,
                                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 8),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 24),
                                child: Text(
                                  _isConnected ? 'Connected • ${_fmt(_seconds)}' : _statusText,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70, fontSize: 15),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: _isMuted ? Colors.white : Colors.white24,
                    child: IconButton(
                      icon: Icon(_isMuted ? Icons.mic_off : Icons.mic, color: _isMuted ? Colors.black : Colors.white),
                      onPressed: () {
                        final next = !_isMuted;
                        _localStream?.getAudioTracks().forEach((t) => t.enabled = !next);
                        setState(() => _isMuted = next);
                      },
                    ),
                  ),
                  if (!kIsWeb)
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: _isSpeakerOn ? Colors.white : Colors.white24,
                      child: IconButton(
                        icon: Icon(_isSpeakerOn ? Icons.volume_up : Icons.hearing, color: _isSpeakerOn ? Colors.black : Colors.white),
                        onPressed: () async {
                          setState(() => _isSpeakerOn = !_isSpeakerOn);
                          await _applyAudioRouting();
                        },
                      ),
                    ),
                  if (widget.isVideo)
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: _isCameraOff ? Colors.white : Colors.white24,
                      child: IconButton(
                        icon: Icon(_isCameraOff ? Icons.videocam_off : Icons.videocam, color: _isCameraOff ? Colors.black : Colors.white),
                        onPressed: () {
                          final next = !_isCameraOff;
                          _localStream?.getVideoTracks().forEach((t) => t.enabled = !next);
                          setState(() => _isCameraOff = next);
                        },
                      ),
                    ),
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: Colors.red,
                    child: IconButton(icon: const Icon(Icons.call_end, color: Colors.white, size: 28), onPressed: _hangUp),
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
