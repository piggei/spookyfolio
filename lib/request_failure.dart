// Semantic diagnostics shared by the connection and authentication clients.
enum RequestFailureKind {
  invalidAddress,
  missingToken,
  invalidToken,
  registrationUnavailable,
  http,
  contentType,
  responseSize,
  invalidResponse,
  invalidJson,
  timeout,
  tls,
  network,
  unexpected,
  storage,
  signIn,
}

class RequestFormatException extends FormatException {
  const RequestFormatException(this.kind, String message) : super(message);

  final RequestFailureKind kind;
}
