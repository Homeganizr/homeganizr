import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/api/gen/homeganizr_api.dart';
import '../../core/query/write.dart';
import 'agent_tokens_query.dart';

part 'token_writes.g.dart';

@Riverpod(keepAlive: true)
TokenWrites tokenWrites(Ref ref) => TokenWrites(ref);

/// What a member does with their own agent tokens.
class TokenWrites {
  TokenWrites(this._ref);
  final Ref _ref;

  /// Creates a token. The outcome holds its secret, which the server never gives again: hand it to the widget that
  /// shows it and to nothing else, and never turn the outcome's data or [request] into text.
  Future<Outcome<CreatedAgentToken>> create(CreateAgentTokenRequest request) =>
      write(_ref, (api) => api.agents.createAgentToken(body: request), after: (_) => _rereadTokens(), busyWords: true);

  /// A token that has gone already counts as revoked.
  Future<Outcome<void>> revoke(String id) =>
      writeDelete(_ref, (api) => api.agents.revokeAgentToken(agentTokenId: id), after: _rereadTokens, busyWords: true);

  void _rereadTokens() => _ref.read(agentTokenListProvider.notifier).reread();
}
