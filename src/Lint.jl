"""
A lint for the Markdown sources of a documentation site, run before the site is
built. This file needs no package, so a check without a Julia environment can
`include` it on its own.
"""
module Lint

export lint_docs

const GROUPS = ["Start", "Guides", "Examples", "Reference"]
const SHELL = ("sh", "bash", "shell")
const EXECUTED = ("@example", "@repl", "@eval")
const RUNNABLE = ("julia", "julia-repl", "jldoctest", "python", "javascript", "js", "r")
const BANNED = r"\b(seamless|robust|powerful|leverage|delve|crucial|comprehensive|unlock|simply)\b|it's worth noting"i
const GENERATED = r"\.(png|jpe?g|gif|webp|svg|pdf|webm|mp4)$"i

"""
    lint_docs(docs, pages; figure, kwargs...)

Check the sources of the documentation in the folder `docs`, and throw one error
that lists every problem. `pages` is the navigation as `makedocs` takes it:
groups of `title => file`, with files relative to `docs/src`.

- The groups are Start, Guides, Examples and Reference, in this order. Every
  Markdown file is in the navigation once.
- A code block is executed (`@example` and Documenter's other `@` blocks), a
  shell command, or `math`. `static_fences` names the exceptions, for code that
  the documentation environment cannot run: `["guides/output.md" => "ts"]`.
- Prose has none of the words $(replace(match(r"\((.*?)\)", BANNED.pattern)[1], "|" => ", "))
  and "it's worth noting". Code is not prose, whether in a block or in backticks.
- A guide has fewer than 1500 words and an example 800 to 1500, without code blocks.
- An example has an `@example`, `@repl` or `@eval` block. It contains `figure`,
  the call that draws the figures of the site (such as `"fit_figure("`), and each
  text in `example_contains`.
- A link to another page leads to a file.
- Git tracks no image, PDF or video in `docs`, except the files in `committed`,
  given relative to `docs`.

Options:

- `count_code=true`: the word limits count code blocks as well.
- `bold=false`: prose has no bold text.
- `documented`: names that must occur as a line of a `@docs` block.
- `sources`: folders of Julia files whose docstrings must have no static block of
  runnable code and no banned word.
- `readme`: a file whose first `julia` block must equal the first `@example`
  block of `index.md`.
"""
function lint_docs(docs::AbstractString, pages; figure::AbstractString, example_contains=String[],
                   static_fences=Pair{String,String}[], committed=String[], count_code::Bool=false,
                   bold::Bool=true, documented=String[], sources=String[], readme::Union{Nothing,AbstractString}=nothing)
    src = joinpath(docs, "src")
    problems = String[]
    problem(where, what) = push!(problems, "$where: $what")

    groups = collect(String, first.(pages))
    groups == GROUPS || problem("navigation", "the groups must be $(join(GROUPS, ", ")), not $(join(groups, ", "))")
    listed = [String(file) for (_, entries) in pages for (_, file) in entries]
    present = markdown_files(src)
    for file in sort!(unique(listed))
        count(==(file), listed) == 1 || problem(file, "is in the navigation more than once")
        file in present || problem(file, "is in the navigation, but not in docs/src")
    end
    for file in setdiff(present, listed)
        problem(file, "is not in the navigation")
    end

    in_docs_blocks = Set{String}()
    for (group, entries) in pages, (_, file) in entries
        file in present || continue
        lines = readlines(joinpath(src, file))
        fences, prose = split_fences(lines)
        for fence in fences
            fence.closed || problem("$file:$(fence.line)", "the code block is never closed")
            language = fence.language
            startswith(language, "@docs") && union!(in_docs_blocks, strip.(fence.body))
            startswith(language, "@") || language in SHELL || language == "math" ||
                (file => language) in static_fences ||
                problem("$file:$(fence.line)", "the $(isempty(language) ? "unnamed" : "`$language`") block is not executed")
        end
        for (number, line) in enumerate(prose)
            text = plain_text(line)
            for word in eachmatch(BANNED, text)
                problem("$file:$number", "\"$(word.match)\" is a banned word")
            end
            bold || !occursin(r"\*\*\S", text) || problem("$file:$number", "bold text")
            for link in eachmatch(r"\]\(([^)#\s]+\.md)(?:#[^)]*)?\)", line)
                occursin("://", link[1]) || isfile(joinpath(src, dirname(file), link[1])) ||
                    problem("$file:$number", "links to the missing page $(link[1])")
            end
        end
        words = sum(length ∘ split, count_code ? lines : prose; init=0)
        println("docs lint: $group / $file / $words words")
        group == "Guides" && words >= 1500 && problem(file, "a guide has fewer than 1500 words, not $words")
        if group == "Examples"
            800 <= words <= 1500 || problem(file, "an example has 800 to 1500 words, not $words")
            any(fence -> fence.language in EXECUTED, fences) ||
                problem(file, "an example needs an `@example`, `@repl` or `@eval` block")
            text = join(lines, '\n')
            for needed in (figure, example_contains...)
                occursin(needed, text) || problem(file, "an example must contain `$needed`")
            end
        end
    end

    for name in documented
        name in in_docs_blocks || problem("reference", "`$name` is in no `@docs` block")
    end
    for file in eachline(`git -C $docs ls-files`)
        occursin(GENERATED, file) && !(file in committed) && problem(file, "Git tracks this file; generate it in the build")
    end
    for folder in sources, (dir, _, files) in walkdir(folder), file in files
        endswith(file, ".jl") || continue
        for docstring in eachmatch(r"\"\"\"(.*?)\"\"\""s, read(joinpath(dir, file), String))
            fences, prose = split_fences(split(docstring[1], r"\r?\n"))
            for fence in fences
                fence.language in RUNNABLE &&
                    problem(joinpath(dir, file), "a docstring has a `$(fence.language)` block that is not executed")
            end
            for line in prose, word in eachmatch(BANNED, plain_text(line))
                problem(joinpath(dir, file), "\"$(word.match)\" is a banned word")
            end
        end
    end
    if readme !== nothing
        shown = first_block(readme, "julia")
        executed = first_block(joinpath(src, "index.md"), "@example")
        shown == executed || problem(readme, "the first `julia` block differs from the first `@example` block of index.md")
    end

    isempty(problems) || error("the documentation has $(length(problems)) problem(s):\n  " * join(problems, "\n  "))
    return nothing
end

# A line of prose without inline code and link addresses.
plain_text(line) = replace(line, r"`[^`]*`" => "", r"\]\([^)]*\)" => "]")

# Paths relative to `src` with forward slashes, as a navigation writes them.
markdown_files(src) = sort!([replace(relpath(joinpath(dir, file), src), '\\' => '/')
                             for (dir, _, files) in walkdir(src) for file in files if endswith(file, ".md")])

# The code blocks of a page, and its lines with those of code blocks left empty,
# so a line keeps its number. A block ends at a fence of the same character that
# is at least as long, so a longer fence can show a shorter one.
function split_fences(lines)
    fences = @NamedTuple{line::Int, language::String, body::Vector{String}, closed::Bool}[]
    prose = String[]
    marker = ""
    for (number, line) in enumerate(lines)
        fence = match(r"^\s*(`{3,}|~{3,})\s*([^\s`{]*)[^`]*$", line)
        if isempty(marker)
            if fence === nothing
                push!(prose, line)
                continue
            end
            marker = fence[1]
            push!(fences, (; line=number, language=String(fence[2]), body=String[], closed=false))
        elseif fence !== nothing && startswith(fence[1], marker) && isempty(strip(line, [' ', '\t', marker[1]]))
            marker = ""
            fences[end] = (; fences[end]..., closed=true)
        else
            push!(fences[end].body, line)
        end
        push!(prose, "")
    end
    return fences, prose
end

function first_block(file, language)
    fences, _ = split_fences(readlines(file))
    index = findfirst(fence -> fence.language == language, fences)
    return index === nothing ? error("$file has no `$language` block") : fences[index].body
end

end # module Lint
