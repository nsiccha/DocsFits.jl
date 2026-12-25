"""
    DocsFits

Shared infrastructure for the model fits a package's public documentation
shows. A machine that can sample caches the fit locally. Its summary (the
tables a page shows and a receipt) travels as an asset of the package's
`docs-fits` GitHub release. A docs build fetches it by key and never samples.

- [`DocsFits.Fits`](@ref): the fit adapter (`DocsFit`, `FitStore`, `Harness`, the
  transport). It stands on its own.
- [`DocsFits.Pages`](@ref): Documenter helpers that render a fit's summary
  (tables, receipt, figures).
- [`DocsFits.Lint`](@ref): a check of a documentation site's Markdown sources.
  It needs no package, so it also runs where none is installed.
"""
module DocsFits

include("Fits.jl")
include("Pages.jl")
include("Lint.jl")

using .Fits
using .Pages
using .Lint

export DocsFit, FitStore, Harness, PackedFit, MissingFitError,
       docs_summary, fit_table, fit_receipt, asset_name, asset_url,
       pack, unpack!, fetch!, publish, upload_command, release_command
export results_table, quantity_table, receipt_table, vega_figure, fit_figure
export lint_docs

"""
    THEME_ASSETS

The VitePress theme files DocsFits ships (`docsfits-figure.ts`).
"""
const THEME_ASSETS = joinpath(dirname(@__DIR__), "assets", "vitepress")

"""
    vitepress_theme_install(theme_dir) -> Vector{String}

Copy DocsFits' VitePress theme files into a docs theme directory (for example
`docs/src/.vitepress/theme`) and return their paths. `docsfits-figure.ts`
exports `setupVegaFigures(router)`, which draws every ```` ```vega-lite ````
fence [`vega_figure`](@ref) and [`fit_figure`](@ref) emit; call it from the
theme's `enhanceApp`. A site built with DocumenterVitepress needs none of this:
use [`figures_plugin`](@ref) instead. The installer copies this script only. AlgebraOfVega's
`write_vitepress_head` (0.2.192 or later) supplies the scripts and styles it
needs. Without them, the fenced specification stays readable.
"""
function vitepress_theme_install(theme_dir::AbstractString)
    mkpath(theme_dir)
    map(readdir(THEME_ASSETS)) do name
        destination = joinpath(theme_dir, name)
        cp(joinpath(THEME_ASSETS, name), destination; force=true)
        destination
    end
end

"""
    figures_plugin(; source=:cdn) -> Documenter.Plugin

Draw the figures of a site built with DocumenterVitepress. Pass the plugin to
`makedocs`; the site needs no change in its `config.mts` and no theme file:

```julia
using Documenter, DocumenterVitepress, DocsFits, AlgebraOfVega

makedocs(; plugins=[DocsFits.figures_plugin()], format=MarkdownVitepress(...), ...)
```

The plugin adds the figure script and the scripts and styles it needs from
AlgebraOfVega. `source=:vendor` serves the Vega scripts from the site itself
instead of a CDN. A site with its own `theme/index.ts` needs the two
`__DV_PLUGIN_COMPONENT_…__` comments of the default theme in that file.

Needs AlgebraOfVega and DocumenterVitepress 0.3.15 or later loaded (the
`DocsFitsDocumenterVitepressExt` extension).
"""
function figures_plugin(; source::Symbol=:cdn)
    extension = Base.get_extension(@__MODULE__, :DocsFitsDocumenterVitepressExt)
    isnothing(extension) && error("DocsFits.figures_plugin needs AlgebraOfVega and " *
        "DocumenterVitepress: load both in docs/make.jl, before calling it.")
    extension.FiguresPlugin(; source)
end

end # module DocsFits
