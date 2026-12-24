// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'items_client.dart';

// dart format off

// **************************************************************************
// RetrofitGenerator
// **************************************************************************

// ignore_for_file: type=lint
// ignore_for_file: unnecessary_brace_in_string_interps,no_leading_underscores_for_local_identifiers,unused_element,unnecessary_string_interpolations,unused_element_parameter,avoid_unused_constructor_parameters,unreachable_from_main,avoid_redundant_argument_values

class _ItemsClient extends ItemsClient {
  _ItemsClient._(this._dio, Dio _transport, {this.baseUrl, this.errorLogger})
    : super._(_transport);

  final Dio _dio;

  String? baseUrl;

  final ParseErrorLogger? errorLogger;

  @override
  Future<Items> listItems({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required String placeId,
    String? cursor,
    int? limit,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{
      r'cursor': cursor,
      r'limit': limit,
    };
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{r'Accept': 'application/json'};
    _headers.removeWhere((k, v) => v == null);
    const Map<String, dynamic>? _data = null;
    final _options = _setStreamType<Items>(
      Options(method: 'GET', headers: _headers, extra: _extra)
          .compose(
            _dio.options,
            '/api/v1/places/${placeId}/items',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late Items _value;
    try {
      _value = Items.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  @override
  Future<Item> createItem({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required CreateItemRequest body,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{
      r'Accept': 'application/json',
      r'Content-Type': 'application/json',
    };
    _headers.removeWhere((k, v) => v == null);
    final _data = <String, dynamic>{};
    _data.addAll(body.toJson());
    final _options = _setStreamType<Item>(
      Options(
            method: 'POST',
            headers: _headers,
            extra: _extra,
            contentType: 'application/json',
          )
          .compose(
            _dio.options,
            '/api/v1/items',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late Item _value;
    try {
      _value = Item.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  @override
  Future<Item> getItem({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required String itemId,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{r'Accept': 'application/json'};
    _headers.removeWhere((k, v) => v == null);
    const Map<String, dynamic>? _data = null;
    final _options = _setStreamType<Item>(
      Options(method: 'GET', headers: _headers, extra: _extra)
          .compose(
            _dio.options,
            '/api/v1/items/${itemId}',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late Item _value;
    try {
      _value = Item.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  @override
  Future<void> deleteItem({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required String itemId,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{r'Accept': 'application/json'};
    _headers.removeWhere((k, v) => v == null);
    const Map<String, dynamic>? _data = null;
    final _options = _setStreamType<void>(
      Options(method: 'DELETE', headers: _headers, extra: _extra)
          .compose(
            _dio.options,
            '/api/v1/items/${itemId}',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    await _dio.fetch<void>(_options);
  }

  @override
  Future<Item> updateItem({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required String itemId,
    required UpdateItemRequest body,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{
      r'Accept': 'application/json',
      r'Content-Type': 'application/json',
    };
    _headers.removeWhere((k, v) => v == null);
    final _data = <String, dynamic>{};
    _data.addAll(body.toJson());
    final _options = _setStreamType<Item>(
      Options(
            method: 'PATCH',
            headers: _headers,
            extra: _extra,
            contentType: 'application/json',
          )
          .compose(
            _dio.options,
            '/api/v1/items/${itemId}',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late Item _value;
    try {
      _value = Item.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  @override
  Future<Item> moveItem({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required String itemId,
    required MoveItemRequest body,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{
      r'Accept': 'application/json',
      r'Content-Type': 'application/json',
    };
    _headers.removeWhere((k, v) => v == null);
    final _data = <String, dynamic>{};
    _data.addAll(body.toJson());
    final _options = _setStreamType<Item>(
      Options(
            method: 'PUT',
            headers: _headers,
            extra: _extra,
            contentType: 'application/json',
          )
          .compose(
            _dio.options,
            '/api/v1/items/${itemId}/place',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late Item _value;
    try {
      _value = Item.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  @override
  Future<Item> changeItemQuantity({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required String itemId,
    required ChangeItemQuantityRequest body,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{
      r'Accept': 'application/json',
      r'Content-Type': 'application/json',
    };
    _headers.removeWhere((k, v) => v == null);
    final _data = <String, dynamic>{};
    _data.addAll(body.toJson());
    final _options = _setStreamType<Item>(
      Options(
            method: 'POST',
            headers: _headers,
            extra: _extra,
            contentType: 'application/json',
          )
          .compose(
            _dio.options,
            '/api/v1/items/${itemId}/quantity-changes',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late Item _value;
    try {
      _value = Item.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  @override
  Future<void> removeItemPicture({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required String itemId,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{r'Accept': 'application/json'};
    _headers.removeWhere((k, v) => v == null);
    const Map<String, dynamic>? _data = null;
    final _options = _setStreamType<void>(
      Options(method: 'DELETE', headers: _headers, extra: _extra)
          .compose(
            _dio.options,
            '/api/v1/items/${itemId}/picture',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    await _dio.fetch<void>(_options);
  }

  @override
  Future<SearchResults> searchThings({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
    required String q,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{r'q': q};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{r'Accept': 'application/json'};
    _headers.removeWhere((k, v) => v == null);
    const Map<String, dynamic>? _data = null;
    final _options = _setStreamType<SearchResults>(
      Options(method: 'GET', headers: _headers, extra: _extra)
          .compose(
            _dio.options,
            '/api/v1/search',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late SearchResults _value;
    try {
      _value = SearchResults.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  @override
  Future<ExpiringItems> listExpiringItems({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{r'Accept': 'application/json'};
    _headers.removeWhere((k, v) => v == null);
    const Map<String, dynamic>? _data = null;
    final _options = _setStreamType<ExpiringItems>(
      Options(method: 'GET', headers: _headers, extra: _extra)
          .compose(
            _dio.options,
            '/api/v1/expiring-items',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late ExpiringItems _value;
    try {
      _value = ExpiringItems.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  @override
  Future<LowItems> listLowItems({
    Map<String, Object?> extra = const {
      "openapi.servers": [
        {"url": "/"},
      ],
      "openapi.security": [
        {"sessionCookie": []},
      ],
      "openapi.securitySchemes": {
        "sessionCookie": {
          "type": "apiKey",
          "name": "__Host-homeganizr_session",
          "in": "cookie",
          "description": "The session cookie set by confirmHousehold and signIn. It is HttpOnly and is renewed on use. A request without a valid one is answered 401 with code not_signed_in. Its name is __Host-homeganizr_session, a name browsers accept only with Secure, path / and no Domain, so a sibling subdomain cannot set it. On a deployment that turns the Secure attribute off (session.cookie-secure, plain-HTTP development only) it is homeganizr_session instead. The server reads only the name that matches its setting.",
        },
      },
    },
    CancelToken? cancelToken,
    Options? options,
  }) async {
    final _extra = <String, dynamic>{};
    _extra.addAll(extra);
    final queryParameters = <String, dynamic>{};
    queryParameters.removeWhere((k, v) => v == null);
    final _headers = <String, dynamic>{r'Accept': 'application/json'};
    _headers.removeWhere((k, v) => v == null);
    const Map<String, dynamic>? _data = null;
    final _options = _setStreamType<LowItems>(
      Options(method: 'GET', headers: _headers, extra: _extra)
          .compose(
            _dio.options,
            '/api/v1/low-items',
            queryParameters: queryParameters,
            data: _data,
            cancelToken: cancelToken,
          )
          .copyWith(baseUrl: _combineBaseUrls(_dio.options.baseUrl, baseUrl)),
    );
    final _result = await _dio.fetch<Map<String, Object?>>(_options);
    late LowItems _value;
    try {
      _value = LowItems.fromJson(_result.data!);
    } on Object catch (e, s) {
      errorLogger?.logError(e, s, _options, response: _result);
      rethrow;
    }
    return _value;
  }

  RequestOptions _setStreamType<T>(RequestOptions requestOptions) {
    if (T != dynamic &&
        !(requestOptions.responseType == ResponseType.bytes ||
            requestOptions.responseType == ResponseType.stream)) {
      if (T == String) {
        requestOptions.responseType = ResponseType.plain;
      } else {
        requestOptions.responseType = ResponseType.json;
      }
    }
    return requestOptions;
  }

  String _combineBaseUrls(String dioBaseUrl, String? baseUrl) {
    if (baseUrl == null || baseUrl.trim().isEmpty) {
      return dioBaseUrl;
    }

    final url = Uri.parse(baseUrl);

    if (url.isAbsolute) {
      return url.toString();
    }

    return Uri.parse(dioBaseUrl).resolveUri(url).toString();
  }
}

// dart format on
