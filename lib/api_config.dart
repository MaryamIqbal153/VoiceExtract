import 'package:flutter/foundation.dart' show kIsWeb;

class ApiConfig {
  // Optional: start the app with
  //   --dart-define=API_URL=https://xxxx.trycloudflare.com
  // to talk to a remote server (for example the Kaggle GPU demo).
  static const String _overrideUrl = String.fromEnvironment('API_URL');

  static String get baseUrl {
    if (_overrideUrl.isNotEmpty) {
      return _overrideUrl.endsWith('/')
          ? _overrideUrl.substring(0, _overrideUrl.length - 1)
          : _overrideUrl;
    }
    if (kIsWeb) {
      return 'http://localhost:8000';
    } else {
      return 'http://10.0.2.2:8000'; // Android emulator
    }
  }
}