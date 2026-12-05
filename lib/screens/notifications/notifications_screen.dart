import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/app_models.dart';
import '../../services/supabase_client.dart';
import '../messages/messages_screen.dart';
import '../partners/partners_screen.dart';

class NotificationBellButton extends StatefulWidget {
  final UserProfile currentProfile;
  const NotificationBellButton({super.key, required this.currentProfile});

  @override
  State<NotificationBellButton> createState() => _NotificationBellButtonState();
}

class _NotificationBellButtonState extends State<NotificationBellButton> {
  int _unread = 0;
  RealtimeChannel? _channel;

  @override
  void initState() {
    super.initState();
    _loadCount();
    final myId = widget.currentProfile.id;
    _channel = supabase
        .channel('notif_bell_$myId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'notifications',
          callback: (payload) {
            final row = payload.newRecord.isNotEmpty ? payload.newRecord : payload.oldRecord;
            if (row['user_id'] == myId) _loadCount();
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    if (_channel != null) supabase.removeChannel(_channel!);
    super.dispose();
  }

  Future<void> _loadCount() async {
    try {
      final rows = await supabase
          .from('notifications')
          .select('id')
          .eq('user_id', widget.currentProfile.id)
          .eq('is_read', false);
      if (mounted) setState(() => _unread = (rows as List).length);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Notifications',
      icon: _unread > 0
          ? Badge(label: Text('$_unread'), child: const Icon(Icons.notifications_outlined))
          : const Icon(Icons.notifications_outlined),
      onPressed: () async {
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => NotificationsScreen(currentProfile: widget.currentProfile),
          ),
        );
        _loadCount();
      },
    );
  }
}

class NotificationsScreen extends StatefulWidget {
  final UserProfile currentProfile;
  const NotificationsScreen({super.key, required this.currentProfile});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _isLoading = true;
  List<NotificationItem> _items = [];

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    try {
      final rows = await supabase
          .from('notifications')
          .select()
          .eq('user_id', widget.currentProfile.id)
          .order('created_at', ascending: false)
          .limit(60);
      if (mounted) {
        setState(() {
          _items = (rows as List).map((r) => NotificationItem.fromMap(r as Map)).toList();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _markAllRead() async {
    try {
      await supabase
          .from('notifications')
          .update({'is_read': true})
          .eq('user_id', widget.currentProfile.id)
          .eq('is_read', false);
      if (mounted) {
        setState(() {
          for (final item in _items) {
            item.isRead = true;
          }
        });
      }
    } catch (_) {}
  }

  IconData _iconForType(String type) {
    switch (type) {
      case 'like':
        return Icons.favorite;
      case 'comment':
        return Icons.chat_bubble;
      case 'follow':
        return Icons.person_add;
      case 'message':
        return Icons.mail;
      case 'new_post':
        return Icons.auto_stories;
      default:
        return Icons.notifications;
    }
  }

  Color _colorForType(String type, BuildContext context) {
    switch (type) {
      case 'like':
        return Colors.redAccent;
      case 'follow':
        return Colors.teal;
      case 'message':
        return Colors.indigo;
      default:
        return Theme.of(context).colorScheme.primary;
    }
  }

  Future<void> _onTapNotification(NotificationItem item) async {
    if (!item.isRead) {
      setState(() => item.isRead = true);
      supabase.from('notifications').update({'is_read': true}).eq('id', item.id).then((_) {});
    }
    if (item.actorId == null || item.actorId!.isEmpty) return;
    try {
      final pRow = await supabase.from('profiles').select().eq('id', item.actorId!).maybeSingle();
      if (pRow == null || !mounted) return;
      final actor = UserProfile.fromMap(pRow);
      if (item.type == 'message') {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChatScreen(currentProfile: widget.currentProfile, partner: actor),
          ),
        );
      } else {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PartnerDetailScreen(currentProfile: widget.currentProfile, partner: actor),
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          if (_items.any((n) => !n.isRead))
            TextButton(onPressed: _markAllRead, child: const Text('Mark all read')),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24.0),
                    child: Text(
                      'No notifications yet.\nWhen someone likes your post, follows you, or sends a letter, it appears here!',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadNotifications,
                  child: ListView.separated(
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final n = _items[index];
                      return ListTile(
                        tileColor: n.isRead
                            ? null
                            : Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
                        leading: CircleAvatar(
                          backgroundColor: _colorForType(n.type, context).withValues(alpha: 0.15),
                          child: Icon(_iconForType(n.type), color: _colorForType(n.type, context), size: 20),
                        ),
                        title: Text(
                          n.summaryText,
                          style: TextStyle(
                            fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (n.previewText != null && n.previewText!.isNotEmpty && n.type != 'follow')
                              Padding(
                                padding: const EdgeInsets.only(top: 2.0),
                                child: Text(
                                  '"${n.previewText}"',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 12),
                                ),
                              ),
                            Text(n.timeAgo, style: TextStyle(fontSize: 11, color: Theme.of(context).disabledColor)),
                          ],
                        ),
                        onTap: () => _onTapNotification(n),
                      );
                    },
                  ),
                ),
    );
  }
}
