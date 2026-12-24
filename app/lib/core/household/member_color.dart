import '../../design/design.dart';
import '../api/gen/homeganizr_api.dart';

extension MemberColourMark on MemberColour {
  /// The design's colour for a member. A colour that this build does not know is shown as the first one.
  MemberColor get mark => switch (this) {
    MemberColourKnown(:final value) => MemberColor.values.byName(value.value),
    MemberColourUnknown() => MemberColor.magenta,
  };
}
