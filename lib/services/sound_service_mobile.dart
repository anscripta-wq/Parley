import 'package:flutter/services.dart';

void playWebChime() {
  SystemSound.play(SystemSoundType.click);
}

void playWebRing() {
  SystemSound.play(SystemSoundType.alert);
}
