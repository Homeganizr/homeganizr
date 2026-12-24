{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    // Flutter's web engine gets a font from Google when a text needs a letter that the app's fonts do not have.
    // This address keeps that request on the app's own origin.
    fontFallbackBaseUrl: "fallback_fonts/",
  },
});
