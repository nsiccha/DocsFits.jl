"""
Documenter helpers that render a docs fit's summary at build time: tables, the
receipt, and figures (a ```` ```vega-lite ```` fence the VitePress theme script
`docsfits-figure.ts` draws; with AlgebraOfVega loaded, [`fit_figure`](@ref)
builds it from an AlgebraOfVega specification). Every number on a page comes
from the summary, so a page states only what its fit wrote.
"""
module Pages

using Markdown
import Tables
using ..Fits: DocsFit, fit_table, fit_receipt

export results_table, quantity_table, receipt_table, vega_figure, fit_figure

"""
    results_table(table; columns=nothing, select=row -> true, sigdigits=4) -> Markdown.MD
    results_table(fit, name; kwargs...)

Render rows of a table (any Tables.jl source, or table `name` of a docs fit) as
a Markdown table. `columns` is an iterator of column names paired with headings
(default: every column under its own name). It is consumed once. `select`
keeps the rows it returns `true` for.
Floating-point cells are rounded to `sigdigits` significant digits.
"""
function results_table(table; columns=nothing, select=row -> true, sigdigits::Integer=4)
    # A row source may be consumable only once. Reuse its columns for both
    # schema inspection and row rendering; native column tables need no copy.
    table_columns = Tables.columns(table)
    names = Tables.columnnames(table_columns)
    chosen, headings = if isnothing(columns)
        names, string.(names)
    else
        # A caller's column selection can itself be a one-pass iterator.
        available = Set(names)
        selected = Symbol[]
        labels = String[]
        for (column, heading) in columns
            column in available || throw(ArgumentError(
                "the table has no column `$column`; it has $(join(names, ", "))"))
            push!(selected, column)
            push!(labels, String(heading))
        end
        selected, labels
    end
    selected_table(table_columns, select, headings, fill(:l, length(chosen))) do row
        (cell_text(getproperty(row, column); sigdigits) for column in chosen)
    end
end

results_table(fit::DocsFit, name::Symbol; kwargs...) = results_table(fit_table(fit, name); kwargs...)

# A Markdown table cell is a vector of inline elements. A bare String cell reaches
# Documenter as one interpolated value per character: a warning each, and no
# Markdown escaping.
inline_row(row) = Any[Any[text] for text in row]

function selected_table(format, columns, select, headings, align)
    rows = (format(row) for row in Tables.namedtupleiterator(columns) if select(row))
    return markdown_table(headings, rows, align)
end

function markdown_table(headings, rows, align)
    cells = [inline_row(headings)]
    for row in rows
        push!(cells, inline_row(row))
    end
    length(cells) > 1 || throw(ArgumentError("no rows selected"))
    return Markdown.MD([Markdown.Table(cells, align)])
end

cell_text(value::AbstractFloat; sigdigits) = isfinite(value) ? string(round(value; sigdigits)) : string(value)
cell_text(value::Union{Nothing,Missing}; sigdigits) = ""
cell_text(value; sigdigits) = string(value)

"""
The columns a quantity table reads: what [`quantity_table`](@ref) renders, and
what a harness writes for each reported quantity.
"""
const QUANTITY_COLUMNS = (:quantity, :unit, :description, :median, :q025, :q975, :rhat, :ess_bulk, :ess_tail)

"""
    quantity_table(fit, name; select=row -> true, sigdigits=4) -> Markdown.MD
    quantity_table(table; select, sigdigits)

The reported quantities of a fit: quantity, unit, description, median, 95 %
interval, R-hat, bulk and tail ESS. The table has the columns
`$(join(QUANTITY_COLUMNS, ", "))` (`q025` and `q975` bound the 95 % interval).
"""
function quantity_table(table; select=row -> true, sigdigits::Integer=4)
    table_columns = Tables.columns(table)
    names = Tables.columnnames(table_columns)
    missing_columns = setdiff(QUANTITY_COLUMNS, names)
    isempty(missing_columns) || throw(ArgumentError(
        "a quantity table needs the columns $(join(QUANTITY_COLUMNS, ", ")); this one lacks " *
        join(missing_columns, ", ")))
    headings = ("quantity", "unit", "", "median", "95 % interval", "R-hat", "bulk ESS", "tail ESS")
    selected_table(table_columns, select, headings, [:l, :l, :l, :r, :r, :r, :r, :r]) do row
        interval = string("[", cell_text(row.q025; sigdigits), ",\u00a0", cell_text(row.q975; sigdigits), "]")   # one line: a no-break space
        (cell_text(row.quantity; sigdigits), cell_text(row.unit; sigdigits),
         cell_text(row.description; sigdigits), cell_text(row.median; sigdigits), interval,
         cell_text(row.rhat; sigdigits=4), ess_text(row.ess_bulk), ess_text(row.ess_tail))
    end
end

quantity_table(fit::DocsFit, name::Symbol; kwargs...) = quantity_table(fit_table(fit, name); kwargs...)

ess_text(value::Real) = isfinite(value) ? string(round(Int, value)) : string(value)
ess_text(value) = cell_text(value; sigdigits=4)

"""
    receipt_table(fit) -> Markdown.MD

The fit's receipt as a two-column table: what the page's numbers are the
numbers of.
"""
function receipt_table(fit::DocsFit)
    return markdown_table(("", ""), fit_receipt(fit), [:l, :l])
end

"""
    vega_figure(spec_json::AbstractString; caption="") -> Markdown.MD

A figure as a fenced ```` ```vega-lite ```` block holding the Vega-Lite
specification as JSON. The VitePress theme script `docsfits-figure.ts`
(installed by `DocsFits.vitepress_theme_install`) swaps a chart in for it at
page load, as a `<figure>` with `caption` as its `<figcaption>`. The caption is
the italic paragraph after the block, so a figure written by hand in Markdown
gets one the same way.

It can be the result of an `@eval` block, which shows only the figure, or of an
`@example` block, which shows the code too.

A screen reader announces the chart by the specification's `description`, or
else by the caption. A figure without either is announced only as a plot.

A code fence is the one construct a generated string crosses
untouched: Markdown does not read inside it and VitePress marks it `v-pre`.
Without the runtime the block stays a readable JSON dump.
"""
function vega_figure(spec_json::AbstractString; caption::AbstractString="")
    parts = Any[Markdown.Code("vega-lite", String(spec_json))]
    isempty(caption) || push!(parts, Markdown.Paragraph(Any[Markdown.Italic(Any[String(caption)])]))
    return Markdown.MD(parts)
end

"""
    fit_figure(spec; caption="") -> Markdown.MD
    fit_figure(build, fit, name; caption="") -> Markdown.MD

A figure drawn at docs build time: an AlgebraOfVega specification rendered as a
[`vega_figure`](@ref). The second form builds the specification from table
`name` of a docs fit, `build(table)`, so a figure is derived from the fit's
summary and no image is committed. Say what the reader should see in `caption`.
If a screen reader needs other words, add `config(description="…")` to the
specification.

```julia
fit_figure(fit, :ppc; caption="Posterior predictive bands") do rows
    data(rows) * mapping(:time, :q50; layout=:subject) * lineribbon(bands=[:q025 => :q975, :q25 => :q75])
end
```

Needs AlgebraOfVega loaded (the `DocsFitsAlgebraOfVegaExt` extension).
"""
function fit_figure end

fit_figure(build, fit::DocsFit, name::Symbol; caption::AbstractString="") =
    fit_figure(build(fit_table(fit, name)); caption)

end # module Pages
