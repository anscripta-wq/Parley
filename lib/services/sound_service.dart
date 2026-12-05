import 'package:flutter/services.dart';
import 'sound_service_mobile.dart' if (dart.library.js_interop) 'sound_service_web.dart';

class SoundService {
  static void playMessageChime() {
    HapticFeedback.mediumImpact();
    playWebChime();
  }

  static void playMatchRing() {
    HapticFeedback.heavyImpact();
    playWebRing();
  }
}
