# A consumer's docs build, as a package's docs/make.jl would run it: the fits
# are defined once (here: test/toy.jl), the docs side constructs them with a
# version-only Harness (it cannot sample), and the pages render the summaries
# DocsFits fetches by key from the release.
#
#   julia --project=test test/docsbuild/make.jl <release url> <empty cache dir> <seed> <build dir>
using Documenter, DocsFits
include(joinpath(@__DIR__, "..", "toy.jl"))

release_url, cache, seed, build = ARGS
const STORE = FitStore(; repo="nsiccha/DocsFitsToy.jl", cache, url=release_url)
const FIT = toy_fit(STORE; harness=Harness(1), seed=parse(Int, seed))

makedocs(;
    root=@__DIR__, source="src", build,
    sitename="DocsFits consumer",
    format=Documenter.HTML(),
    pages=["index.md"],
    remotes=nothing, doctest=false, checkdocs=:none,
    # A failing @eval block (a fit missing from the release) fails the build.
    warnonly=Documenter.except(:eval_block),
)
println("SAMPLER_CALLS=", SAMPLER_CALLS[])
