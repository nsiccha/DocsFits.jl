module DocsFitsAlgebraOfVegaExt

using AlgebraOfVega: AlgebraOfVega
using DocsFits.Pages: Pages, vega_figure

"""
    fit_figure(spec; caption="")

An AlgebraOfVega specification (`data * mapping * visual * config(...)`) as a
build-time figure: its Vega-Lite JSON in a ```` ```vega-lite ```` fence.
"""
Pages.fit_figure(spec; caption::AbstractString="") = vega_figure(AlgebraOfVega.to_json(spec); caption)

end # module
