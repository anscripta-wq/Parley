import 'dart:js_interop';

@JS('eval')
external void _jsEval(String code);

void playWebChime() {
  try {
    _jsEval(
      "var c=new(window.AudioContext||window.webkitAudioContext)();"
      "[523.25,659.25,783.99,987.77].forEach(function(f,i){"
      "var o=c.createOscillator(),g=c.createGain();"
      "o.type='sine';"
      "o.frequency.setValueAtTime(f,c.currentTime+i*0.075);"
      "g.gain.setValueAtTime(0.001,c.currentTime+i*0.075);"
      "g.gain.linearRampToValueAtTime(0.18,c.currentTime+i*0.075+0.02);"
      "g.gain.exponentialRampToValueAtTime(0.0008,c.currentTime+i*0.075+0.42);"
      "o.connect(g);g.connect(c.destination);"
      "o.start(c.currentTime+i*0.075);o.stop(c.currentTime+i*0.075+0.45);"
      "});"
    );
  } catch (_) {}
}

void playWebRing() {
  try {
    _jsEval(
      "var c=new(window.AudioContext||window.webkitAudioContext)();"
      "[587.33,739.99,880.00,1174.66,880.00,1174.66].forEach(function(f,i){"
      "var o=c.createOscillator(),g=c.createGain();"
      "o.type='triangle';"
      "o.frequency.setValueAtTime(f,c.currentTime+i*0.13);"
      "g.gain.setValueAtTime(0.001,c.currentTime+i*0.13);"
      "g.gain.linearRampToValueAtTime(0.22,c.currentTime+i*0.13+0.02);"
      "g.gain.exponentialRampToValueAtTime(0.0008,c.currentTime+i*0.13+0.36);"
      "o.connect(g);g.connect(c.destination);"
      "o.start(c.currentTime+i*0.13);o.stop(c.currentTime+i*0.13+0.38);"
      "});"
    );
  } catch (_) {}
}
