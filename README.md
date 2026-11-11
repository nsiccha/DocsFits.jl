# DocsFits.jl

[![Dev Docs](https://img.shields.io/badge/docs-dev-blue.svg)](https://nsiccha.github.io/DocsFits.jl/dev/)

Model fits for a package's public documentation, run once per content key.

- **A fit runs once per key.** `DocsFit` is a [DynamicObjects](https://github.com/nsiccha/DynamicObjects.jl)
  type whose `key` is the `canonical_hash` of the emitted program, the data, the
  sampler settings, the seed and the harness version: it reruns exactly when one
  of them changes. The sampling is the package's own code, passed as a `Harness`.
- **Its summary travels as a release asset.** `publish(fit)` packs the cached
  summary (the tables a page shows and a receipt) as `<key>.tar` and prints the
  bash block that uploads it to the package's `docs-fits` GitHub release. Draws
  stay local; nothing regenerable is committed.
- **A docs build fetches by key and never samples.** `docs_summary(fit)` reads the
  local cache or downloads `<key>.tar` from the release; a missing asset fails
  the build with the command that runs the fit.
- **Pages render the summary at build time:** `quantity_table` (median, 95 %
  interval, R-hat, bulk and tail ESS), `receipt_table`, `results_table`, and
  `fit_figure`, which draws an [AlgebraOfVega](https://github.com/nsiccha/AlgebraOfVega.jl)
  figure from the summary into a ```` ```vega-lite ```` fence that the bundled
  VitePress theme script renders.

```julia
using DocsFits

store = FitStore(; repo="nsiccha/MyPackage.jl", cache="docs/fits-cache")
harness = Harness(1; sample=my_sampler, summarize=my_summary)
fit = DocsFit("my model"; program=stan_code, data, settings=(; n_chains=4, n_draws=1000),
              seed=1, harness, store, command="julia --project=docs docs/fits.jl")

fit.summary          # samples once, cached from then on
publish(fit)         # packs <key>.tar and prints its upload block

# in docs/make.jl, with the same fit built from Harness(1):
quantity_table(fit, :population)
```

## The summary contract

`fit.summary` is `(; key, tables, receipt)`:

- **`key`**: the fit's content key (the asset is `<key>.tar`).
- **`tables`**: exactly the named tuple the harness's `summarize(fit, draws, info)`
  returns, each table stored as a column table (a named tuple of vectors). Table
  names and columns are the package's, with one fixed schema: a table that
  `quantity_table` renders has the columns

  | column | meaning |
  |---|---|
  | `quantity` | the reported quantity's name |
  | `unit` | its unit (may be empty) |
  | `description` | one line saying what it is |
  | `median` | posterior median |
  | `q025`, `q975` | the 95 % interval |
  | `rhat` | R-hat over the chains |
  | `ess_bulk`, `ess_tail` | bulk and tail effective sample size |

  Any other table (posterior predictive quantiles, a per-fit sampler table) is
  free-form, rendered by `results_table` or drawn by `fit_figure`. Keep the fit's
  label out of the tables: it is not part of the key.
- **`receipt`**: written by DocsFits, a vector of `key => value` pairs: `key`,
  `commit`, `uncommitted_changes`, `started`, `host`, `julia`, `harness`
  (description and version), `settings`, `seed`, the version of each module in
  `harness.packages`, then `seconds` and every other field the harness's
  `sample(fit)` returned besides `draws` (divergent transitions, omitted chains,
  ...).

`sample(fit)` returns `(; draws, more...)`, `draws` being coordinates × draws ×
chains. The harness version is part of the key: bump it when `sample` or
`summarize` changes what it computes.

**Julia version.** The key is DynamicObjects' `canonical_hash`, which is the same
on every Julia version from 1.10 on (DynamicObjects 0.5.16 and later), so a fit
run on one Julia version is found by a docs build on another. Two kinds of input
still hash differently per Julia version, so keep them out of the program, data,
settings and seed: anonymous functions and closures, and a `Dict` or `Set`
inside an arbitrary struct or array wrapper. A `Dict` directly in the data, or
in a tuple, named tuple or array there, is fine.

See the [documentation](https://nsiccha.github.io/DocsFits.jl/dev/) for the whole
flow, the page helpers and the current constraints.

## Installation

```julia
using Pkg
Pkg.add([PackageSpec(url="https://github.com/nsiccha/Treebars.jl"),
         PackageSpec(url="https://github.com/nsiccha/DynamicObjects.jl", rev="pre-inference"),
         PackageSpec(url="https://github.com/nsiccha/DocsFits.jl")])
```
