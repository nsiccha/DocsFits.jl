```@raw html
---
layout: home

hero:
  name: "DocsFits.jl"
  text: "Cached model fits for public documentation"
  tagline: The summary a page shows travels as a GitHub release asset named by its key. A docs build fetches it and never samples.
  actions:
    - theme: brand
      text: How it works
      link: "#How-it-works"
    - theme: alt
      text: API
      link: /api
---
```

## How it works

A page that shows a fitted model needs the fit's numbers, but a docs build must
not sample, and the numbers are regenerable, so they are not committed either.
DocsFits keeps three things apart:

- **Local fitting reuses the current key.** A
  [`DocsFit`](@ref DocsFits.Fits.DocsFit) is a DynamicObjects type whose `key`
  is the `canonical_hash` of the emitted program, the data, the sampler
  settings, the seed and the harness version. Prose edits leave the key alone.
  Fitting a new key for the same label retires older local results, so
  returning to an earlier seed runs the fit again. For the current key, a
  missing summary is rebuilt without sampling when its draws and sampler
  information are both still cached.
- **The summary travels as a release asset.** After a local fit,
  [`publish`](@ref DocsFits.Fits.publish) packs the cached summary (the tables a
  page shows, the posterior predictive quantiles and a receipt, about 100 KB) as
  `<key>.tar` and prints the bash block that uploads it to the package's
  `docs-fits` release. Each upload is one approval. Draws stay on the machine
  that sampled them.
- **A docs build fetches by key.** [`docs_summary`](@ref DocsFits.Fits.docs_summary)
  reads the summary from the local cache, else downloads `<key>.tar` from the
  release (a public repository needs no credential). A missing asset fails the
  build with a [`MissingFitError`](@ref DocsFits.Fits.MissingFitError) that names
  the command running the fit. DocsFits reads the saved file directly and
  checks the embedded key. An unreadable or mismatched summary fails the build
  without sampling. Once the release has a valid asset, use
  [`DocsFits.fetch!(fit)`](@ref DocsFits.Fits.fetch!) to repair a bad local copy.
  Only load Julia serialized summaries from trusted sources.

Page helpers render the summary at build time: [`quantity_table`](@ref DocsFits.Pages.quantity_table)
(quantity, unit, median, 95 % interval, R-hat, bulk and tail ESS),
[`receipt_table`](@ref DocsFits.Pages.receipt_table), [`results_table`](@ref DocsFits.Pages.results_table)
and [`fit_figure`](@ref DocsFits.Pages.fit_figure), which draws an
AlgebraOfVega figure from the summary, so no image is committed.

## Define a package's fits once

Put the fits in one file that both the fit script and `docs/make.jl` include.
The harness is the package's own sampling code; the docs side constructs the
same fits with a version-only harness.

```julia
using DocsFits

const STORE = FitStore(; repo="nsiccha/MyPackage.jl",
                         cache=joinpath(@__DIR__, "fits-cache"))   # gitignored
const HARNESS_VERSION = 1   # bump when `sample` or `summarize` changes what it computes

warfarin_pk(harness) = DocsFit("warfarin two-stage PK";
    program=stan_code(warfarin_pk_model()),       # the emitted program
    data=warfarin_data(),                         # plain arrays and named tuples
    settings=(; n_chains=4, n_draws=1000),
    seed=20261110,
    harness, store=STORE,
    command="julia -t 4 --project=test research/warfarin/fit.jl")
```

The harness's `sample(fit)` returns `(; draws, more...)` with the draws as an
array, coordinates × draws × chains; every other field (seconds, divergent
transitions, omitted chains) goes into the receipt. `summarize(fit, draws, info)`
returns a named tuple of tables. A quantity table has the columns `quantity`,
`unit`, `description`, `median`, `q025`, `q975`, `rhat`, `ess_bulk` and
`ess_tail`.

```julia
harness = Harness(HARNESS_VERSION; sample=my_sampler, summarize=my_summary,
                  description="WarmupHMC completion_warmup_mcmc", packages=[MyPackage, WarmupHMC])
```

## Run a fit and publish it

```julia
fit = warfarin_pk(harness)
fit.summary                       # reuses the cached result or runs the fit
publish(fit; host="compute-host") # packs <key>.tar and prints its upload block
```

The printed block copies the asset from `host` (over `ssh`), checks its sha256,
uploads it to the release with `gh`, and checks that the public download serves
the same bytes. It runs wherever `gh` can write the repository, one block per
fit, so every upload is a deliberate step. The release itself is created once by the block
[`release_command`](@ref DocsFits.Fits.release_command) prints, as a
pre-release so it is never the repository's latest release.

## Render a fit on a page

Construct each fit once in `docs/make.jl`, after including the fits file.
Constructing it again in every block would emit its program and hash its data
each time.

```julia
const WARFARIN_FIT = warfarin_pk(Harness(HARNESS_VERSION))
```

The page's blocks read it from `Main`:

````markdown
```@eval
Main.DocsFits.quantity_table(Main.WARFARIN_FIT, :population)
```

```@eval
using AlgebraOfVega
Main.DocsFits.fit_figure(Main.WARFARIN_FIT, :ppc; caption="Posterior predictive bands per subject") do rows
    data(rows) * mapping(:time, :q50; layout=:subject) * lineribbon(bands=[:q025 => :q975, :q25 => :q75])
end
```
````

An `@example` block works as well. It shows its code above the table or figure,
and later `@example` blocks of the same name can use its variables.

## The docs build

In `docs/make.jl`, include the fits file and keep `:eval_block` failures fatal,
so a fit missing from the release fails the build instead of leaving an empty
table:

```julia
makedocs(...; warnonly=Documenter.except(:eval_block))
```

Figures are fenced ```` ```vega-lite ```` blocks, which a script in the browser
draws. On a site built with DocumenterVitepress, one plugin adds that script and
everything it needs:

```julia
using Documenter, DocumenterVitepress, DocsFits, AlgebraOfVega

makedocs(...; plugins=[DocsFits.figures_plugin()], warnonly=Documenter.except(:eval_block))
```

The site needs no theme file and no change in `config.mts`. The plugin needs
version 0.3.15 or later of
[our DocumenterVitepress fork](https://github.com/nsiccha/DocumenterVitepress.jl/tree/dogfood).
If the site has its own `theme/index.ts`, keep the two
`// __DV_PLUGIN_COMPONENT_…__` comments of the default theme in it. The build
warns when they are missing, and the figures then stay text.

The script turns the `caption` into the figure's `<figcaption>`. The caption also
names the chart for screen readers, unless the specification sets its own name
with `config(description="…")`. AlgebraOfVega handles host colors, theme changes,
redraw errors and disposal on navigation. Missing scripts leave the specification
readable; malformed JSON keeps its fence with a parse error.

Another VitePress site can install the same parts itself. Before the build, call
[`DocsFits.vitepress_theme_install`](@ref) for the script and AlgebraOfVega's
`write_vitepress_head` for the `head` entries. Then call `setupVegaFigures(router)`
in the theme's `enhanceApp`.

## Check the pages

[`lint_docs`](@ref DocsFits.Lint.lint_docs) checks the Markdown sources before the
build and reports every problem at once: the navigation, code blocks that nothing
executes, banned words, page lengths, examples without an executed block or a
figure, links to missing pages, and generated files in Git.

A check before landing often runs in a fresh clone, where no package is
installed. `src/Lint.jl` needs none, so load that file at a fixed commit. Fetch it
with git: `raw.githubusercontent.com` answers some requests from GitHub's own
machines with an error (503), which ends the job. This is a complete
`docs/lint.jl`:

```julia
const COMMIT = "…"  # the full SHA of a DocsFits commit
const DOCSFITS = mktempdir()
run(`git clone --quiet --no-checkout https://github.com/nsiccha/DocsFits.jl $DOCSFITS`)
run(`git -C $DOCSFITS checkout --quiet --detach $COMMIT`)
include(joinpath(DOCSFITS, "src", "Lint.jl"))
include("pages.jl")  # defines PAGES, the list that makedocs gets
Lint.lint_docs(@__DIR__, PAGES; figure="fit_figure(")
```

`julia docs/lint.jl` is then the check, and `docs/make.jl` includes the same
file. Differences between sites are options, such as the text that marks the end
of an example, or a page whose code the documentation environment cannot run.

## Install pinned packages in CI

Julia 1.10 ignores `[sources]`. DocsFits' `.github/install.jl` installs an
environment at the commits that its `Project.toml` and its dependencies pin
there, on every Julia version, and stops if two pins disagree. It works for any
package. Fetch it with git as well, in the workflow step that installs the test
environment:

```yaml
- name: Install dependencies
  run: |
    git clone --quiet --no-checkout https://github.com/nsiccha/DocsFits.jl "${{ runner.temp }}/DocsFits.jl"
    git -C "${{ runner.temp }}/DocsFits.jl" checkout --quiet --detach …  # the full SHA of a DocsFits commit
    julia --project=test "${{ runner.temp }}/DocsFits.jl/.github/install.jl"
```

The script rewrites the environment's `Project.toml`, so run it only in a
disposable checkout.

## Constraints

- **Julia version.** The key is DynamicObjects' `canonical_hash`, which is the
  same on every Julia version from 1.10 on (DynamicObjects 0.5.16 and later): a
  fit run on Julia 1.10 is found by a docs build on 1.12. The summary itself
  loads across versions too. Two kinds of input still hash differently per
  Julia version, so keep them out of the program, data, settings and seed:
  anonymous functions and closures, and a `Dict` or `Set` inside an arbitrary
  struct or array wrapper (Julia 1.13 changed their iteration order). A `Dict`
  directly in the data, or in a tuple, named tuple or array there, is fine.
- **The label is not part of the key.** It names the fit in the local cache and
  on the page; keep it out of the summary's tables.
- **Data that hashes the same in every process**: plain arrays, tuples, named
  tuples and dictionaries, or a `DataFrame` with DataFrames and Arrow loaded.
