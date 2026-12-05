import 'dart:js_interop';

@JS('eval')
external void _jsEval(String code);

String _esc(String s) => s
    .replaceAll('\\', '\\\\')
    .replaceAll("'", "\\'")
    .replaceAll('\n', ' ')
    .replaceAll('\r', ' ');

void requestSystemNotificationPermission() {
  try {
    _jsEval("if ('Notification' in window && Notification.permission === 'default') { Notification.requestPermission(); }");
  } catch (_) {}
}

void showSystemPopupNotification(String title, String body) {
  try {
    final t = _esc(title);
    final b = _esc(body);
    _jsEval(
      "if ('Notification' in window) {"
      "  if (Notification.permission === 'granted') {"
      "    new Notification('$t', { body: '$b', icon: 'icons/Icon-192.png' });"
      "  } else if (Notification.permission === 'default') {"
      "    Notification.requestPermission().then(function(p){ if (p === 'granted') new Notification('$t', { body: '$b', icon: 'icons/Icon-192.png' }); });"
      "  }"
      "}",
    );
  } catch (_) {}
}
