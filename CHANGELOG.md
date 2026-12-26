# Changelog

A change that adds or changes public API, or documented behaviour a dependant
can rely on, bumps the patch version and adds its entry under a new heading at
the top of this file, so a dependant can state that version as its `[compat]`
floor.

## 0.1.14

- `lint_docs` accepts one-pass navigation entries and checks each listed page
  once. A duplicate listing still triggers a navigation error and all applicable
  group checks. Inline code can show links without triggering missing-page errors.
- With `sources`, the lint uses Julia's parser to find docstrings without loading
  the code. It checks one-line and field documentation, skips ordinary string
  values and reports source parse errors alongside page problems.

## 0.1.13

- `DocsFits.figures_plugin()` in the `plugins` of `makedocs` draws a
  DocumenterVitepress site's figures. The site needs no theme file, no change in
  `config.mts`, and none of the files that `vitepress_theme_install` and
  `write_vitepress_head` write. It needs version 0.3.15 of our
  DocumenterVitepress fork. The two functions stay for other sites.

## 0.1.12

- A figure that ends an `@example` block is drawn, with its caption, as in an
  `@eval` block. On DocumenterVitepress sites the page used to show the
  specification's JSON instead. Packages get this when they install the theme
  files again with `vitepress_theme_install`.

## 0.1.11

- A figure's caption is now its `<figcaption>`, and screen readers announce the
  chart by it. They used to say only "AoV plot". A specification's own
  `description` still comes first. Packages get this when they install the theme
  files again with `vitepress_theme_install`; captions look the same.
- `lint_docs(docs, pages; figure)` checks a documentation site's Markdown
  sources: navigation, code blocks that nothing executes, banned words, page
  lengths, examples, links between pages, and generated files in Git. It
  replaces the separate scripts of the documentation sites. `src/Lint.jl` needs
  no package, so a landing check can load that file alone.

## 0.1.10

- The guide loads figure scripts with AlgebraOfVega's `write_vitepress_head`
  (AlgebraOfVega 0.2.192). This site's own generator, `docs/vega-runtime.jl`,
  which the guide pointed to before, is gone. A site that copied it can call
  the new function instead: the generated module still exports
  `vegaHead(base)`.

## 0.1.9

- A figure wider than the page column scrolls inside its own frame. It used to
  run past the column, so its right side was cut off and the page scrolled
  sideways. Packages get this when they install the theme files again with
  `vitepress_theme_install`.

## 0.1.8

- A receipt records the commit, uncommitted changes, host and versions of the
  run that sampled the fit. It used to read them when the summary was built, so
  a summary rebuilt from saved draws, or a commit made while the sampler ran,
  named a source that did not produce the numbers. Existing summaries, archives
  and keys are unchanged. Draws saved by 0.1.7 are sampled once afresh when they
  are read or a missing summary is rebuilt from them.
- `upload_command` checks the uploaded bytes at the store's `url`, the address
  docs builds download from. Stores with the default `url` are unaffected.
- The guide constructs each page's fit once in `docs/make.jl`.

## 0.1.7

- Reading `fit.draws` and then requesting the summary from a fresh fit reuses
  the same sample. Draws and sampler information now share one local cache
  entry. Existing summaries and archives still work. Requesting draws or
  rebuilding a missing summary from an older split cache samples once afresh.
- `results_table` accepts a one-pass iterator of column and heading pairs,
  preserving their order and labels.

## 0.1.6

- Requires DynamicObjects 0.5.64. Fitting a new key for a label retires the
  label's older local results even when an open draws array prevents deleting
  them, so returning to an earlier seed consistently samples again.
- `docs_summary` retires older keys through DynamicObjects' public
  `with_cache_entry`, still only after the summary validates.

## 0.1.5

- `docs_summary` reads the saved summary without sampling, even if the file
  is damaged and a sampler is available. `pack` and `unpack!` validate the
  staged summary and key before replacing an archive or cache entry.
- `unpack!` again accepts the single hashed summary file written by 0.1.3.
  New archives still contain only `summary.sjl`.
- The installation example supplies the PrecompileTools fork for Julia 1.10.
  The fitting guide explains when changing a key prunes earlier local results.

## 0.1.4

- Release archives keep the stable `summary.sjl` member, while `pack` and
  `unpack!` use DynamicObjects' public cache-path API for local storage. Existing
  published summaries remain readable with DynamicObjects 0.5.54's new cache
  filenames, without sampling again or replacing release assets.
- Updated dependency floors, CI actions and the docs template, including the
  published Julia 1.10-compatible PrecompileTools and bundled Node 26 repairs.
- VitePress figures contain AoV's plot controls within the figure host, so
  hydration preserves following content such as the fit receipt table.

## 0.1.3

- VitePress figures delegate lifecycle and host theming to AlgebraOfVega
  0.2.104 or later. Load its `aov-runtime.js` and `aov.css` alongside the
  Vega trio; the docs build generates content-versioned assets from the
  installed package. The installer and figure helper signatures are unchanged.
- Fenced specs remain readable when the runtime is unavailable. Malformed
  JSON keeps its fence and reports an accessible parse error.

## 0.1.2

- `results_table` and `quantity_table` read a Tables.jl source only once, so
  one-pass row iterators render correctly with or without schema metadata.
  Column selection, row filtering and numeric formatting are preserved.

## 0.1.1

- A fit's key is the same on every Julia version from 1.10 on. DocsFits now
  requires DynamicObjects 0.5.16, whose `canonical_hash` no longer depends on
  the Julia minor version, so a fit run on Julia 1.10 is found by a docs build
  on Julia 1.12. Keys computed on Julia 1.10 do not change; keys computed on
  1.11 or later change once, to the 1.10 values. Anonymous functions and
  closures, and a `Dict` or `Set` inside an arbitrary struct or array wrapper,
  still hash differently per Julia version.
- `MissingFitError` no longer says that the key depends on the Julia minor
  version.
- `quantity_table`, `results_table` and `receipt_table` hold each cell as
  Markdown inline content. A bare string cell reached Documenter as one
  interpolated value per character, with a warning for each and no Markdown
  escaping.

## 0.1.0

- `DocsFits.Fits`: `DocsFit`, whose `key` is the content hash of the program,
  data, settings, seed and harness version; `FitStore`, `Harness`; the
  docs-build entry point `docs_summary`, which reads the local cache or fetches
  the packed summary from the repository's `docs-fits` release by key, and
  never samples (`MissingFitError` names the command that runs the fit);
  `pack`, `unpack!`, `fetch!`, `publish`, `upload_command`, `release_command`;
  `fit_table`, `fit_receipt`, `asset_name`, `asset_url`.
- `DocsFits.Pages`: `quantity_table`, `results_table`, `receipt_table`,
  `vega_figure`, and `fit_figure` (with AlgebraOfVega loaded), plus the VitePress
  component that draws the figures (`DocsFits.vitepress_theme_install`).
