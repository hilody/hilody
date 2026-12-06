# Manifest fixtures

All 44 `plugin.json` files of the plugins repo (`hilody/hilody-plugins`,
`src/<type>/<slug>/plugin.json`) for the types `lyrics`, `translate`,
`ai-translate`, `ai-chat` and `streaming`, copied flat as `<type>__<slug>.json`
(type = the `src/` folder). Seek bar samples live in `../seekbar/`.
`manifest_corpus_test.dart` parses every file here and expects zero problems,
so a manifest shape the parser does not know fails in CI.

Source: plugins repo commit `2f8f470` (the rename to Hilody, every plugin's
`metadata.version` bumped), copied unchanged. Refresh by copying the same
files again and updating the hash here.
