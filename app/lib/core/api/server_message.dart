import 'dart:convert';

import 'package:dio/dio.dart';

import '../server/app_version.dart';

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

  /// Whether the app itself gave the request up, or never sent it.
  bool get isCancelled => type == DioExceptionType.cancel;
}

/// The server does not work with an app as old as this one, and did nothing. The client tells `TooOld`, which takes the
/// whole app over. So for the caller this is a request that was never sent: it shows no words, takes nothing back that
/// can be sent later, and does not end the session.
final class TooOldAnswer extends NoAnswer {
  TooOldAnswer(RequestOptions sent, this.needed) : super(sent, DioExceptionType.cancel);

  /// The oldest version that the server works with.
  final String needed;
}

/// The password was right, and nobody is signed in yet: the member has two-step sign-in on, and a code is needed. The
/// generated client takes only the answer that starts a session, so this one comes as a failure.
///
/// The [proof] is for `Session.completeSignIn` alone. Keep it in the state of the screen and nowhere else: it goes when
/// the step is over.
final class SecondStepNeeded extends RequestFailure {
  SecondStepNeeded(super.sent, this.proof) : super._(type: DioExceptionType.badResponse, message: 'a code is needed');

  final String proof;
}

/// The [RequestFailure] for what dio reports.
Future<RequestFailure> requestFailure(DioException error) async {
  if (error is RequestFailure) return error;
  final sent = error.requestOptions;
  final answer = error.response;
  final status = answer?.statusCode;
  if (answer == null || status == null) return NoAnswer(sent, error.type);
  return switch (await _json(answer.data)) {
    {'code': 'app_too_old', 'minimum_app_version': final String needed} when status == 426 && isVersion(needed) =>
      TooOldAnswer(sent, needed),
    {'code': 'second_step_needed', 'proof': final String proof} when status == 202 => SecondStepNeeded(sent, proof),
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
