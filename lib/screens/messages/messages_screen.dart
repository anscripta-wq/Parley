import 'package:path_provider/path_provider.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/app_models.dart';
import '../../services/presence_service.dart';
import '../../services/supabase_client.dart';
import '../../widgets/common_widgets.dart';
import '../notifications/notifications_screen.dart';
import '../partners/partners_screen.dart';
import '../practice/practice_screen.dart';

class MessagesScreen extends StatefulWidget {
  final UserProfile currentProfile;

  const MessagesScreen({super.key, required this.currentProfile});

  @override
  State createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State {
  String _searchQuery = '';
  bool _isLoading = true;
  List _threads = [];
  Map<String, UserProfile> _mutualPartnersMap = {};
  Map<String, List<StatusItem>> _statusesByUser = {};
  RealtimeChannel? _channel;
  RealtimeChannel? _statusChannel;

  @override
  void initState() {
    super.initState();
    _loadConversations();
    _loadPartnerStatuses();
    _subscribeRealtime();
  }

  @override
  void dispose() {
    if (_channel != null) {
      supabase.removeChannel(_channel!);
    }
    if (_statusChannel != null) {
      supabase.removeChannel(_statusChannel!);
    }
    super.dispose();
  }

  void _subscribeRealtime() {
    final w = widget as MessagesScreen;
    final myId = w.currentProfile.id;
    _channel = supabase.channel('inbox_$myId').onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'messages',
      callback: (payload) {
        final record = payload.newRecord;
        if (record['sender_id'] == myId || record['receiver_id'] == myId) {
          if (record['receiver_id'] == myId) {
            SystemSound.play(SystemSoundType.alert);
            HapticFeedback.mediumImpact();
          }
          _loadConversations();
        }
      },
    ).subscribe();

    _statusChannel = supabase.channel('statuses_$myId').onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'statuses',
      callback: (_) => _loadPartnerStatuses(),
    ).subscribe();
  }

  Future<void> _loadPartnerStatuses() async {
    final w = widget as MessagesScreen;
    final myId = w.currentProfile.id;
    try {
      final followingRows = await supabase
          .from('follows')
          .select('following_id')
          .eq('follower_id', myId);
      final followerRows = await supabase
          .from('follows')
          .select('follower_id')
          .eq('following_id', myId);

      final followingSet = (followingRows as List).map((r) => (r as Map)['following_id'].toString()).toSet();
      final followerSet = (followerRows as List).map((r) => (r as Map)['follower_id'].toString()).toSet();
      final mutualIds = followingSet.intersection(followerSet);

      final allowedIds = <String>{myId, ...mutualIds};
      final nowIso = DateTime.now().toUtc().toIso8601String();

      final statusRows = await supabase
          .from('statuses')
          .select()
          .inFilter('user_id', allowedIds.toList())
          .gt('expires_at', nowIso)
          .order('created_at', ascending: true);

      final parsedStatuses = (statusRows as List)
          .map((r) => StatusItem.fromMap(r as Map))
          .toList();

      if (parsedStatuses.isNotEmpty) {
        final statusIds = parsedStatuses.map((s) => s.id).toList();
        final viewRows = await supabase
            .from('status_views')
            .select('status_id, viewer_id')
            .inFilter('status_id', statusIds);

        final viewedByMe = <String>{};
        final countByStatus = <String, int>{};
        for (final v in (viewRows as List)) {
          final vm = v as Map;
          final sid = vm['status_id'].toString();
          final vid = vm['viewer_id'].toString();
          if (vid == myId) viewedByMe.add(sid);
          if (vid != myId) {
            countByStatus[sid] = (countByStatus[sid] ?? 0) + 1;
          }
        }

        for (final s in parsedStatuses) {
          s.isViewedByMe = viewedByMe.contains(s.id);
          s.viewCount = countByStatus[s.id] ?? 0;
        }
      }

      final Map<String, UserProfile> mutualProfiles = {myId: w.currentProfile};
      if (mutualIds.isNotEmpty) {
        final pRows = await supabase
            .from('profiles')
            .select()
            .inFilter('id', mutualIds.toList());
        for (final p in (pRows as List)) {
          final up = UserProfile.fromMap(p as Map);
          mutualProfiles[up.id] = up;
        }
      }

      final Map<String, List<StatusItem>> grouped = {};
      for (final s in parsedStatuses) {
        grouped.putIfAbsent(s.userId, () => []).add(s);
      }

      if (mounted) {
        setState(() {
          _mutualPartnersMap = mutualProfiles;
          _statusesByUser = grouped;
        });
      }
    } catch (_) {}
  }

  Future<void> _openCreateStatusSheet() async {
    final w = widget as MessagesScreen;
    final ctrl = TextEditingController();
    const colors = ['#2C5E4E', '#3E2F2F', '#1E3A8A', '#7C2D12', '#581C87', '#0F766E'];
    String selectedHex = colors.first;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Post Partner Status (24h)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                'Visible only to mutual Partners who follow you back.',
                style: TextStyle(fontSize: 12, color: Theme.of(ctx).disabledColor),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Color(int.parse(selectedHex.replaceFirst('#', '0xFF'))),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: TextField(
                  controller: ctrl,
                  maxLines: 4,
                  maxLength: 220,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  decoration: const InputDecoration(
                    hintText: 'Share a thought, quote, or language update...',
                    hintStyle: TextStyle(color: Colors.white60),
                    border: InputBorder.none,
                    counterStyle: TextStyle(color: Colors.white70),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: colors.map((hex) {
                  final c = Color(int.parse(hex.replaceFirst('#', '0xFF')));
                  final active = selectedHex == hex;
                  return GestureDetector(
                    onTap: () => setModalState(() => selectedHex = hex),
                    child: Container(
                      width: 30,
                      height: 30,
                      margin: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: active ? Border.all(color: Colors.amber, width: 3) : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.send),
                  label: const Text('Share Status'),
                  onPressed: () async {
                    final text = ctrl.text.trim();
                    if (text.isEmpty) return;
                    Navigator.pop(ctx);
                    try {
                      await supabase.from('statuses').insert({
                        'user_id': w.currentProfile.id,
                        'text_content': text,
                        'bg_color': selectedHex,
                      });
                      await _loadPartnerStatuses();
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Could not post status: $e')),
                        );
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openStatusViewer(UserProfile owner, List<StatusItem> items) async {
    final w = widget as MessagesScreen;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StatusViewerScreen(
          currentProfile: w.currentProfile,
          owner: owner,
          statuses: items,
          onDeleted: _loadPartnerStatuses,
        ),
      ),
    );
    _loadPartnerStatuses();
  }

  Future _loadConversations() async {
    final w = widget as MessagesScreen;
    try {
      final myId = w.currentProfile.id;
      final msgs = await supabase
          .from('messages')
          .select()
          .or('sender_id.eq.$myId,receiver_id.eq.$myId')
          .order('created_at', ascending: false);

      final latestByPartner = {};
      for (final raw in (msgs as List)) {
        final msg = raw as Map;
        final partnerId = msg['sender_id'] == myId
            ? msg['receiver_id'].toString()
            : msg['sender_id'].toString();
        latestByPartner.putIfAbsent(partnerId, () => msg);
      }

      if (latestByPartner.isEmpty) {
        if (mounted) {
          setState(() {
            _threads = [];
            _isLoading = false;
          });
        }
        return;
      }

      final profilesRows = await supabase
          .from('profiles')
          .select()
          .inFilter('id', latestByPartner.keys.map((k) => k.toString()).toList());

      final profilesMap = {};
      for (final p in (profilesRows as List)) {
        final up = UserProfile.fromMap(p as Map);
        profilesMap[up.id] = up;
      }

      final built = [];
      for (final entry in latestByPartner.entries) {
        final partner = profilesMap[entry.key];
        if (partner != null) {
          final isVoice = (entry.value['is_voice_note'] as bool?) ?? false;
          built.add({
            'partner': partner,
            'lastMessage': isVoice ? 'Voice Note' : (entry.value['text'] ?? '').toString(),
            'unread': entry.value['receiver_id'] == myId && (entry.value['is_read'] as bool? ?? false) == false,
          });
        }
      }

      if (mounted) {
        setState(() {
          _threads = built;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget as MessagesScreen;
    final filtered = _threads.where((t) {
      final partner = t['partner'] as UserProfile;
      return _searchQuery.isEmpty ||
          partner.handle.toLowerCase().contains(_searchQuery);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Correspondence'),
        actions: [
          NotificationBellButton(currentProfile: w.currentProfile),
          IconButton(
            tooltip: 'Post Status',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: _openCreateStatusSheet,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _loadConversations();
              _loadPartnerStatuses();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Builder(
            builder: (context) {
              final myStatuses = _statusesByUser[w.currentProfile.id] ?? [];
              final partnerStoryEntries = _statusesByUser.entries
                  .where((e) => e.key != w.currentProfile.id && _mutualPartnersMap.containsKey(e.key))
                  .toList();

              return SizedBox(
                height: 98,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 14),
                      child: GestureDetector(
                        onTap: () {
                          if (myStatuses.isNotEmpty) {
                            _openStatusViewer(w.currentProfile, myStatuses);
                          } else {
                            _openCreateStatusSheet();
                          }
                        },
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                ParleyAvatar(
                                  profile: w.currentProfile,
                                  radius: 25,
                                  showOnlineDot: false,
                                  hasStatus: myStatuses.isNotEmpty,
                                  hasUnseenStatus: myStatuses.isNotEmpty,
                                ),
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: GestureDetector(
                                    onTap: _openCreateStatusSheet,
                                    child: CircleAvatar(
                                      radius: 10,
                                      backgroundColor: Theme.of(context).colorScheme.primary,
                                      child: const Icon(Icons.add, size: 14, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            const Text('My Status', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                    ...partnerStoryEntries.map((entry) {
                      final owner = _mutualPartnersMap[entry.key]!;
                      final list = entry.value;
                      final hasUnseen = list.any((s) => !s.isViewedByMe);
                      return Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: GestureDetector(
                          onTap: () => _openStatusViewer(owner, list),
                          child: Column(
                            children: [
                              ParleyAvatar(
                                profile: owner,
                                radius: 25,
                                hasStatus: true,
                                hasUnseenStatus: hasUnseen,
                              ),
                              const SizedBox(height: 5),
                              SizedBox(
                                width: 64,
                                child: Text(
                                  owner.handle.replaceFirst('@', ''),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: hasUnseen ? FontWeight.bold : FontWeight.normal,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              );
            },
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: TextField(
              onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Search letters...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Theme.of(context).cardColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(30),
                  borderSide: BorderSide(color: Theme.of(context).dividerColor),
                ),
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Text(
                        'No conversations yet.\nGo to the Partners tab to message a fellow reader.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Theme.of(context).disabledColor, fontSize: 15),
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final partner = filtered[index]['partner'] as UserProfile;
                      final lastMessage = filtered[index]['lastMessage'] as String;

                      final partnerStatuses = _statusesByUser[partner.id] ?? [];
                      final hasStatus = partnerStatuses.isNotEmpty;
                      final hasUnseen = partnerStatuses.any((s) => !s.isViewedByMe);

                      return ListTile(
                        leading: ParleyAvatar(
                          profile: partner,
                          hasStatus: hasStatus,
                          hasUnseenStatus: hasUnseen,
                          onTap: hasStatus ? () => _openStatusViewer(partner, partnerStatuses) : null,
                        ),
                        title: Row(children: [Flexible(child: Text(partner.handle, style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)), VerifiedBadge(isVerified: partner.isVerified, size: 15)]),
                        subtitle: Text(lastMessage, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: Text(
                          partner.nativeLang,
                          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.primary),
                        ),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => ChatScreen(
                                currentProfile: w.currentProfile,
                                partner: partner,
                              ),
                            ),
                          );
                          _loadConversations();
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  final UserProfile currentProfile;
  final UserProfile partner;

  const ChatScreen({
    super.key,
    required this.currentProfile,
    required this.partner,
  });

  @override
  State createState() => _ChatScreenState();
}

class _ChatScreenState extends State {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final AudioRecorder _audioRecorder = AudioRecorder();
  final AudioPlayer _audioPlayer = AudioPlayer();

  List _messages = [];
  final Map _translations = {};
  final Set _translatingIds = {};
  bool _isLoading = true;
  bool _isRecording = false;
  bool _isUploadingVoice = false;
  String? _playingMessageId;
  RealtimeChannel? _chatChannel;
  bool _isMutualPartner = false;

  @override
  void initState() {
    super.initState();
    _checkMutualPartner();
    _loadMessages();
    _subscribeToChat();
    _audioPlayer.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() => _playingMessageId = null);
      }
    });
  }

  @override
  void dispose() {
    if (_chatChannel != null) {
      supabase.removeChannel(_chatChannel!);
    }
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _subscribeToChat() {
    final w = widget as ChatScreen;
    final myId = w.currentProfile.id;
    final otherId = w.partner.id;

    _chatChannel = supabase.channel('chat_${myId}_$otherId')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final r = payload.newRecord;
            final isRelevant = (r['sender_id'] == myId && r['receiver_id'] == otherId) ||
                (r['sender_id'] == otherId && r['receiver_id'] == myId);
            if (isRelevant && mounted) {
              final incoming = ChatMessage.fromMap(r);
              if (!_messages.any((m) => (m as ChatMessage).id == incoming.id)) {
                if (incoming.senderId == otherId) {
                  SystemSound.play(SystemSoundType.click);
                  HapticFeedback.lightImpact();
                  supabase.from('messages').update({'is_read': true}).eq('id', incoming.id).then((_) {});
                }
                setState(() => _messages.add(incoming));
                _scrollToBottom();
              }
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final r = payload.newRecord;
            if (r['sender_id'] == myId && r['receiver_id'] == otherId && mounted) {
              final updatedId = r['id'].toString();
              final readFlag = (r['is_read'] as bool?) ?? false;
              setState(() {
                for (final m in _messages) {
                  final cm = m as ChatMessage;
                  if (cm.id == updatedId) {
                    cm.isRead = readFlag;
                  }
                }
              });
            }
          },
        )
        .subscribe();
  }

  Future _loadMessages() async {
    final w = widget as ChatScreen;
    final myId = w.currentProfile.id;
    final otherId = w.partner.id;

    try {
      final rows = await supabase
          .from('messages')
          .select()
          .or(
            'and(sender_id.eq.$myId,receiver_id.eq.$otherId),and(sender_id.eq.$otherId,receiver_id.eq.$myId)',
          )
          .order('created_at', ascending: true);

      supabase.from('messages').update({'is_read': true}).eq('sender_id', otherId).eq('receiver_id', myId).eq('is_read', false).then((_) {});
      if (mounted) {
        setState(() {
          _messages = (rows as List).map((r) => ChatMessage.fromMap(r as Map)).toList();
          _isLoading = false;
        });
        _scrollToBottom();
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  int get _mySentCount {
    final w = widget as ChatScreen;
    return _messages.where((m) => (m as ChatMessage).senderId == w.currentProfile.id).length;
  }

  int get _partnerReplyCount {
    final w = widget as ChatScreen;
    return _messages.where((m) => (m as ChatMessage).senderId == w.partner.id).length;
  }

  bool get _isInitialLimitReached => _partnerReplyCount == 0 && _mySentCount >= 3;

  Future _sendMessage() async {
    final w = widget as ChatScreen;
    if (_isInitialLimitReached) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You can send up to 3 messages until ${w.partner.handle} replies.')),
      );
      return;
    }
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    _controller.clear();
    HapticFeedback.lightImpact();

    try {
      await supabase.from('messages').insert({
        'sender_id': w.currentProfile.id,
        'receiver_id': w.partner.id,
        'text': text,
        'is_voice_note': false,
      });
      await _loadMessages();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send message: $e')),
        );
      }
    }
  }

  Future _toggleVoiceRecording() async {
    final w = widget as ChatScreen;
    if (_isUploadingVoice) return;
    if (!_isRecording && _isInitialLimitReached) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You can send up to 3 messages until ${w.partner.handle} replies.')),
      );
      return;
    }

    if (!_isRecording) {
      try {
        final hasPermission = await _audioRecorder.hasPermission();
        if (!hasPermission) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Please allow microphone access in your browser/phone settings.')),
            );
          }
          return;
        }

        final encoder = kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc;
        final ext = kIsWeb ? 'webm' : 'm4a';
        final tempPath = kIsWeb ? '' : '${(await getTemporaryDirectory()).path}/parley_voice_${DateTime.now().millisecondsSinceEpoch}.$ext';

        await _audioRecorder.start(
          RecordConfig(encoder: encoder),
          path: tempPath,
        );
        HapticFeedback.mediumImpact();
        if (mounted) setState(() => _isRecording = true);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not start microphone: $e')),
          );
        }
      }
      return;
    }

    // Stop recording and upload
    setState(() {
      _isRecording = false;
      _isUploadingVoice = true;
    });

    try {
      final recordedPath = await _audioRecorder.stop();
      if (recordedPath == null || recordedPath.isEmpty) {
        if (mounted) setState(() => _isUploadingVoice = false);
        return;
      }

      Uint8List bytes;
      if (kIsWeb) {
        final resp = await http.get(Uri.parse(recordedPath));
        bytes = resp.bodyBytes;
      } else {
        final resp = await http.get(Uri.file(recordedPath));
        bytes = resp.bodyBytes;
      }

      final ext = kIsWeb ? 'webm' : 'm4a';
      final contentType = kIsWeb ? 'audio/webm' : 'audio/mp4';
      final fileName = '${w.currentProfile.id}/${DateTime.now().millisecondsSinceEpoch}.$ext';

      await supabase.storage.from('voice-notes').uploadBinary(
        fileName,
        bytes,
        fileOptions: FileOptions(contentType: contentType, upsert: true),
      );

      final publicUrl = supabase.storage.from('voice-notes').getPublicUrl(fileName);

      await supabase.from('messages').insert({
        'sender_id': w.currentProfile.id,
        'receiver_id': w.partner.id,
        'text': 'Voice Note',
        'is_voice_note': true,
        'audio_url': publicUrl,
      });

      await _loadMessages();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Voice note upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingVoice = false);
    }
  }

  Future _togglePlayVoice(ChatMessage msg) async {
    if (msg.audioUrl == null || msg.audioUrl!.isEmpty) return;

    if (_playingMessageId == msg.id) {
      await _audioPlayer.stop();
      if (mounted) setState(() => _playingMessageId = null);
      return;
    }

    try {
      await _audioPlayer.stop();
      if (mounted) setState(() => _playingMessageId = msg.id);
      await _audioPlayer.play(UrlSource(msg.audioUrl!));
    } catch (e) {
      if (mounted) {
        setState(() => _playingMessageId = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not play audio: $e')),
        );
      }
    }
  }

  Future _toggleTranslate(ChatMessage msg) async {
    if (_translations.containsKey(msg.id)) {
      setState(() => _translations.remove(msg.id));
      return;
    }
    if (_translatingIds.contains(msg.id)) return;

    final w = widget as ChatScreen;
    final isMine = msg.senderId == w.currentProfile.id;
    final targetLangName = isMine ? w.partner.nativeLang : w.currentProfile.nativeLang;
    final targetCode = languageToIsoCode(targetLangName);

    setState(() => _translatingIds.add(msg.id));

    try {
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'auto',
        'tl': targetCode,
        'dt': 't',
        'q': msg.text,
      });
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as List;
        final segments = decoded[0] as List;
        final buffer = StringBuffer();
        for (final seg in segments) {
          buffer.write((seg as List)[0].toString());
        }
        if (mounted) {
          setState(() {
            _translations[msg.id] = '$targetLangName: ${buffer.toString()}';
            _translatingIds.remove(msg.id);
          });
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _translations[msg.id] = 'Could not reach translation service right now.';
        _translatingIds.remove(msg.id);
      });
    }
  }

  Future<void> _checkMutualPartner() async {
    final w = widget as ChatScreen;
    try {
      final a = await supabase
          .from('follows')
          .select('follower_id')
          .eq('follower_id', w.currentProfile.id)
          .eq('following_id', w.partner.id)
          .maybeSingle();
      final b = await supabase
          .from('follows')
          .select('follower_id')
          .eq('follower_id', w.partner.id)
          .eq('following_id', w.currentProfile.id)
          .maybeSingle();
      if (mounted) {
        setState(() => _isMutualPartner = (a != null && b != null));
      }
    } catch (_) {}
  }

  void _startDirectCall(bool isVideo) {
    final w = widget as ChatScreen;
    final ids = [w.currentProfile.id.toString(), w.partner.id.toString()]..sort();
    final roomId = '${isVideo ? 'vid' : 'aud'}_dm_${ids[0]}_${ids[1]}';
    final isCaller = w.currentProfile.id.toString().compareTo(w.partner.id.toString()) < 0;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RandomCallScreen(
          roomId: roomId,
          currentProfile: w.currentProfile,
          partnerHandle: '${w.partner.handle} ${w.partner.countryFlag}',
          isCaller: isCaller,
          isVideo: isVideo,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget as ChatScreen;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => PartnerDetailScreen(
                  currentProfile: w.currentProfile,
                  partner: w.partner,
                ),
              ),
            );
          },
          child: Row(
            children: [
              ParleyAvatar(profile: w.partner, radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [Flexible(child: Text(w.partner.handle, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)), VerifiedBadge(isVerified: w.partner.isVerified, size: 16)]),
                    ValueListenableBuilder<Set<String>>(
                      valueListenable: PresenceService.onlineUserIds,
                      builder: (context, onlineIds, _) {
                        final isOnline = onlineIds.contains(w.partner.id);
                        return Text(
                          isOnline
                              ? 'Online • Speaks ${w.partner.nativeLang}'
                              : 'Speaks ${w.partner.nativeLang} • Learning ${w.partner.learningLang}',
                          style: TextStyle(
                            fontSize: 11,
                            color: isOnline ? const Color(0xFF22C55E) : Theme.of(context).disabledColor,
                            fontWeight: isOnline ? FontWeight.w600 : FontWeight.normal,
                          ),
                          overflow: TextOverflow.ellipsis,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (_isMutualPartner) ...[
            IconButton(
              tooltip: 'Voice Call',
              icon: const Icon(Icons.call),
              onPressed: () => _startDirectCall(false),
            ),
            IconButton(
              tooltip: 'Video Call',
              icon: const Icon(Icons.videocam),
              onPressed: () => _startDirectCall(true),
            ),
          ],
          IconButton(
            icon: const Icon(Icons.info_outline),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => PartnerDetailScreen(
                    currentProfile: w.currentProfile,
                    partner: w.partner,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _messages.isEmpty
                ? Center(
                    child: Text(
                      'No messages yet.\nWrite your first letter to ${w.partner.handle}!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(context).disabledColor),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index] as ChatMessage;
                      final isMe = msg.senderId == w.currentProfile.id;
                      final isLastSentByMe = isMe &&
                          _messages.lastWhere(
                            (m) => (m as ChatMessage).senderId == w.currentProfile.id,
                            orElse: () => msg,
                          ) == msg;
                      final translated = _translations[msg.id];
                      final isTranslating = _translatingIds.contains(msg.id);
                      final isPlaying = _playingMessageId == msg.id;

                      return Column(
                        crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                        children: [
                          Align(
                            alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: isMe ? Theme.of(context).colorScheme.primary : Theme.of(context).cardColor,
                            borderRadius: BorderRadius.circular(16).copyWith(
                              bottomRight: isMe ? Radius.zero : const Radius.circular(16),
                              bottomLeft: isMe ? const Radius.circular(16) : Radius.zero,
                            ),
                          ),
                          child: msg.isVoiceNote
                              ? InkWell(
                                  onTap: () => _togglePlayVoice(msg),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isPlaying ? Icons.stop_circle : Icons.play_circle_fill,
                                        color: isMe ? Colors.white : Theme.of(context).colorScheme.primary,
                                        size: 28,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        isPlaying ? 'Playing Voice Note...' : 'Voice Note',
                                        style: TextStyle(
                                          color: isMe ? Colors.white : Theme.of(context).textTheme.bodyLarge?.color,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      msg.text,
                                      style: TextStyle(
                                        color: isMe ? Colors.white : Theme.of(context).textTheme.bodyLarge?.color,
                                        fontSize: 15,
                                      ),
                                    ),
                                    if (translated != null) ...[
                                      const Divider(height: 10),
                                      Text(
                                        translated.toString(),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontStyle: FontStyle.italic,
                                          color: isMe ? Colors.white70 : Theme.of(context).colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 4),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: isTranslating
                                          ? const SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(strokeWidth: 1.5),
                                            )
                                          : InkWell(
                                              onTap: () => _toggleTranslate(msg),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.translate,
                                                    size: 14,
                                                    color: isMe ? Colors.white70 : Theme.of(context).disabledColor,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    translated != null ? 'Hide' : 'Translate',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color: isMe ? Colors.white70 : Theme.of(context).disabledColor,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                    ),
                                  ],
                                ),
                            ),
                          ),
                          if (isLastSentByMe && msg.isRead)
                            Padding(
                              padding: const EdgeInsets.only(right: 6, bottom: 8),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.done_all, size: 14, color: Theme.of(context).colorScheme.primary),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Seen',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(context).colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
          ),
          if (!_isLoading && _partnerReplyCount == 0 && _mySentCount > 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: _isInitialLimitReached
                  ? Colors.amber.withValues(alpha: 0.18)
                  : Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
              child: Text(
                _isInitialLimitReached
                    ? 'Limit reached (3/3): You can send more messages once ${w.partner.handle} replies.'
                    : 'Initial messages: $_mySentCount of 3 sent — unlimited chat unlocks when ${w.partner.handle} replies.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _isInitialLimitReached ? Colors.orange.shade900 : Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: _isRecording
                      ? Colors.red
                      : (_isInitialLimitReached ? Colors.grey.shade300 : Theme.of(context).cardColor),
                  child: _isUploadingVoice
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : IconButton(
                          icon: Icon(
                            _isRecording ? Icons.stop : Icons.mic,
                            color: _isRecording
                                ? Colors.white
                                : (_isInitialLimitReached ? Colors.grey : Theme.of(context).colorScheme.primary),
                            size: 20,
                          ),
                          onPressed: _isInitialLimitReached ? null : _toggleVoiceRecording,
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    enabled: !_isInitialLimitReached,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: InputDecoration(
                      hintText: _isInitialLimitReached
                          ? 'Waiting for ${w.partner.handle} to reply...'
                          : (_isRecording ? 'Recording voice note... tap stop to send' : 'Write a message...'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(30),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: Theme.of(context).cardColor,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  backgroundColor: _isInitialLimitReached ? Colors.grey : const Color(0xFF3E2F2F),
                  child: IconButton(
                    icon: const Icon(Icons.send, color: Colors.white, size: 20),
                    onPressed: _isInitialLimitReached ? null : _sendMessage,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


class StatusViewerScreen extends StatefulWidget {
  final UserProfile currentProfile;
  final UserProfile owner;
  final List<StatusItem> statuses;
  final VoidCallback onDeleted;

  const StatusViewerScreen({
    super.key,
    required this.currentProfile,
    required this.owner,
    required this.statuses,
    required this.onDeleted,
  });

  @override
  State<StatusViewerScreen> createState() => _StatusViewerScreenState();
}

class _StatusViewerScreenState extends State<StatusViewerScreen> {
  int _index = 0;
  List<StatusViewerItem> _viewers = [];
  bool _loadingViewers = false;

  bool get _isMine => widget.owner.id == widget.currentProfile.id;
  StatusItem get _current => widget.statuses[_index];

  @override
  void initState() {
    super.initState();
    _onPageChanged(0);
  }

  Future<void> _onPageChanged(int idx) async {
    setState(() => _index = idx);
    final status = widget.statuses[idx];
    if (!_isMine) {
      try {
        await supabase.from('status_views').upsert({
          'status_id': status.id,
          'viewer_id': widget.currentProfile.id,
        });
      } catch (_) {}
    } else {
      await _loadViewersFor(status.id);
    }
  }

  Future<void> _loadViewersFor(String statusId) async {
    setState(() => _loadingViewers = true);
    try {
      final rows = await supabase
          .from('status_views')
          .select('viewer_id, viewed_at')
          .eq('status_id', statusId)
          .neq('viewer_id', widget.currentProfile.id)
          .order('viewed_at', ascending: false);

      final list = rows as List;
      if (list.isEmpty) {
        if (mounted) {
          setState(() {
            _viewers = [];
            _loadingViewers = false;
          });
        }
        return;
      }

      final ids = list.map((r) => (r as Map)['viewer_id'].toString()).toList();
      final pRows = await supabase.from('profiles').select().inFilter('id', ids);
      final pMap = <String, UserProfile>{};
      for (final p in (pRows as List)) {
        final up = UserProfile.fromMap(p as Map);
        pMap[up.id] = up;
      }

      final parsed = <StatusViewerItem>[];
      for (final r in list) {
        final rm = r as Map;
        final up = pMap[rm['viewer_id'].toString()];
        if (up != null) {
          parsed.add(StatusViewerItem(
            viewer: up,
            viewedAt: DateTime.tryParse((rm['viewed_at'] ?? '').toString())?.toLocal() ?? DateTime.now(),
          ));
        }
      }

      if (mounted) {
        setState(() {
          _viewers = parsed;
          _loadingViewers = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingViewers = false);
    }
  }

  Future<void> _deleteCurrentStatus() async {
    final target = _current;
    try {
      await supabase.from('statuses').delete().eq('id', target.id);
      widget.onDeleted();
      if (mounted) Navigator.pop(context);
    } catch (_) {}
  }

  void _showViewersSheet() {
    showModalBottomSheet(
      context: context,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Seen by ${_viewers.length} Partner${_viewers.length == 1 ? '' : 's'}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            if (_viewers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No partner has viewed this status yet.'),
              )
            else
              ..._viewers.map(
                (v) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ParleyAvatar(profile: v.viewer, radius: 20),
                  title: Text(v.viewer.handle, style: const TextStyle(fontWeight: FontWeight.bold)),
                  trailing: Text(v.timeAgo, style: const TextStyle(fontSize: 12)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = Color(int.parse(_current.bgColorHex.replaceFirst('#', '0xFF')));
    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            final width = MediaQuery.of(context).size.width;
            if (details.globalPosition.dx < width * 0.35) {
              if (_index > 0) _onPageChanged(_index - 1);
            } else {
              if (_index < widget.statuses.length - 1) {
                _onPageChanged(_index + 1);
              } else {
                Navigator.pop(context);
              }
            }
          },
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Row(
                  children: List.generate(
                    widget.statuses.length,
                    (i) => Expanded(
                      child: Container(
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: i <= _index ? Colors.white : Colors.white30,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ListTile(
                leading: ParleyAvatar(profile: widget.owner, radius: 20, showOnlineDot: false),
                title: Text(
                  _isMine ? 'My Status' : widget.owner.handle,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  _current.timeAgo,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_isMine)
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.white),
                        onPressed: _deleteCurrentStatus,
                      ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28.0),
                    child: Text(
                      _current.textContent,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
              if (_isMine)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.black38,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.visibility, size: 18),
                    label: Text(
                      _loadingViewers ? 'Loading views...' : 'Seen by ${_viewers.length}',
                    ),
                    onPressed: _showViewersSheet,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
