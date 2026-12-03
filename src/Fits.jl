"""
The docs-fit adapter: a fit a documentation page shows runs once per content
key on a machine that can sample, its summary travels as an asset of a GitHub
release named by that key, and a docs build fetches it by key and never samples.

The module stands on its own (DynamicObjects, Tables and the standard library);
the page helpers in [`DocsFits.Pages`](@ref) only read what it returns.
"""
module Fits

using DynamicObjects
using Dates: Dates, now
using Downloads: Downloads
using SHA: sha256
using Tar: Tar
import Tables

export DocsFit, FitStore, Harness, PackedFit, MissingFitError,
       docs_summary, fit_table, fit_receipt, asset_name, asset_url,
       pack, unpack!, fetch!, publish, upload_command, release_command

# ---- where a package's fits live ----------------------------------------------

"""
    FitStore(; repo, cache, tag="docs-fits", url, source)

Where one package's docs fits live.

- `repo`: the public GitHub repository whose release holds the packed
  summaries, as `"owner/name"` (for example `"nsiccha/BayesianRegressionModels.jl"`).
- `cache`: the local cache directory. Summaries go to `cache/summaries`, draws to
  `cache/draws`, packed assets to `cache/packed`. Gitignore it: nothing in it is
  committed.
- `tag`: the release tag (default `"docs-fits"`).
- `url`: where assets are downloaded from, by default
  `https://github.com/<repo>/releases/download/<tag>`. Public repositories need
  no credential there.
- `source`: a directory inside the git checkout whose commit a receipt records
  (default: the parent of `cache`).
"""
struct FitStore
    repo::String
    cache::String
    tag::String
    url::String
    source::String
end

function FitStore(; repo::AbstractString, cache::AbstractString, tag::AbstractString="docs-fits",
                  url::AbstractString="https://github.com/$repo/releases/download/$tag",
                  source::AbstractString=dirname(abspath(cache)))
    occursin(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", repo) ||
        throw(ArgumentError("FitStore: `repo` must be \"owner/name\", got \"$repo\""))
    occursin(r"^[A-Za-z0-9_.-]+$", tag) ||
        throw(ArgumentError("FitStore: `tag` must be a plain tag name, got \"$tag\""))
    FitStore(String(repo), abspath(cache), String(tag), String(rstrip(url, '/')), abspath(source))
end

# ---- the consumer's sampling code ---------------------------------------------

"""
    Harness(version; sample=nothing, summarize=nothing, description="", packages=Module[])

A package's sampling code, behind the fits it runs.

- `version`: an integer the package bumps whenever `sample` or `summarize`
  changes what it computes. It is part of every fit's key, so a bump reruns
  each fit once.
- `sample(fit)`: runs the sampler and returns a `NamedTuple` whose `draws` is an
  array of reals, coordinates × draws × chains. Every other field (seconds,
  divergent transitions, omitted chains, ...) is recorded in the receipt.
- `summarize(fit, draws, info)`: returns a `NamedTuple` of tables (any Tables.jl
  source), the numbers a page shows. Leave the fit's label out of them: the
  label is not part of the key, the page supplies it.
- `description`: one line for the receipt, naming the sampler.
- `packages`: modules whose versions the receipt records.

A docs build constructs its fits with `Harness(version)` alone: the key needs
only the version, and a docs build never samples.
"""
struct Harness{S,T}
    version::Int
    sample::S
    summarize::T
    description::String
    packages::Vector{Module}
end

Harness(version::Integer; sample=nothing, summarize=nothing, description::AbstractString="",
        packages=Module[]) =
    Harness(Int(version), sample, summarize, String(description), collect(Module, packages))

# ---- the fit ------------------------------------------------------------------

"""
    DocsFit(label; program, data, settings, seed, harness, store, command)

One fit a documentation page shows.

- `label`: the model label, as a page names the fit. It is the fit's identity in
  the local cache; it is not part of its key.
- `program`: the emitted program the sampler runs (for BayesianRegressionModels,
  the Stan code of the SBBRMI).
- `data`: the data the program is fitted to. Pass plain arrays and named tuples,
  or a `DataFrame` with DataFrames and Arrow loaded, so that its hash is the same
  in every process.
- `settings`: the sampler settings (chains, draws, ...), a `NamedTuple`.
- `seed`: the seed.
- `harness`: the package's [`Harness`](@ref).
- `store`: the package's [`FitStore`](@ref).
- `command`: the shell command that runs this fit locally, named when a docs
  build cannot find it.

Properties:

- `key`: the content key, `canonical_hash` of the program, the data, the
  settings, the seed and the harness version. The fit reruns exactly when one
  of them changes, and its packed summary is the release asset named
  `<key>.tar`.
- `draws`: the draws (coordinates × draws × chains), memory-mapped under
  `cache/draws`; local only.
- `summary`: `(; key, tables, receipt)`, cached under `cache/summaries`: the
  tables `harness.summarize` returned (as column tables) and the receipt
  (commit, start time, host, versions, settings, sampler information).

Reading `fit.summary` samples when nothing is cached. A docs build reads it
through [`docs_summary`](@ref), which fetches a missing summary by key and never
samples.
"""
@dynamicstruct struct DocsFit
    label::String
    program
    data
    settings
    seed::Int
    harness::Harness
    store::FitStore
    command::String

    __hash_fields__ = (label,)
    __cache_base__ = joinpath(store.cache, "summaries")
    @versioned key = DynamicObjects.canonical_hash((program, data, settings, seed, harness.version))
    fit_run = FitRun(__self__)
    draws = fit_run.draws
    "Summarizing the fit"
    @cached summary = summarize_fit(__self__, fit_run.draws, fit_run.info)
end

function DocsFit(label::AbstractString; program, data, settings, seed::Integer,
                 harness::Harness, store::FitStore, command::AbstractString)
    DocsFit(String(label), program, data, settings, Int(seed), harness, store, String(command))
end

"""
The sampling side of a [`DocsFit`](@ref): its draws and the sampler's
information, cached apart from the summary (under `cache/draws`), so that the
release asset carries only the summary entry.
"""
@dynamicstruct struct FitRun
    fit

    __hash_fields__ = (fit.label,)
    __cache_base__ = joinpath(fit.store.cache, "draws")
    @versioned key = fit.key
    "Sampling the fit"
    sampled = sample_fit(fit)
    @mmap draws::Array{Float64,3} = sampled.draws
    @cached info = sampled.info
end

function sample_fit(fit)
    sample = fit.harness.sample
    isnothing(sample) && throw(ArgumentError(
        "the docs fit `$(fit.label)` (key $(fit.key)) has no sampler in this environment " *
        "(its Harness has no `sample`). Run it where it can sample: $(fit.command)"))
    started = now()
    seconds = @elapsed out = sample(fit)
    out isa NamedTuple && haskey(out, :draws) || throw(ArgumentError(
        "`sample` of the docs fit `$(fit.label)` returned $(typeof(out)); expected a NamedTuple " *
        "with `draws` (coordinates × draws × chains) and any further sampler information"))
    draws = out.draws
    draws isa AbstractArray{<:Real,3} || throw(ArgumentError(
        "`sample` of the docs fit `$(fit.label)` returned draws of type $(typeof(draws)); " *
        "expected a three-dimensional array of reals, coordinates × draws × chains"))
    rest = Base.structdiff(out, NamedTuple{(:draws,)})
    info = (; started=Dates.format(started, "yyyy-mm-dd HH:MM:SS"),
              seconds=round(seconds; digits=1), rest...)
    return (; draws=Array{Float64,3}(draws), info)
end

function summarize_fit(fit, draws, info)
    summarize = fit.harness.summarize
    isnothing(summarize) && throw(ArgumentError(
        "the docs fit `$(fit.label)` (key $(fit.key)) has no summarizer in this environment " *
        "(its Harness has no `summarize`). Run it where it can sample: $(fit.command)"))
    tables = summarize(fit, draws, info)
    tables isa NamedTuple || throw(ArgumentError(
        "`summarize` of the docs fit `$(fit.label)` returned $(typeof(tables)); expected a " *
        "NamedTuple of tables"))
    columns = map(tables) do table
        Tables.istable(table) || throw(ArgumentError(
            "`summarize` of the docs fit `$(fit.label)` returned a $(typeof(table)), which is not a table"))
        Tables.columntable(table)
    end
    return (; key=fit.key, tables=columns, receipt=receipt_entries(fit, info))
end

function receipt_entries(fit, info)
    git(args...) = try
        readchomp(pipeline(`git -C $(fit.store.source) $args`; stderr=devnull))
    catch
        nothing
    end
    status = git("status", "--porcelain")
    harness = fit.harness
    entries = Pair{String,String}[
        "key" => fit.key,
        "commit" => something(git("rev-parse", "HEAD"), "unavailable"),
        "uncommitted_changes" => isnothing(status) ? "unavailable" : isempty(status) ? "none" : "yes",
        "started" => string(info.started),
        "host" => "$(Sys.KERNEL) $(Sys.ARCH), $(Sys.CPU_THREADS) CPU threads, $(Threads.nthreads()) Julia threads",
        "julia" => string(VERSION),
        "harness" => isempty(harness.description) ? "version $(harness.version)" :
                     "$(harness.description) (version $(harness.version))",
        "settings" => settings_text(fit.settings),
        "seed" => string(fit.seed),
    ]
    for package in harness.packages
        version = pkgversion(package)
        push!(entries, string(nameof(package)) => isnothing(version) ? "unavailable" : string(version))
    end
    for (name, value) in pairs(info)
        name === :started && continue
        push!(entries, string(name) => string(value))
    end
    return entries
end

settings_text(settings::Union{NamedTuple,AbstractDict}) = join(("$k=$v" for (k, v) in pairs(settings)), ", ")
settings_text(settings) = string(settings)

# ---- reading a summary in a docs build ------------------------------------------

"""
    docs_summary(fit::DocsFit) -> (; key, tables, receipt)

The fit's summary for a docs build: from the local cache, else fetched from the
release by key ([`fetch!`](@ref)). Never samples: a summary that is neither
cached nor in the release fails with a [`MissingFitError`](@ref) naming the
command that runs the fit.
"""
function docs_summary(fit::DocsFit)
    @is_cached(fit.summary) || fetch!(fit)
    @is_cached(fit.summary) || error(
        "the release asset $(asset_url(fit)) unpacked into $(fit.__cache_path__), yet the docs fit " *
        "`$(fit.label)` still has no cached summary there: the asset is not a summary of this fit")
    summary = fit.summary
    summary.key == fit.key || error(
        "the cached summary of the docs fit `$(fit.label)` records key $(summary.key), " *
        "but the fit's key is $(fit.key)")
    return summary
end

"""
    fit_table(fit, name::Symbol)

One table of the fit's summary, as a column table (a `NamedTuple` of vectors), for
a page table or a figure. Reads the summary through [`docs_summary`](@ref).
"""
function fit_table(fit::DocsFit, name::Symbol)
    tables = docs_summary(fit).tables
    haskey(tables, name) || throw(ArgumentError(
        "the docs fit `$(fit.label)` has no table `$name`; it has $(join(map(string, keys(tables)), ", "))"))
    return tables[name]
end

"""
    fit_receipt(fit) -> Vector{Pair{String,String}}

What the fit's numbers are the numbers of: key, commit, start time, host, Julia
and package versions, harness, settings, seed and sampler information.
"""
fit_receipt(fit::DocsFit) = docs_summary(fit).receipt

# ---- the transport --------------------------------------------------------------

"""
    asset_name(fit) -> "<key>.tar"

The release asset that holds the fit's packed summary.
"""
asset_name(fit::DocsFit) = string(fit.key, ".tar")

"""
    asset_url(fit)

Where a docs build downloads the fit's packed summary.
"""
asset_url(fit::DocsFit) = string(fit.store.url, "/", asset_name(fit))

"""
    MissingFitError

A docs build asked for a fit that is neither in the local cache nor in the
release. Its message names the command that runs the fit locally.
"""
struct MissingFitError <: Exception
    label::String
    key::String
    url::String
    command::String
end

function Base.showerror(io::IO, err::MissingFitError)
    print(io, "MissingFitError: the docs fit `", err.label, "` (key ", err.key, ") is not in the release: ",
          err.url, " answered 404. A docs build never samples. Run the fit locally:\n\n    ",
          err.command, "\n\nthen upload its summary (`DocsFits.publish`) and build again.")
end

"""
    fetch!(fit)

Download the fit's packed summary from the release by key and unpack it into
the local cache. A missing asset (404) throws a [`MissingFitError`](@ref) that
names the command running the fit; any other failure throws as well.
"""
function fetch!(fit::DocsFit)
    url = asset_url(fit)
    mktempdir() do dir
        path = joinpath(dir, asset_name(fit))
        response = Downloads.request(url; output=path, throw=false)
        response isa Downloads.RequestError && error(
            "could not download the summary of the docs fit `$(fit.label)` from $url: $(response.message)")
        response.status == 404 && throw(MissingFitError(fit.label, fit.key, url, fit.command))
        response.status == 200 || error(
            "could not download the summary of the docs fit `$(fit.label)`: $url answered HTTP $(response.status)")
        unpack!(fit, path)
    end
    return fit
end

"""
    PackedFit

A fit's summary packed as a release asset: `path` (the tarball), `name`
(`<key>.tar`), `sha256`, the fit's `label` and `key`, and its `store`.
"""
struct PackedFit
    label::String
    key::String
    path::String
    name::String
    sha256::String
    store::FitStore
end

function Base.show(io::IO, ::MIME"text/plain", packed::PackedFit)
    print(io, "PackedFit `", packed.label, "`\n  asset:  ", packed.name, "\n  path:   ", packed.path,
          "\n  sha256: ", packed.sha256, "\n  url:    ", packed.store.url, "/", packed.name)
end

"""
    pack(fit; dir=joinpath(fit.store.cache, "packed")) -> PackedFit

Pack the fit's cached summary entry as `<dir>/<key>.tar`, with the stable archive
member `summary.sjl`. The local cache filename is supplied by DynamicObjects
and is not part of the archive format. Fails when the fit has no cached summary
(run it first: `fit.summary`).
"""
function pack(fit::DocsFit; dir::AbstractString=joinpath(fit.store.cache, "packed"))
    @is_cached(fit.summary) || throw(ArgumentError(
        "the docs fit `$(fit.label)` has no cached summary to pack; run it first (`fit.summary`)"))
    fit.summary.key == fit.key || error("the cached summary of `$(fit.label)` records another key")
    mkpath(dir)
    path = joinpath(abspath(dir), asset_name(fit))
    partial = path * ".partial"
    ispath(partial) && rm(partial; recursive=true)
    mktempdir(dir) do staging
        cp(@cache_path(fit.summary), joinpath(staging, "summary.sjl"))
        Tar.create(staging, partial)
    end
    mv(partial, path; force=true)
    digest = bytes2hex(open(sha256, path))
    return PackedFit(fit.label, fit.key, path, asset_name(fit), digest, fit.store)
end

"""
    unpack!(fit, tarball)

Restore the archive's `summary.sjl` member at the summary's current cache path.
Existing release assets remain readable when DynamicObjects changes its local
cache filenames.
"""
function unpack!(fit::DocsFit, tarball::AbstractString)
    target = @cache_path(fit.summary)
    parent = dirname(target)
    mkpath(parent)
    staging = mktempdir(parent; prefix=".unpack-")
    try
        entry = joinpath(staging, "entry")
        Tar.extract(tarball, entry)
        summary = joinpath(entry, "summary.sjl")
        readdir(entry) == ["summary.sjl"] && isfile(summary) && !islink(summary) ||
            throw(ArgumentError("a packed docs fit must contain only the file summary.sjl"))
        mv(summary, target; force=true)
    finally
        rm(staging; recursive=true, force=true)
    end
    return fit
end

shell_quote(text::AbstractString) = "'" * replace(text, "'" => "'\\''") * "'"

"""
    release_command(store) -> String

A bash block that creates the store's release once (a pre-release, so it is
never the repository's latest release), and does nothing when it exists. It runs
where `gh` is authenticated for the repository.
"""
function release_command(store::FitStore)
    """
    set -euo pipefail
    repo=$(shell_quote(store.repo))
    tag=$(shell_quote(store.tag))
    if gh release view "\$tag" --repo "\$repo" > /dev/null 2>&1; then
      echo "release \$tag already exists in \$repo"
    else
      gh release create "\$tag" --repo "\$repo" --prerelease --title "Docs fits" \\
        --notes "Summaries of the model fits this package's documentation shows, one asset per fit, named by the fit's content key. Written by DocsFits.jl; not a package release."
    fi
    gh release view "\$tag" --repo "\$repo" --json tagName,isPrerelease --jq '"\\(.tagName) prerelease=\\(.isPrerelease)"' | grep -qx "\$tag prerelease=true"
    echo "OK: \$repo has the pre-release \$tag"
    """
end

"""
    upload_command(packed::PackedFit; host=nothing) -> String

A bash block that uploads one packed summary as a release asset and checks that
the public download serves exactly its bytes. It runs where `gh` is
authenticated for the repository. With `host`, it first copies the asset from
that host over `ssh` (the fit ran there); without, it reads `packed.path`
locally. An asset of that name that is already in the release is left alone
when it has the same bytes and fails the block otherwise.
"""
function upload_command(packed::PackedFit; host::Union{Nothing,AbstractString}=nothing)
    # ssh joins its command arguments and a remote shell parses them again.
    # Quote the path for that shell, then the whole command for the local one.
    remote_command = "cat -- " * shell_quote(packed.path)
    fetch_asset = isnothing(host) ? "cp $(shell_quote(packed.path)) \"\$work/\$asset\"" :
                  "ssh -- $(shell_quote(host)) $(shell_quote(remote_command)) > \"\$work/\$asset\""
    # macOS sha256sum requires an explicit checksum-list operand; '-' is stdin.
    """
    set -euo pipefail
    repo=$(shell_quote(packed.store.repo))
    tag=$(shell_quote(packed.store.tag))
    asset=$(shell_quote(packed.name))
    sha=$(shell_quote(packed.sha256))
    url="https://github.com/\$repo/releases/download/\$tag/\$asset"
    work="\$(mktemp -d)"
    trap 'rm -rf "\$work"' EXIT
    $fetch_asset
    echo "\$sha  \$work/\$asset" | sha256sum --check --status - || { echo "the copied asset is not \$sha" >&2; exit 1; }
    gh release view "\$tag" --repo "\$repo" > /dev/null || { echo "\$repo has no release \$tag; create it first" >&2; exit 1; }
    if gh release view "\$tag" --repo "\$repo" --json assets --jq '.assets[].name' | grep -qxF "\$asset"; then
      echo "\$asset is already in \$repo \$tag; checking that it has the same bytes"
    else
      gh release upload "\$tag" "\$work/\$asset" --repo "\$repo"
    fi
    curl -fsSL "\$url" -o "\$work/check"
    echo "\$sha  \$work/check" | sha256sum --check --status - || { echo "\$url does not serve \$sha" >&2; exit 1; }
    echo "OK: \$url serves \$sha"
    """
end

"""
    publish(fits...; host=nothing, io=stdout) -> Vector{PackedFit}

After a local fit: pack each fit's summary and print, per fit, the bash block
that uploads it ([`upload_command`](@ref)). Each block is one upload, to run
where `gh` can write the repository; when the fit ran on another machine, `host`
names it and the block copies the asset from there over `ssh`.
"""
function publish(fits::DocsFit...; host::Union{Nothing,AbstractString}=nothing, io::IO=stdout)
    packed = [pack(fit) for fit in fits]
    for item in packed
        println(io, "# ", item.label, ": ", item.name, " (sha256 ", item.sha256, ")")
        println(io, upload_command(item; host))
    end
    return packed
end

end # module Fits
