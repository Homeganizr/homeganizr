import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../../core/api/gen/homeganizr_api.dart';
import '../../../core/l10n/l10n.dart';
import '../../../design/design.dart';
import 'picture_field.dart';
import 'pictures.dart';

/// The picture section of a place, Home included. It brings the room above itself.
class PlacePicture extends StatelessWidget {
  const PlacePicture({super.key, required this.place, this.title});

  final Place place;

  /// "Picture" when null. On the Things screen the heading says whose picture it is.
  final String? title;

  @override
  Widget build(BuildContext context) {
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
            PictureField(
              key: ValueKey(place.id),
              name: place.name,
              image: switch (place.picture) {
                final picture? => storedPicture(picture, large: true),
                null => null,
              },
              // WAITS for "How a write and a form are built" in app/README.md: sending and removing.
              onChosen: (_) {},
              onRemove: () {},
            ),
          ],
        ),
      ),
    );
  }
}
