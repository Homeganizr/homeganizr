// Lets the generated API client ignore a field that it does not know, so that an installed app goes on reading the
// answers and the live messages of a newer server. `mise run app:generate` runs it after swagger_parser, which refuses
// such a field in a shape with `additionalProperties: false` and has no setting for it. What the client sends stays the
// same: a field that it does not know is dropped, not sent back.
import 'dart:io';

const _client = 'lib/core/api/gen';
const _refuses = 'disallowUnrecognizedKeys: true';
const _ignores = 'disallowUnrecognizedKeys: false';

void main() {
  var changed = 0;
  for (final file in Directory(_client).listSync(recursive: true).whereType<File>()) {
    // build_runner makes these from the others, in the next step.
    if (!file.path.endsWith('.dart') || file.path.endsWith('.g.dart') || file.path.endsWith('.freezed.dart')) continue;
    final source = file.readAsStringSync();
    if (!source.contains(_refuses)) continue;
    file.writeAsStringSync(source.replaceAll(_refuses, _ignores));
    changed++;
  }
  // The contract has closed shapes, so the generator now writes something else.
  if (changed == 0) {
    stderr.writeln('No "$_refuses" in $_client: see whether swagger_parser still refuses unknown fields.');
    exit(1);
  }
}
