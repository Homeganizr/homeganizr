/// What stands at an address that a member typed.
enum ServerAnswer {
  /// A Homeganizr server.
  ready,

  /// Nothing answered: a wrong name, a server that is off, a phone without a connection.
  none,

  /// The certificate is not one that the phone trusts.
  untrusted,

  /// It sends on to another address. The app never follows: the member has to type that one.
  elsewhere,

  /// Something answers that is not Homeganizr.
  other,

  /// A server is there, but it cannot answer now (5xx).
  notReady,
}

/// Asks the server at an origin whether it is one.
typedef CheckServer = Future<ServerAnswer> Function(String origin);
