/// Platform-specific NTP client (UDP on IO, HTTP on Web/WASM).
library;

export 'ntp_client_io.dart' if (dart.library.js_interop) 'ntp_client_web.dart';
