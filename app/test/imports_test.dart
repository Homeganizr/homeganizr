import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The rules under "Layout" in `app/README.md`. A file that may break one stands here with its reason, and goes from
/// here when it no longer breaks it.
const _allowed = {
  // The one place where the routes of the features are joined.
  'lib/core/routing/router.dart -> lib/features/auth/routes.dart',
  'lib/core/routing/router.dart -> lib/features/components_sheet/routes.dart',
  'lib/core/routing/router.dart -> lib/features/house/routes.dart',
  'lib/core/routing/router.dart -> lib/features/tasks/routes.dart',
  'lib/core/routing/router.dart -> lib/features/things/routes.dart',
  'lib/core/routing/router.dart -> lib/shell/not_found_screen.dart',
  // The confirmation dialog around a write, and the design's colour for a member of the contract. design/ may not know
  // core/, so they stand here.
  'lib/core/query/confirm_write.dart -> lib/design/design.dart',
  'lib/core/household/member_color.dart -> lib/design/design.dart',
  // The page of the gate, before any screen: who is signed in is not known yet.
  'lib/core/routing/placeholder.dart -> lib/design/design.dart',
  // The frame moves the focus and has to know whether the keyboard was used. No screen needs these parts.
  'lib/shell/route_change.dart -> lib/design/base/input_modality.dart',
  'lib/shell/route_change.dart -> lib/design/base/page_text.dart',
  // A picture that was not sent is said on every screen, wherever the person has gone since.
  'lib/shell/notes/picture_slot.dart -> lib/features/things/pictures/pictures.dart',
  'lib/shell/notes/picture_slot.dart -> lib/features/things/pictures/unsent.dart',
  // The place choice serves every feature.
  'lib/features/tasks/editor/places_field.dart -> lib/features/things/place_picker/place_picker.dart',
  // The items that a task needs, in its editor, and the tasks of an item or of a place, on its page.
  'lib/features/tasks/editor/editor_form.dart -> lib/features/things/item_picker/items_field.dart',
  'lib/features/things/item_form.dart -> lib/features/tasks/thing_tasks.dart',
  'lib/features/things/place_screen.dart -> lib/features/tasks/place_tasks.dart',
  'lib/features/tasks/editor/places_field.dart -> lib/features/things/items/row_focus.dart',
  'lib/features/tasks/editor/steps_field.dart -> lib/features/things/items/row_focus.dart',
  // The rules for a password are the same at sign-in and in House.
  'lib/features/house/password_again.dart -> lib/features/auth/password.dart',
};

final _import = RegExp(r'''^(?:import|export|part)\s+['"]([^'"]+)['"]''', multiLine: true);

/// The file that [uri] names in [path], such as `lib/core/api/api.dart`, or the package's address as it is.
String _target(String path, String uri) => uri.startsWith('package:homeganizr/')
    ? uri.replaceFirst('package:homeganizr', 'lib')
    : uri.contains(':')
    ? uri
    : Uri.parse(path).resolve(uri).path;

/// `core`, `design`, `shell`, `features/<area>`, or null for a file directly in `lib/` and for a package.
String? _part(String path) => switch (path.split('/')) {
  ['lib', 'features', final area, _, ...] => 'features/$area',
  ['lib', final part, _, ...] => part,
  _ => null,
};

/// What is wrong with an import of [target] in [path], or null.
String? _problem(String path, String target) {
  if (target.startsWith('package:flutter/material') || target.startsWith('package:flutter/cupertino')) {
    return 'use package:material_ui/material_ui.dart';
  }
  final (from, to) = (_part(path), _part(target));
  if (from == null || from == to) return null;
  if (to == null) return target.startsWith('lib/') ? 'nothing imports a file directly in lib/' : null;
  final isFeature = to.startsWith('features/');
  return switch (from) {
    'core' => 'core/ imports nothing from design/, shell/ or features/',
    'design' => 'design/ imports nothing from another folder',
    _ when isFeature => 'only its own folder imports a file of a feature',
    _ when to == 'design' && target != 'lib/design/design.dart' => 'import design/design.dart',
    _ => null,
  };
}

Iterable<(String, String)> _imports(String folder) sync* {
  for (final file in Directory(folder).listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart')) continue;
    for (final match in _import.allMatches(file.readAsStringSync())) {
      yield (file.path, _target(file.path, match[1]!));
    }
  }
}

void main() {
  test('the folders import only what they may', () {
    final wrong = <String, String>{};
    for (final (path, target) in _imports('lib')) {
      if (_problem(path, target) case final problem?) wrong['$path -> $target'] = problem;
    }
    expect({...wrong}..removeWhere((line, _) => _allowed.contains(line)), isEmpty);
    expect(_allowed.difference(wrong.keys.toSet()), isEmpty, reason: 'These are not needed any more.');
  });

  test('neither the tests nor the tools use the deprecated Material', () {
    final wrong = [
      for (final (path, target) in _imports('test').followedBy(_imports('tool')))
        if (target.startsWith('package:flutter/material')) path,
    ];
    expect(wrong, isEmpty);
  });

  test('it sees each rule broken, and leaves the rest', () {
    String? at(String path, String uri) => _problem(path, _target(path, uri));
    expect(at('lib/core/a/a.dart', '../../shell/shell.dart'), startsWith('core/'));
    expect(at('lib/core/a/a.dart', '../../features/house/routes.dart'), startsWith('core/'));
    expect(at('lib/core/a/a.dart', '../../design/design.dart'), startsWith('core/'));
    expect(at('lib/design/widgets/a.dart', 'package:homeganizr/core/api/api.dart'), startsWith('design/'));
    expect(at('lib/design/a.dart', '../shell/shell.dart'), startsWith('design/'));
    expect(at('lib/features/tasks/a.dart', '../things/item_screen.dart'), startsWith('only its own'));
    expect(at('lib/shell/a.dart', '../features/things/a.dart'), startsWith('only its own'));
    expect(at('lib/features/tasks/b/a.dart', '../../../design/tokens.dart'), 'import design/design.dart');
    expect(at('lib/shell/a.dart', '../app.dart'), startsWith('nothing imports'));
    expect(at('lib/app.dart', 'package:flutter/material.dart'), startsWith('use package:material_ui'));
    expect(at('lib/features/tasks/b/a.dart', '../a.dart'), isNull);
    expect(at('lib/features/tasks/a.dart', '../../design/design.dart'), isNull);
    expect(at('lib/features/tasks/a.dart', '../../core/api/api.dart'), isNull);
    expect(at('lib/app.dart', 'features/tasks/a.dart'), isNull);
    expect(at('lib/core/a/a.dart', 'package:dio/dio.dart'), isNull);
  });
}
