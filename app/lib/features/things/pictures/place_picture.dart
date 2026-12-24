import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import 'picture_writes.dart';
import 'stored_picture_field.dart';

/// The picture section of a place, Home included. It brings the room above itself.
class PlacePicture extends ConsumerWidget {
  const PlacePicture({super.key, required this.place, this.title});

  final Place place;

  /// "Picture" when null. On the Things screen the heading says whose picture it is.
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final heading = title ?? context.l10n.pictureTitle;
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        identifier: 'section.picture',
        role: SemanticsRole.region,
        label: heading,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(heading, id: 'picture'),
            StoredPictureField(
              key: ValueKey(place.id),
              name: place.name,
              picture: place.picture,
              send: (picture) => ref.read(pictureWritesProvider).sendPlacePicture(place.id, picture),
              remove: () => ref.read(pictureWritesProvider).removePlacePicture(place),
            ),
          ],
        ),
      ),
    );
  }
}
