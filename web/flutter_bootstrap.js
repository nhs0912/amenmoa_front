{{flutter_js}}
{{flutter_build_config}}

// AmenMoa registers its push worker from amenmoa-pwa.js.
_flutter.loader.load({
  config: {canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).href},
});
