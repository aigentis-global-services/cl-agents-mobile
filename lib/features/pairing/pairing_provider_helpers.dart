part of 'pairing_provider.dart';

String _friendlyErrorMessage(Object error) {
  final message = error.toString();
  final failure = transportFailure(error);
  if (failure == TransportFailure.unreachable ||
      message.contains('SocketException') ||
      message.contains('Connection refused') ||
      message.contains('Network is unreachable') ||
      message.contains('No route to host') ||
      message.contains('Failed to connect')) {
    return activeL10n.pairingErrorRelayUnreachable;
  }
  if (error is PairingAuthException) {
    return activeL10n.pairingErrorRelayAuthRejected;
  }
  if (error is StateError ||
      message.contains('Null check operator used on a null value')) {
    return activeL10n.pairingErrorInternal;
  }
  if (failure == TransportFailure.insecure ||
      message.contains('HandshakeException') ||
      message.contains('CERTIFICATE_VERIFY_FAILED')) {
    return activeL10n.pairingErrorSecureConnection;
  }
  if (failure == TransportFailure.timedOut ||
      message.contains('TimeoutException') ||
      message.contains('timed out')) {
    return activeL10n.pairingErrorConnectionTimedOut;
  }
  return activeL10n.pairingErrorConnectionFailed;
}

void _validateRelayUrl(String url) {
  final uri = Uri.parse(url);

  if (!kDebugMode && uri.scheme != 'https') {
    throw const FormatException('Relay URL must use HTTPS');
  }
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    throw FormatException('Invalid URL scheme: ${uri.scheme}');
  }

  final host = uri.host.toLowerCase();
  if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
    if (!kDebugMode) {
      throw const FormatException('Relay URL cannot target localhost');
    }
    return;
  }

  final ip = Uri.tryParse('http://$host')?.host ?? host;
  if (_isPrivateHost(ip)) {
    throw const FormatException(
      'Relay URL cannot target private network addresses',
    );
  }
}

bool _isPrivateHost(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  final octets = parts.map(int.tryParse).toList();
  if (octets.any((o) => o == null)) return false;

  final a = octets[0]!;
  final b = octets[1]!;

  if (a == 10) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  if (a == 192 && b == 168) return true;
  if (a == 169 && b == 254) return true;
  return false;
}
