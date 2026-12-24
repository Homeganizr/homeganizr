import 'dart:convert';

import 'package:dio/dio.dart';

/// Why a request brought no answer to use. The generated client throws nothing else for a refusal or a lost connection.
///
/// Every kind is a [DioException], because dio passes only that type on. None of them holds the request's or the
/// answer's body: a body can hold a password, and an exception can end up in a log.
sealed class RequestFailure extends DioException {
  RequestFailure._(RequestOptions sent, {super.type, super.message})
    : super(
        requestOptions: RequestOptions(method: sent.method, path: sent.path),
      );
}

/// An answer that the server made itself. Its [text] is already in the person's language.
///
/// A 4xx is a refusal made on purpose for the person, not a bug: see [isExpectedRefusal].
final class ServerMessage extends RequestFailure {
  ServerMessage(super.sent, {required this.text, required this.status, this.code, this.field})
    : super._(type: DioExceptionType.badResponse, message: 'refused ($status${code == null ? '' : ', $code'})');

  final String text;
  final int status;

  /// The contract's stable error code.
  final String? code;

  /// The path of the schedule field that is wrong, on a schedule's refusal.
  final String? field;

  bool get isExpectedRefusal => status >= 400 && status < 500;
}

/// An answer without the contract's error shape, for example from something in front of the server.
final class UnexpectedAnswer extends RequestFailure {
  UnexpectedAnswer(super.sent, this.status)
    : super._(type: DioExceptionType.badResponse, message: 'unexpected answer ($status)');

  final int status;
}

/// No answer: no connection, a timeout, or a request that the app cancelled.
final class NoAnswer extends RequestFailure {
  NoAnswer(super.sent, DioExceptionType type) : super._(type: type, message: 'no answer (${type.name})');

  bool get isCancelled => type == DioExceptionType.cancel;
}

/// The [RequestFailure] for what dio reports.
Future<RequestFailure> requestFailure(DioException error) async {
  if (error is RequestFailure) return error;
  final sent = error.requestOptions;
  final answer = error.response;
  final status = answer?.statusCode;
  if (answer == null || status == null) return NoAnswer(sent, error.type);
  return switch (await _json(answer.data)) {
    {'message': final String text} && final body => ServerMessage(
      sent,
      text: text,
      status: status,
      code: switch (body['code']) {
        final String code => code,
        _ => null,
      },
      field: switch (body['field']) {
        final String field => field,
        _ => null,
      },
    ),
    _ => UnexpectedAnswer(sent, status),
  };
}

/// The object in an answer's body. A request for a picture gets its refusal as bytes, not as decoded JSON.
Future<Map<String, Object?>?> _json(Object? data) async {
  try {
    final decoded = switch (data) {
      ResponseBody(:final stream) => jsonDecode(await utf8.decodeStream(stream)),
      final String text => jsonDecode(text),
      _ => data,
    };
    return decoded is Map<String, Object?> ? decoded : null;
  } on Exception {
    return null;
  }
}
