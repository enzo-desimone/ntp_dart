/// Typed errors raised by `ntp_dart`.
library;

import 'dart:async';

/// Base class of every error raised by `ntp_dart`.
///
/// It implements [Exception], so `on Exception catch` handlers written for
/// earlier versions keep working. When the failure wraps a lower-level error
/// (for example a `SocketException` or a [FormatException]), that error is
/// available as [cause].
class NtpException implements Exception {
  /// Creates an [NtpException] with a human-readable [message].
  const NtpException(this.message, {this.cause});

  /// Description of what went wrong.
  final String message;

  /// The underlying error, if any.
  final Object? cause;

  @override
  String toString() => cause == null
      ? 'NtpException: $message'
      : 'NtpException: $message ($cause)';
}

/// Thrown when a time source does not answer within the configured timeout.
///
/// It also implements [TimeoutException], so `on TimeoutException` handlers
/// keep matching on every platform.
class NtpTimeoutException extends NtpException implements TimeoutException {
  /// Creates an [NtpTimeoutException] for an operation limited to [duration].
  const NtpTimeoutException(super.message, {this.duration, super.cause});

  @override
  final Duration? duration;
}

/// Thrown when the server answers with a Kiss-o'-Death packet (RFC 5905 §7.4).
///
/// A kiss code means the server refuses to serve this client: the client must
/// stop querying it (`DENY`, `RSTR`) or slow down (`RATE`).
class NtpKissOfDeathException extends NtpException {
  /// Creates an [NtpKissOfDeathException] for the given kiss [code].
  NtpKissOfDeathException(this.code)
      : super("NTP server returned Kiss-o'-Death (KoD) code: $code");

  /// The four-character kiss code, for example `RATE`, `DENY` or `RSTR`.
  final String code;
}
