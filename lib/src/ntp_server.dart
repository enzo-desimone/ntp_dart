/// Curated public NTP servers.
library;

/// Curated list of public NTP servers.
enum NtpServer {
  /// Google Public NTP (`time.google.com`).
  google('time.google.com'),

  /// Cloudflare NTP (`time.cloudflare.com`).
  cloudflare('time.cloudflare.com'),

  /// Meta / Facebook NTP (`time.facebook.com`).
  facebook('time.facebook.com'),

  /// Microsoft Windows NTP (`time.windows.com`).
  microsoft('time.windows.com'),

  /// Apple NTP (`time.apple.com`).
  apple('time.apple.com'),

  /// NIST Internet Time Service (`time.nist.gov`).
  nist('time.nist.gov'),

  /// NTP Pool Project (`pool.ntp.org`).
  pool('pool.ntp.org');

  const NtpServer(this.host);

  /// The hostname of the NTP server.
  final String host;

  /// The hostname of the NTP server.
  @Deprecated('This is a hostname, not a URL. Use host instead.')
  String get url => host;
}
