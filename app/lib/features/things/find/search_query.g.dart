// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_query.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What the household has by the name [q], the closest first. Each search is an entry of its own, so a late answer to an
/// older search never takes the place of a newer one.

@ProviderFor(FoundThings)
final foundThingsProvider = FoundThingsFamily._();

/// What the household has by the name [q], the closest first. Each search is an entry of its own, so a late answer to an
/// older search never takes the place of a newer one.
final class FoundThingsProvider
    extends $NotifierProvider<FoundThings, Answer<SearchResults>> {
  /// What the household has by the name [q], the closest first. Each search is an entry of its own, so a late answer to an
  /// older search never takes the place of a newer one.
  FoundThingsProvider._({
    required FoundThingsFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'foundThingsProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$foundThingsHash();

  @override
  String toString() {
    return r'foundThingsProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  FoundThings create() => FoundThings();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Answer<SearchResults> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Answer<SearchResults>>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is FoundThingsProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$foundThingsHash() => r'c9b8b61e20c072cfb03ea5f4a2054fde6529ef42';

/// What the household has by the name [q], the closest first. Each search is an entry of its own, so a late answer to an
/// older search never takes the place of a newer one.

final class FoundThingsFamily extends $Family
    with
        $ClassFamilyOverride<
          FoundThings,
          Answer<SearchResults>,
          Answer<SearchResults>,
          Answer<SearchResults>,
          String
        > {
  FoundThingsFamily._()
    : super(
        retry: null,
        name: r'foundThingsProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// What the household has by the name [q], the closest first. Each search is an entry of its own, so a late answer to an
  /// older search never takes the place of a newer one.

  FoundThingsProvider call(String q) =>
      FoundThingsProvider._(argument: q, from: this);

  @override
  String toString() => r'foundThingsProvider';
}

/// What the household has by the name [q], the closest first. Each search is an entry of its own, so a late answer to an
/// older search never takes the place of a newer one.

abstract class _$FoundThings extends $Notifier<Answer<SearchResults>> {
  late final _$args = ref.$arg as String;
  String get q => _$args;

  Answer<SearchResults> build(String q);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Answer<SearchResults>, Answer<SearchResults>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Answer<SearchResults>, Answer<SearchResults>>,
              Answer<SearchResults>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
