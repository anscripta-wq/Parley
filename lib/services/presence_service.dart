import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_client.dart';

class PresenceService {
  PresenceService._();

  static final ValueNotifier<Set<String>> onlineUserIds = ValueNotifier<Set<String>>({});
  static RealtimeChannel? _channel;
  static String? _trackedUserId;

  static Future<void> startTracking(String userId) async {
    if (_trackedUserId == userId && _channel != null) return;
    await stopTracking();
    _trackedUserId = userId;

    final ch = supabase.channel(
      'parley_online_presence',
      opts: const RealtimeChannelConfig(self: true),
    );

    void syncOnline() {
      try {
        final states = ch.presenceState();
        final ids = <String>{};
        for (final entry in states) {
          for (final p in entry.presences) {
            final uid = p.payload['user_id']?.toString();
            if (uid != null && uid.isNotEmpty) ids.add(uid);
          }
        }
        onlineUserIds.value = ids;
      } catch (_) {}
    }

    ch
        .onPresenceSync((_) => syncOnline())
        .onPresenceJoin((_) => syncOnline())
        .onPresenceLeave((_) => syncOnline())
        .subscribe((status, [_]) async {
          if (status == RealtimeSubscribeStatus.subscribed) {
            await ch.track({
              'user_id': userId,
              'online_at': DateTime.now().toUtc().toIso8601String(),
            });
          }
        });

    _channel = ch;
  }

  static Future<void> stopTracking() async {
    try {
      if (_channel != null) {
        await _channel!.untrack();
        await supabase.removeChannel(_channel!);
      }
    } catch (_) {}
    _channel = null;
    _trackedUserId = null;
  }
}
