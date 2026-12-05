import 'dart:async';
import 'package:flutter/services.dart';
import 'sound_service_mobile.dart' if (dart.library.js_interop) 'sound_service_web.dart';

class SoundService {
  static Timer? _ringtoneTimer;

  static void playMessageChime() {
    HapticFeedback.mediumImpact();
    playWebChime();
  }

  static void playMatchRing() {
    HapticFeedback.heavyImpact();
    playWebRing();
  }

  static void startIncomingRingtone() {
    stopIncomingRingtone();
    playMatchRing();
    _ringtoneTimer = Timer.periodic(const Duration(milliseconds: 2400), (_) {
      playMatchRing();
    });
  }

  static void stopIncomingRingtone() {
    _ringtoneTimer?.cancel();
    _ringtoneTimer = null;
  }
}
