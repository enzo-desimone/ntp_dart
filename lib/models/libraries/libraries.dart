/// Former location of the platform clients.
///
/// Kept so that imports written for versions before 1.6.0 keep compiling.
@Deprecated(
  'Import package:ntp_dart/ntp_dart.dart instead. '
  'This library will be removed in 2.0.0.',
)
library;

export 'package:ntp_dart/src/clients/ntp_base.dart';
export 'package:ntp_dart/src/clients/ntp_client.dart';
