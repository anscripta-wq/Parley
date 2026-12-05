import 'sys_notif_mobile.dart' if (dart.library.js_interop) 'sys_notif_web.dart';

class SystemNotificationService {
  SystemNotificationService._();

  static void requestPermission() => requestSystemNotificationPermission();

  static void showOutsidePopup({required String title, required String body}) {
    showSystemPopupNotification(title, body);
  }
}
