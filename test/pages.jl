module PagesTests

using Test, Markdown, DocsFits
import DocsFits.Pages: Tables

# A forward-only Tables.jl source, including the supported unknown-schema case.
struct OnePassRows{I,S}
    rows::I
    schema::S
end
Tables.istable(::Type{<:OnePassRows}) = true
Tables.rowaccess(::Type{<:OnePassRows}) = true
Tables.rows(source::OnePassRows) = source
Tables.schema(source::OnePassRows) = source.schema
Base.IteratorSize(::Type{<:OnePassRows}) = Base.SizeUnknown()
Base.IteratorEltype(::Type{<:OnePassRows}) = Base.EltypeUnknown()
Base.iterate(source::OnePassRows, state...) = iterate(source.rows, state...)

@testset "page tables consume row sources once" begin
    rows = [
        (; quantity="alpha", unit="mg/L", description="first", median=1.23456,
           q025=0.12345, q975=2.34567, rhat=1.00123, ess_bulk=123.4, ess_tail=98.7),
        (; quantity="beta", unit="mg/L", description="second", median=2.34567,
           q025=1.23456, q975=3.45678, rhat=1.00234, ess_bulk=234.5, ess_tail=109.2),
    ]
    columns = Tables.columntable(rows)
    original_rows, original_columns = deepcopy(rows), deepcopy(columns)
    sources = (
        () -> rows,
        () -> columns,
        () -> (row for row in rows),
        () -> Iterators.Stateful(rows),
        () -> OnePassRows(Iterators.Stateful(rows), Tables.schema(rows)),
        () -> OnePassRows(Iterators.Stateful(rows), nothing),
    )

    for source in sources
        # Positive interface control, including Tables.jl's iterable fallback.
        @test Tables.columntable(source()) == columns
        for render in (results_table, quantity_table)
            @test string(render(source())) == string(render(rows))
            seen = String[]
            selected = render(source(); sigdigits=3, select=row -> begin
                @test row isa NamedTuple
                push!(seen, row.quantity)
                row.quantity == "beta"
            end)
            @test seen == ["alpha", "beta"]
            @test string(selected) == string(render(rows; sigdigits=3,
                                                    select=row -> row.quantity == "beta"))
            @test_throws ArgumentError render(source(); select=row -> false)
            # Markdown cells remain vectors of inline text, as Documenter needs.
            table = only(selected.content)
            @test table isa Markdown.Table
            @test all(cell isa Vector && all(x -> x isa String, cell)
                      for row in table.rows for cell in row)
        end
        chosen = [:median => "Estimate", :quantity => "Name"]
        expected = string(results_table(rows; columns=chosen, sigdigits=2))
        @test string(results_table(source(); columns=chosen, sigdigits=2)) == expected
        @test string(results_table(source(); columns=Iterators.Stateful(chosen), sigdigits=2)) == expected
        @test_throws ArgumentError results_table(source(); columns=[:absent => "Absent"])
    end

    # Native tables are still shared inputs: rendering never edits their values.
    @test rows == original_rows
    @test columns == original_columns
    for render in (results_table, quantity_table)
        @test_throws ArgumentError render(rows[1:0])
        @test_throws ArgumentError render(Tables.columntable(rows[1:0]))
    end
    @test_throws ArgumentError quantity_table((; value=[1, 2]))
    @test occursin("123", string(quantity_table(rows)))
    @test occursin("99", string(quantity_table(rows)))
    @test occursin("1.23", string(results_table(rows; sigdigits=3)))
end

end # module PagesTests
