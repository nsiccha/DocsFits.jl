# Example: a fit on this page

The numbers and the figure below come from one docs fit, defined in
`docs/fits.jl` and run once on a machine that could sample. This page was built
without sampling: the build constructed the same fit with a version-only
harness, computed its key, and fetched `<key>.tar` from this repository's
`docs-fits` release.

## The fit

The model is a linear regression with a known noise scale, whose Gaussian
posterior is drawn exactly, so the example needs no MCMC sampler. The file both
`docs/make.jl` and the fit script include:

```@eval
using Markdown
Markdown.MD([Markdown.Code("julia", read(joinpath(Main.DOCS_DIR, "fits.jl"), String))])
```

## The coefficients

```@eval
Main.DocsFits.quantity_table(Main.EXAMPLE_FIT, :coefficients)
```

## The posterior predictive distribution

```@eval
using AlgebraOfVega
fit = Main.EXAMPLE_FIT
bands = data(Main.DocsFits.fit_table(fit, :predictive)) * mapping(:x => "x", :q50 => "y") *
        lineribbon(bands=[:q025 => :q975, :q25 => :q75])
observed = data((; x=fit.data.x, y=fit.data.y)) * mapping(:x => "x", :y => "y") * visual(Scatter; color=:ink)
Main.DocsFits.fit_figure((bands + observed) * config(width="container", height=320);
    caption="Posterior predictive median with 50 % and 95 % bands, and the observations")
```

## The receipt

```@eval
Main.DocsFits.receipt_table(Main.EXAMPLE_FIT)
```
