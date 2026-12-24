import 'server_check.dart';

/// The browser is on its server already.
Future<ServerAnswer> checkServer(String origin) async => ServerAnswer.ready;
