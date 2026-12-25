import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/household/place_tree.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import '../../../shell/shell.dart';
import '../pictures/thumb.dart';
import 'search_answer.dart';
import 'search_query.dart';

/// The Find field and, while it holds something, the results in the place of [child]. The search is in the address
/// (`?q=`). The [child] keeps its state meanwhile.
class Find extends StatefulWidget {
  const Find({super.key, required this.child});

  final Widget child;

  @override
  State<Find> createState() => _FindState();
}

class _FindState extends State<Find> {
  final _text = TextEditingController();
  final _node = FocusNode(debugLabel: 'Find');

  /// The search in the address, as this field last saw or wrote it.
  String? _address;

  /// The search came from the address, not from typing.
  bool _fromAddress = false;

  String get _term => searchTerm(_text.text);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final address = GoRouterState.of(context).uri.queryParameters['q'] ?? '';
    if (address == _address) return;
    // It changed from elsewhere: Back, a link.
    _address = address;
    if (address == _text.text) return;
    _text.text = address;
    _fromAddress = true;
  }

  @override
  void dispose() {
    _text.dispose();
    _node.dispose();
    super.dispose();
  }

  void _typed(String text) {
    _write(text);
    // An emptied field shows the screen again at once.
    setState(() => _fromAddress = false);
  }

  /// Every key takes the place of the last address, so that Back leaves the search as a whole.
  void _write(String text) {
    if (text == _address) return;
    _address = text;
    final here = GoRouterState.of(context).uri;
    final query = {...here.queryParameters}..remove('q');
    if (text.isNotEmpty) query['q'] = text;
    final address = Uri(path: here.path, queryParameters: query.isEmpty ? null : query).toString();
    Router.neglect(context, () => context.go(address));
  }

  void _clear() {
    _text.clear();
    _typed('');
    _node.requestFocus();
  }

  /// The key goes away with the results. The field gets the focus a frame later: when it loses and gets it within one
  /// frame, as with a quick tap, the web engine takes it away again.
  void _clearByKey() {
    _text.clear();
    _typed('');
    // Whatever has the focus: the member has just asked for an empty field.
    moveKeyboard(_node, scope: FocusManager.instance.rootScope);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.escape || _text.text.isEmpty) {
      return KeyEventResult.ignored;
    }
    _clear();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final searching = _term.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              includeSemantics: false,
              onKeyEvent: _onKey,
              child: ArcadeTextInput(
                id: 'find',
                label: context.l10n.findLabel,
                pixelLabel: true,
                placeholder: context.l10n.findPlaceholder,
                prefix: ArcadeIcons.search,
                controller: _text,
                focusNode: _node,
                autocorrect: false,
                textInputAction: TextInputAction.search,
                inputFormatters: [LengthLimitingTextInputFormatter(searchLimit)],
                onChanged: _typed,
                // Flutter takes the focus away from a field at Enter; a browser does not.
                onSubmitted: (_) => _node.requestFocus(),
              ),
            ),
          ),
        ),
        const SizedBox(height: ArcadeSpace.s4),
        if (searching) KeyedSubtree(key: const ValueKey('results'), child: _results(context)),
        ExcludeFocus(
          key: const ValueKey('browse'),
          excluding: searching,
          child: Visibility(visible: !searching, maintainState: true, child: widget.child),
        ),
      ],
    );
  }

  Widget _results(BuildContext context) {
    final texts = context.l10n;
    return PageSection(
      id: 'found',
      label: texts.findHeading,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(texts.findHeading, id: 'found'),
          SearchAnswer(
            term: _term,
            atOnce: _fromAddress,
            rows: (results) => RowList(
              children: [
                for (final result in results)
                  if (_ResultRow.canShow(result)) _ResultRow(result, key: ValueKey((result.kind.toJson(), result.id))),
              ],
            ),
            none: EmptyState(
              texts.findEmptyTitle,
              text: texts.findEmptyText,
              icon: ArcadeIcons.things,
              action: ArcadeButton(
                id: 'found.clear',
                label: texts.findClear,
                size: ButtonSize.sm,
                onPressed: _clearByKey,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow(this.result, {super.key});

  final SearchResult result;

  /// Of a kind that this build knows: another one would open the wrong page.
  static bool canShow(SearchResult result) => result.kind is SearchResultKindKnown;

  @override
  Widget build(BuildContext context) {
    final isItem = result.kind == SearchResultKind.item;
    // An item opens its place, with the item marked there.
    final url = isItem ? '/things/${result.path.last.id}?mark=${result.id}' : '/things/${result.id}';
    return ArcadeRow(
      id: 'found.${result.id}',
      name: result.name,
      url: url,
      onOpen: () => context.go(url),
      leading: isItem ? Thumb(picture: result.picture) : null,
      tags: [if (result.kind == SearchResultKind.place) Tag(context.l10n.findPlaceTag, tint: TagTint.dim)],
      lines: [pathText(result.path.map((place) => place.name))],
    );
  }
}
