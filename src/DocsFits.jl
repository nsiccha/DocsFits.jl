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
theme's `enhanceApp`. The installer copies this script only. AlgebraOfVega's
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

end # module DocsFits
