"""
    DocsFits

Shared infrastructure for the model fits a package's public documentation
shows. A fit runs once per content key on a machine that can sample; its
summary (the tables a page shows and a receipt) travels as an asset of the
package's `docs-fits` GitHub release, named by that key; a docs build fetches it
by key and never samples.

- [`DocsFits.Fits`](@ref): the fit adapter (`DocsFit`, `FitStore`, `Harness`, the
  transport). It stands on its own.
- [`DocsFits.Pages`](@ref): Documenter helpers that render a fit's summary
  (tables, receipt, figures).
"""
module DocsFits

include("Fits.jl")
include("Pages.jl")

using .Fits
using .Pages

export DocsFit, FitStore, Harness, PackedFit, MissingFitError,
       docs_summary, fit_table, fit_receipt, asset_name, asset_url,
       pack, unpack!, fetch!, publish, upload_command, release_command
export results_table, quantity_table, receipt_table, vega_figure, fit_figure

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
theme's `enhanceApp`. In `config.mts`'s `head`, load the Vega trio from
AlgebraOfVega's `vega_cdn_urls()` / `vega_sri_hashes()`, then `aov.css` and
`aov-runtime.js` from its `vega_vendor_dir()` (AlgebraOfVega ≥ 0.2.104).
The installer copies the adapter only; the docs build must supply these assets.
Without the runtime, the fenced specification stays readable.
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
