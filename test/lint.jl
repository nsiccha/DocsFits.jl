# The documentation lint, included on its own as a check without packages does it.
module LintTests

using Test
include(joinpath(@__DIR__, "..", "src", "Lint.jl"))
using .Lint: lint_docs

const PAGES = [
    "Start" => ["Home" => "index.md"],
    "Guides" => ["Doses" => "guides/doses.md"],
    "Examples" => ["Oral dose" => "examples/oral.md"],
    "Reference" => ["API" => "api.md"],
]
const EXAMPLE = "```@example oral\n1 + 1\n```\n\n```@eval\nshow_figure(1)\n```\n"
words(n) = join(fill("word", n), " ") * "\n"

# A site without problems, then with `changes` (file => text, or nothing to remove it).
function site(check, changes...)
    mktempdir() do docs
        files = Dict{String,Any}(
            "src/index.md" => "# Home\n\n```@example start\ndose = 100\n```\n\nSee [doses](guides/doses.md#Units).\n",
            "src/guides/doses.md" => "# Doses\n\n```sh\nls\n```\n\n```math\nx^2\n```\n\n[Home](../index.md)\n",
            "src/examples/oral.md" => EXAMPLE * words(800),
            "src/api.md" => "```@docs\nPkg.dose\n```\n")
        merge!(files, Dict(changes))
        for (file, text) in files
            text === nothing && continue
            mkpath(dirname(joinpath(docs, file)))
            write(joinpath(docs, file), text)
        end
        run(`git -C $docs init --quiet`)
        run(`git -C $docs -c core.autocrlf=false add --all`)
        check(docs)
    end
end
lint(docs, pages=PAGES; kwargs...) = redirect_stdout(() -> lint_docs(docs, pages; figure="show_figure(", kwargs...), devnull)
function lint_error(docs, pages=PAGES; kwargs...)
    try
        lint(docs, pages; kwargs...)
        return ""
    catch e
        e isa ErrorException && startswith(e.msg, "the documentation has ") || rethrow()
        return e.msg
    end
end
# The problems reported for a site with `changes`, one per line.
function problems(changes...; pages=PAGES, kwargs...)
    site(changes...) do docs
        strip.(split(lint_error(docs, pages; kwargs...), '\n')[2:end])
    end
end

@testset "documentation lint" begin
    @test problems() == []

    @testset "navigation" begin
        @test problems(; pages=PAGES[[2, 1, 3, 4]]) ==
            ["navigation: the groups must be Start, Guides, Examples, Reference, not Guides, Start, Examples, Reference"]
        @test problems("src/guides/new.md" => "# New\n") == ["guides/new.md: is not in the navigation"]
        @test problems("src/api.md" => nothing) == ["api.md: is in the navigation, but not in docs/src"]
        twice = [PAGES[1:3]; "Reference" => ["API" => "api.md", "Again" => "api.md"]]
        @test problems(; pages=twice) == ["api.md: is in the navigation more than once"]
        @test problems("src/api.md" => "A robust method."; pages=twice) ==
            ["api.md: is in the navigation more than once", "api.md:1: \"robust\" is a banned word"]
        # A duplicate in a different group still has to meet that group's rules.
        both = copy(PAGES)
        both[3] = "Examples" => [last(PAGES[3]); "Doses" => "guides/doses.md"]
        issues = problems(; pages=both)
        @test first(issues) == "guides/doses.md: is in the navigation more than once"
        @test "guides/doses.md: an example must contain `show_figure(`" in issues
        once = Iterators.Stateful([group => Iterators.Stateful(entries) for (group, entries) in PAGES])
        @test problems(; pages=once, documented=["Pkg.dose"]) == []
    end

    @testset "code blocks" begin
        page(language) = "src/api.md" => "# API\n\n```$language\nx\n```\n"
        for language in ("julia", "text", "julia-repl", "jldoctest", "ts")
            @test problems(page(language)) == ["api.md:3: the `$language` block is not executed"]
        end
        @test problems(page("")) == ["api.md:3: the unnamed block is not executed"]
        @test problems(page("ts"); static_fences=["api.md" => "ts"]) == []
        @test length(problems(page("ts"); static_fences=["index.md" => "ts", "api.md" => "js"])) == 1
        @test problems("src/api.md" => "```@example\nx\n") == ["api.md:1: the code block is never closed"]
        # A longer fence shows a shorter one; `{1}` marks lines and is not the language.
        @test problems("src/api.md" => "````@raw html\n```julia\n```\n````\n") == []
        @test problems("src/api.md" => "```julia{1}\nx\n```\n") == ["api.md:1: the `julia` block is not executed"]
    end

    @testset "prose" begin
        @test problems("src/api.md" => "# API\n\nA robust sampler.\nIt's worth noting.\n") ==
            ["api.md:3: \"robust\" is a banned word", "api.md:4: \"It's worth noting\" is a banned word"]
        # Code is not prose, and neither is a link's address.
        @test problems("src/api.md" => "`unlock(lock)` and [this](https://example.com/simply)\n\n```@example\nunlock(lock)\n```\n") == []
        @test problems("src/api.md" => "Some **bold** text\n") == []
        @test problems("src/api.md" => "Some **bold** text and `a**b`\n"; bold=false) == ["api.md:1: bold text"]
        @test problems("src/api.md" => "[a](guides/none.md#x) [b](https://example.com/c.md)\n") ==
            ["api.md:1: links to the missing page guides/none.md"]
        @test problems("src/api.md" => "`[a](missing.md)` and ``robust `code` here`` [b](real.md)") ==
            ["api.md:1: links to the missing page real.md"]
    end

    @testset "lengths count prose and leave out code" begin
        code = "```@example\n" * words(900) * "```\n"
        guide(n) = "src/guides/doses.md" => code * words(n)
        @test problems(guide(1499)) == []
        @test problems(guide(1500)) == ["guides/doses.md: a guide has fewer than 1500 words, not 1500"]
        example(n) = "src/examples/oral.md" => EXAMPLE * code * words(n)
        @test problems(example(800)) == problems(example(1500)) == []
        @test problems(example(799)) == ["examples/oral.md: an example has 800 to 1500 words, not 799"]
        @test problems(example(1501)) == ["examples/oral.md: an example has 800 to 1500 words, not 1501"]
        # A site may count both: here 900 words of code, a few of markup, and the prose.
        @test problems(example(0); count_code=true) == []
        @test only(problems(guide(600); count_code=true)) == "guides/doses.md: a guide has fewer than 1500 words, not 1502"
    end

    @testset "examples" begin
        bare = "src/examples/oral.md" => words(800)
        @test problems(bare; example_contains=["Reproduce"]) ==
            ["examples/oral.md: an example needs an `@example`, `@repl` or `@eval` block",
             "examples/oral.md: an example must contain `show_figure(`",
             "examples/oral.md: an example must contain `Reproduce`"]
        for block in ("@example a", "@repl", "@eval")
            @test problems("src/examples/oral.md" => "```$block\nshow_figure(1)\n```\n" * words(800)) == []
        end
        @test length(problems("src/examples/oral.md" => "```@raw html\nshow_figure(1)\n```\n" * words(800))) == 1
    end

    @testset "tracked files, docstrings, reference names and README" begin
        @test problems("src/public/fit.png" => "x") == ["src/public/fit.png: Git tracks this file; generate it in the build"]
        @test problems("src/public/logo.svg" => "x"; committed=["src/public/logo.svg"]) == []
        @test problems(; documented=["Pkg.dose", "Pkg.rate"]) == ["reference: `Pkg.rate` is in no `@docs` block"]
        site("code/a.jl" => "\"\"\"\n    f()\n\n```text\nx\n```\n\"\"\"\nf() = 1\n", "code/b.jl" => "\"\"\"\n```julia\ng()\n```\n\"\"\"\ng() = 1\n") do docs
            @test lint(docs) === nothing
            message = lint_error(docs; sources=[joinpath(docs, "code")])
            @test occursin("1 problem(s)", message) && occursin("b.jl: a docstring has a `julia` block", message)
        end
        # Only docstrings are prose: not a comment, code in a docstring, or a call of `unlock`.
        site("code/a.jl" => "# simply\n\"\"\"\nA robust `unlock`.\n\n```text\nsimply\n```\n\"\"\"\nf() = unlock(l)\n") do docs
            message = lint_error(docs; sources=[joinpath(docs, "code")])
            @test occursin("1 problem(s)", message) && occursin("a.jl: \"robust\" is a banned word", message)
        end
        # Parse the source without loading it. Only actual documentation is prose.
        source = """
        module Demo
        error("must not run")
        const fixture = \"\"\"A powerful example.\"\"\"
        "A robust method."
        f() = 1
        @doc raw\"\"\"A seamless result.\"\"\" g() = 2
        "A type holding \$(value)."
        struct Item
            "A crucial field."
            value::Int
        end
        end
        """
        site("code/a.jl" => source) do docs
            message = lint_error(docs; sources=[joinpath(docs, "code")])
            @test occursin("3 problem(s)", message)
            @test all(word -> occursin("\"$word\" is a banned word", message), ("robust", "seamless", "crucial"))
        end
        site("code/broken.jl" => "function unfinished(", "src/api.md" => "A robust method.") do docs
            message = lint_error(docs; sources=[joinpath(docs, "code")])
            @test occursin("broken.jl", message) && occursin("api.md:1", message)
        end
        site("README.md" => "```julia\ndose = 100\n```\n", "OTHER.md" => "```julia\ndose = 200\n```\n") do docs
            @test lint(docs; readme=joinpath(docs, "README.md")) === nothing
            @test_throws "differs from the first" lint(docs; readme=joinpath(docs, "OTHER.md"))
        end
    end

    @testset "every problem is in one error" begin
        @test length(problems("src/api.md" => "A robust plan.\n", "src/guides/new.md" => "", "src/a.pdf" => "")) == 3
    end
end

end # module LintTests
