# A toy fit

```@eval
Main.DocsFits.quantity_table(Main.FIT, :quantities)
```

```@eval
using AlgebraOfVega
Main.DocsFits.fit_figure(Main.FIT, :ppc; caption="Posterior predictive bands") do rows
    data(rows) * mapping(:x, :q50) * lineribbon(bands=[:q025 => :q975])
end
```

```@example
using AlgebraOfVega, DocsFits
points = (; x=[1, 2, 3], y=[2, 1, 3])
fit_figure(data(points) * mapping(:x, :y) * visual(Scatter); caption="Points from this page")
```

```@eval
Main.DocsFits.receipt_table(Main.FIT)
```
