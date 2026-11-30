{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load({onEntrypointLoaded:async function(initializer){const runner=await initializer.initializeEngine();await runner.runApp();document.getElementById('loading')?.remove();}});
