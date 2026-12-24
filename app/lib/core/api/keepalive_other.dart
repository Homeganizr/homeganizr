import 'package:dio/dio.dart';

/// A phone has no page that closes under a request.
HttpClientAdapter withKeepalive(HttpClientAdapter usual) => usual;
