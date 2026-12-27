using Test, Markdown, Sockets, Tar, Serialization, TOML
using DynamicObjects: DynamicObjects, @is_cached, @cache_path, PropertyComputationError, unwrap_error
using AlgebraOfVega
import Documenter
include(joinpath(@__DIR__, "toy.jl"))

"A minimal HTTP server standing in for a release: serves `dir/<name>` under `/docs-fits/<name>`, 404 otherwise."
function serve(dir)
    server = Sockets.listen(Sockets.localhost, 0)
    port = Int(Sockets.getsockname(server)[2])
    requests = String[]
    @async while isopen(server)
        socket = try
            accept(server)
        catch
            break
        end
        @async try
            request = readline(socket)
            while !isempty(readline(socket)) end
            target = split(request)[2]
            push!(requests, target)
            path = joinpath(dir, basename(target))
            if startswith(target, "/docs-fits/") && isfile(path)
                body = read(path)
                write(socket, "HTTP/1.1 200 OK\r\nContent-Length: $(length(body))\r\nConnection: close\r\n\r\n")
                write(socket, body)
            else
                write(socket, "HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\nConnection: close\r\n\r\nNot Found")
            end
        finally
            close(socket)
        end
    end
    return (; server, url="http://127.0.0.1:$port/docs-fits", requests)
end

"How many interpolated Julia values Documenter finds in `md` (a table cell that is not inline content shows up as one per character)."
function interpolated_values(md)
    node = convert(Documenter.MarkdownAST.Node, md)
    walk(node) = (node.element isa Documenter.MarkdownAST.JuliaValue) + sum(walk, node.children; init=0)
    return walk(node)
end

store_at(dir; url="https://example.invalid/docs-fits") =
    FitStore(; repo="nsiccha/DocsFitsToy.jl", cache=joinpath(dir, "cache"), url)

# The thrown exception at the root of a property computation's wrappers.
function root_error(f)
    try
        f()
    catch err
        return err isa PropertyComputationError ? unwrap_error(err) : err
    end
    error("expected an exception")
end

@testset "DocsFits" begin
    work = mktempdir()

    @testset "Julia 1.10 installation names the project sources" begin
        readme = read(joinpath(pkgdir(DocsFits), "README.md"), String)
        install = last(split(readme, "## Installation"))
        sources = TOML.parsefile(joinpath(pkgdir(DocsFits), "Project.toml"))["sources"]
        for name in ("PrecompileTools", "DynamicObjects")
            source = sources[name]
            spec = "PackageSpec(url=$(repr(source["url"])), rev=$(repr(source["rev"])))"
            @test occursin(spec, replace(install, r"\s+" => " "))
        end
    end

    include("summary_integrity.jl")

    @testset "key" begin
        store = store_at(joinpath(work, "keys"))
        fit = toy_fit(store)
        @test fit.key isa String && length(fit.key) == 40

        # Stable across processes: a fresh Julia computes the same key.
        script = """
            include($(repr(joinpath(@__DIR__, "toy.jl"))))
            print(toy_fit(FitStore(; repo="nsiccha/DocsFitsToy.jl", cache=$(repr(joinpath(work, "elsewhere")))) ).key)
            """
        key_elsewhere = readchomp(`$(Base.julia_cmd()) --startup-file=no --project=$(Base.active_project()) -e $script`)
        @test key_elsewhere == fit.key

        # The same on every Julia version from 1.10 on (DynamicObjects 0.5.16), so a
        # fit run on one version is found by a docs build on another. Both digests
        # were computed on Julia 1.10.12; a Dict in the data hashes by its entries.
        @test fit.key == "7d7bcead068647be47ea643e71e84884b463d951"
        dict_data = (; mu=1.5, y=[1.0, 2.0, 3.0], groups=Dict("a" => 1, "b" => 2, "c" => 3))
        @test toy_fit(store; data=dict_data).key == "f3ae11be6fd1da7c54a5a0f81b90402e804e7a54"

        # What changes the key: program, data, settings, seed, harness version.
        @test toy_fit(store; program="parameters { real phi; }").key != fit.key
        @test toy_fit(store; data=(; mu=1.6, y=[1.0, 2.0, 3.0])).key != fit.key
        @test toy_fit(store; settings=(; n_chains=2, n_draws=201)).key != fit.key
        @test toy_fit(store; seed=1).key != fit.key
        @test toy_fit(store; harness=Harness(2; sample=toy_sample, summarize=toy_summarize)).key != fit.key
        # What does not: the label, the command, where it is stored, the sampling functions.
        @test toy_fit(store; label="renamed").key == fit.key
        @test toy_fit(store; command="something else").key == fit.key
        @test toy_fit(store_at(joinpath(work, "other"))).key == fit.key
        @test toy_fit(store; harness=Harness(1)).key == fit.key
        @test asset_name(fit) == fit.key * ".tar"
        @test asset_url(fit) == "https://example.invalid/docs-fits/$(fit.key).tar"
    end

    store = store_at(joinpath(work, "fitted"))
    fit = toy_fit(store)

    @testset "fit once, cached after" begin
        @test !@is_cached(fit.summary)
        calls = SAMPLER_CALLS[]
        summary = fit.summary
        @test SAMPLER_CALLS[] == calls + 1
        @test @is_cached(fit.summary)
        @test summary.key == fit.key
        @test keys(summary.tables) == (:quantities, :ppc)
        @test summary.tables.quantities.quantity == ["theta[1]", "theta[2]"]
        @test summary.tables.ppc isa NamedTuple{(:x, :q025, :q50, :q975)}
        receipt = Dict(summary.receipt)
        @test receipt["key"] == fit.key
        @test receipt["seed"] == "20261111"
        @test receipt["settings"] == "n_chains=2, n_draws=200"
        @test receipt["harness"] == "toy normal draws (version 1)"
        @test receipt["divergent"] == "0"
        @test receipt["DocsFits"] == string(pkgversion(DocsFits))
        @test haskey(receipt, "started") && haskey(receipt, "commit") && haskey(receipt, "seconds")
        @test size(fit.draws) == (2, 200, 2)

        # A new object over the same cache reads the summary from disk: no sampling.
        again = toy_fit(store; harness=Harness(1))
        @test @is_cached(again.summary)
        @test again.summary == summary
        @test SAMPLER_CALLS[] == calls + 1
    end

    @testset "no sampler, no cache: fails naming the command" begin
        bare = toy_fit(store_at(joinpath(work, "bare")); harness=Harness(1))
        err = root_error(() -> bare.summary)
        @test err isa ArgumentError
        @test occursin("julia --project=test test/toy_fit.jl", sprint(showerror, err))
    end

    packed = pack(fit)

    @testset "pack and unpack" begin
        @test packed.name == "$(fit.key).tar"
        @test isfile(packed.path)
        @test packed.sha256 == bytes2hex(open(DocsFits.Fits.sha256, packed.path))
        # The asset holds the summary entry alone, not the draws.
        @test [entry.path for entry in Tar.list(packed.path)] == ["summary.sjl"]
        @test filesize(packed.path) < 100_000
        # Packing again gives the same bytes.
        @test pack(fit; dir=joinpath(work, "repacked")).sha256 == packed.sha256

        fresh = toy_fit(store_at(joinpath(work, "unpacked")); harness=Harness(1))
        @test !@is_cached(fresh.summary)
        unpack!(fresh, packed.path)
        @test @is_cached(fresh.summary)
        @test fresh.summary == fit.summary

        unfitted = toy_fit(store_at(joinpath(work, "unfitted")); seed=7)
        err = root_error(() -> pack(unfitted))
        @test err isa ArgumentError && occursin("no cached summary", err.msg)
    end

    @testset "published summary survives a cache filename change" begin
        # This is the unchanged public docs-fits release asset, produced before
        # DynamicObjects 0.5.54 changed every cache-entry filename. Its historical
        # inputs keep this check independent of later edits to the docs example.
        # Source: https://github.com/nsiccha/DocsFits.jl/releases/download/docs-fits/49f1c99a106cd24663a12410e28514405760d775.tar
        archive = joinpath(@__DIR__, "fixtures", "49f1c99a106cd24663a12410e28514405760d775.tar")
        @test bytes2hex(open(DocsFits.Fits.sha256, archive)) ==
            "22241a4111efe97ed32adf585762509f63282c26e1186a835fa6a10234a6291f"
        store = store_at(joinpath(work, "published"))
        published = DocsFit("linear regression";
            program="y ~ normal(intercept + slope * x, sigma); intercept, slope ~ normal(0, prior_sd)",
            data=(;
                x=[0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0, 4.5, 5.0, 5.5, 6.0, 6.5, 7.0, 7.5, 8.0, 8.5, 9.0, 9.5],
                y=[-0.24, 1.75, 1.29, 2.36, 2.53, 1.52, 3.44, 3.64, 3.95, 3.85, 4.26, 4.62, 5.11, 5.36, 5.01, 5.43, 5.86, 6.3, 5.7, 6.83],
                sigma=0.5, prior_sd=10.0),
            settings=(; n_chains=4, n_draws=1000), seed=20261111,
            harness=Harness(1), store, command="not available in this test")
        @test published.key == "49f1c99a106cd24663a12410e28514405760d775"
        @test !@is_cached(published.summary)
        unpack!(published, archive)
        @test @is_cached(published.summary)
        summary = docs_summary(published)
        @test summary.key == published.key
        @test summary.tables.coefficients.quantity == ["intercept", "slope"]
        @test length(summary.tables.predictive.x) == 40
        @test !isdir(joinpath(store.cache, "draws"))
    end

    @testset "docs build: fetch by key, never sample" begin
        release = serve(dirname(packed.path))
        try
            calls = SAMPLER_CALLS[]
            docs_store = store_at(joinpath(work, "docs"); url=release.url)
            # The docs side carries no sampler at all.
            docs_fit = toy_fit(docs_store; harness=Harness(1))
            @test !@is_cached(docs_fit.summary)
            summary = docs_summary(docs_fit)
            @test summary == fit.summary
            @test @is_cached(docs_fit.summary)
            @test fit_table(docs_fit, :quantities).quantity == ["theta[1]", "theta[2]"]
            @test SAMPLER_CALLS[] == calls

            # A key the release does not hold: a loud failure naming the local command.
            absent = toy_fit(docs_store; seed=42, harness=Harness(1))
            err = try
                docs_summary(absent)
                nothing
            catch e
                e
            end
            @test err isa MissingFitError
            message = sprint(showerror, err)
            @test occursin("julia --project=test test/toy_fit.jl", message)
            @test occursin(absent.key, message)
            @test occursin("404", message)
            @test !@is_cached(absent.summary)
            @test SAMPLER_CALLS[] == calls
        finally
            close(release.server)
        end
    end

    @testset "a consumer's docs build: fetch by key, render, never sample" begin
        release = serve(dirname(packed.path))
        make = joinpath(@__DIR__, "docsbuild", "make.jl")
        docs(seed, cache, build) = pipeline(ignorestatus(
            `$(Base.julia_cmd()) --startup-file=no --project=$(Base.active_project()) $make $(release.url) $cache $seed $build`);
            stdout=joinpath(work, "docs-$seed.log"), stderr=joinpath(work, "docs-$seed.log"))
        try
            cache = joinpath(work, "docs-cache")
            build = joinpath(work, "docs-build")
            process = run(docs(fit.seed, cache, build))
            log = read(joinpath(work, "docs-$(fit.seed).log"), String)
            @test process.exitcode == 0
            @test occursin("SAMPLER_CALLS=0", log)
            html = read(joinpath(build, "index.html"), String)
            @test occursin("theta[1]", html) && occursin("95 % interval", html)
            @test count("language-vega-lite", html) == 2
            # What docsfits-figure.ts selects for a figure that ends an `@example` block.
            @test occursin(r"<pre><code class=\"language-vega-lite\">[^<]*</code></pre>\s*<p><em>Points from this page</em></p>", html)
            @test occursin(fit.key, html) && occursin("toy normal draws (version 1)", html)
            @test isdir(cache)   # the summary landed in the docs side's own, initially empty, cache

            # A fit the release does not hold fails the build and names the local command.
            process = run(docs(42, joinpath(work, "docs-cache-absent"), joinpath(work, "docs-build-absent")))
            log = read(joinpath(work, "docs-42.log"), String)
            @test process.exitcode != 0
            @test occursin("MissingFitError", log)
            @test occursin("julia --project=test test/toy_fit.jl", log)
            @test !occursin("SAMPLER_CALLS", log)
        finally
            close(release.server)
        end
    end

    @testset "pages" begin
        quantities = string(quantity_table(fit, :quantities))
        @test occursin("95 % interval", quantities) && occursin("R-hat", quantities)
        @test occursin("bulk ESS", quantities) && occursin("tail ESS", quantities)
        @test occursin("theta[1]", quantities) && occursin("mg/L", quantities)
        @test occursin("360", quantities) && occursin("320", quantities)   # ESS as integers
        only_first = string(quantity_table(fit, :quantities; select=row -> row.quantity == "theta[1]"))
        @test !occursin("theta[2]", only_first)

        receipt = string(receipt_table(fit))
        @test occursin(fit.key, receipt) && occursin("n_chains=2, n_draws=200", receipt)

        ppc = string(results_table(fit, :ppc; columns=[:x => "x", :q50 => "median"]))
        tables = (quantity_table(fit, :quantities), receipt_table(fit), results_table(fit, :ppc))
        @test all(==(0) ∘ interpolated_values, tables)   # Documenter reads every cell as text
        @test occursin("median", ppc) && occursin("2.5", ppc)
        @test_throws ArgumentError results_table(fit, :ppc; columns=[:nope => "nope"])
        @test_throws ArgumentError quantity_table(fit, :ppc)
        @test_throws ArgumentError fit_table(fit, :nope)

        figure = fit_figure(fit, :ppc; caption="Posterior predictive bands") do rows
            data(rows) * mapping(:x, :q50) * lineribbon(bands=[:q025 => :q975])
        end
        @test figure isa Markdown.MD
        code = figure.content[1]
        @test code isa Markdown.Code && code.language == "vega-lite"
        @test occursin("\"\$schema\"", code.code) && occursin("vega-lite", code.code)
        @test occursin("Posterior predictive bands", string(figure))

        installed = DocsFits.vitepress_theme_install(joinpath(work, "theme"))
        @test basename.(installed) == ["docsfits-figure.ts"]
        @test occursin("export function setupVegaFigures", read(only(installed), String))
    end

    @testset "upload and release commands" begin
        local_block = upload_command(packed)
        remote_block = upload_command(packed; host="gordito")
        for block in (local_block, remote_block, release_command(store))
            @test success(`bash -n -c $block`)
        end
        @test occursin(packed.sha256, local_block) && occursin(packed.name, local_block)
        @test occursin("cp '$(packed.path)'", local_block)
        @test occursin("ssh -- 'gordito' ", remote_block)
        @test occursin("repo='nsiccha/DocsFitsToy.jl'", local_block)
        @test occursin("gh release upload", local_block)
        @test occursin("--prerelease", release_command(store))
        printed = sprint(io -> publish(fit; io))
        @test occursin(packed.sha256, printed) && occursin("toy model", printed)
    end

    # The command block targets a POSIX host; the fixture supplies executable
    # shell stand-ins for ssh/gh/curl, with no network or publication.
    Sys.isunix() && include("upload_command.jl")
    include("pages.jl")
    include("figures_plugin.jl")
    include("changelog.jl")
    include("install.jl")
    include("lint.jl")
end
