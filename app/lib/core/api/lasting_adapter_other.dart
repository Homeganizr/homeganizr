import 'package:dio/dio.dart';

/// Only a page in a browser can close under a request.
HttpClientAdapter lastingAdapter(HttpClientAdapter other) => other;
