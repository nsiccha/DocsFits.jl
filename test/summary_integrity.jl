@testset "local fitting reuses the saved results for the requested seed" begin
    function read_seed(store, seed, expected_calls)
        fit = toy_fit(store; seed)
        before = SAMPLER_CALLS[]
        summary = fit.summary
        @test SAMPLER_CALLS[] - before == expected_calls
        receipt = Dict(summary.receipt)
        @test summary.key == fit.key == receipt["key"]
        @test receipt["seed"] == string(seed)
        @test @is_cached(fit.summary)
        run = fit.fit_run
        @test @is_cached(run.sampled)
        return summary
    end

    store = store_at(mktempdir())
    seed11 = read_seed(store, 11, 1)

    # Hold the seed 11 draws mapped while the key changes. Windows then
    # refuses to delete their file, yet the old run must not be reused.
    sampled = SAMPLER_CALLS[]
    mapped = toy_fit(store; seed=11).draws
    @test SAMPLER_CALLS[] == sampled
    snapshot = copy(mapped)
    @test read_seed(store, 11, 0) == seed11
    seed12 = read_seed(store, 12, 1)
    @test seed12.key != seed11.key
    @test seed12.tables != seed11.tables
    earlier = toy_fit(store; seed=11)
    run = earlier.fit_run
    @test !@is_cached(earlier.summary)
    @test !@is_cached(run.sampled)
    @test read_seed(store, 11, 1).tables == seed11.tables
    @test mapped == snapshot
end

@testset "draws and receipt always come from the same sample" begin
    function check_run(dir)
        calls = Ref(0)
        function sample(fit)
            run = (calls[] += 1)
            (; draws=fill(Float64(run), 1, 2, 1), run)
        end
        summarize(fit, draws, info) = (; result=(; value=[first(draws)], number=[info.run]))
        harness = Harness(1; sample, summarize)
        store = store_at(dir)
        fresh() = toy_fit(store; harness)

        # A draws-only request used to leave half a run for the next reader.
        @test first(fresh().draws) == 1
        @test calls[] == 1
        reader = fresh()
        summary = reader.summary
        @test calls[] == 1
        @test summary.tables.result == (; value=[1.0], number=[1])
        @test Dict(summary.receipt)["run"] == "1"
        @test docs_summary(fresh()) == summary

        rm(@cache_path(reader.summary))
        @test fresh().summary == summary
        @test calls[] == 1

        # Use copies so a live mapping cannot prevent removal on Windows.
        for damage in ("missing", "truncated", "0.1.7 layout")
            backup = store_at(mkdir(joinpath(dir, damage)))
            cp(store.cache, backup.cache)
            fit = toy_fit(backup; harness)
            run = fit.fit_run
            rm(@cache_path(fit.summary))
            path = @cache_path(run.sampled)
            if damage == "0.1.7 layout"   # sampler information without the run's receipt
                original = fresh().fit_run.sampled
                open(path, "w") do io
                    serialize(io, original.info)
                    DynamicObjects.save(Val(:mmap), io, original.draws)
                end
            end
            next_run = calls[] + 1
            rebuilt = if damage == "missing"
                rm(path)
                fit.summary
            else
                damage == "truncated" && open(io -> truncate(io, filesize(io) - 1), path, "r+")
                @test_logs (:warn,) match_mode=:any fit.summary
            end
            @test calls[] == next_run
            @test rebuilt.tables.result == (; value=[Float64(next_run)], number=[next_run])
            @test Dict(rebuilt.receipt)["run"] == string(next_run)
            @test docs_summary(toy_fit(backup; harness)) == rebuilt
        end
    end
    mktempdir(check_run)
end

# A receipt names the run behind the numbers. Commits made while the sampler runs,
# or before a cached run is summarized, did not produce them.
@testset "the receipt records the source the fit was sampled from" begin
    mktempdir() do dir
        git(args...) = readchomp(pipeline(
            `git -C $dir -c user.name=toy -c user.email=toy@example.invalid -c commit.gpgsign=false $args`;
            stderr=devnull))
        commit(message) = (git("commit", "--quiet", "--allow-empty", "-m", message); git("rev-parse", "HEAD"))
        git("init", "--quiet")
        write(joinpath(dir, ".gitignore"), "cache/\n")
        git("add", ".gitignore")
        sampled_at = commit("sampled")
        harness = Harness(1; summarize=toy_summarize,
                          sample=fit -> (out = toy_sample(fit); commit("during sampling"); out))
        store = store_at(dir)
        @test size(toy_fit(store; harness).draws) == (2, 200, 2)
        write(joinpath(dir, "later.jl"), "uncommitted")
        fit = toy_fit(store; harness)
        receipt = Dict(fit.summary.receipt)
        @test receipt["commit"] == sampled_at != git("rev-parse", "HEAD")
        @test receipt["uncommitted_changes"] == "none"

        rm(@cache_path(fit.summary))
        calls = SAMPLER_CALLS[]
        @test toy_fit(store; harness).summary.receipt == fit.summary.receipt
        @test SAMPLER_CALLS[] == calls
    end
end

# Isolated toy stores only. No sampler on the docs or publication paths,
# including when the supplied harness could recover by computing a new fit.
@testset "saved summaries" begin
    work = mktempdir()
    a = toy_fit(store_at(joinpath(work, "a")))
    b = toy_fit(store_at(joinpath(work, "b")); seed=42)
    expected = a.summary
    other = b.summary
    cached = @cache_path(a.summary)
    good = read(cached)
    swapped = read(@cache_path(b.summary))
    packed = pack(a)
    other_packed = pack(b)
    original = read(packed.path)
    calls = SAMPLER_CALLS[]

    function archive(name, bytes)
        mktempdir(work) do dir
            write(joinpath(dir, name), bytes)
            Tar.create(dir, tempname(work))
        end
    end

    # 0.1.3 packed the cache directory. Preserve that writer's actual name
    # here so a future change in the local cache layout cannot weaken the test.
    legacy = "k2_summary_a728acab4062e341c61beb8c2cef59e297284593_88dbfcc79ef1013a8da38f40d2590c2399ee42db.sjl"
    @testset "both archive layouts restore the original bytes" begin
        for path in (packed.path, archive(legacy, good))
            fresh = toy_fit(store_at(mktempdir(work)); harness=Harness(1))
            @test unpack!(fresh, path) === fresh
            @test read(@cache_path(fresh.summary)) == good
            @test docs_summary(fresh) == expected
            @test only(Tar.list(pack(fresh).path)).path == "summary.sjl"
            @test !isdir(joinpath(fresh.store.cache, "draws"))
        end
    end

    @testset "only one regular summary member" begin
        @test_throws ArgumentError unpack!(a, archive("unrelated.sjl", good))
        @test_throws ArgumentError unpack!(a, archive(replace(legacy, "a728" => "0000"), good))
        @test_throws ArgumentError unpack!(a, Tar.create(mktempdir(work), tempname(work)))
        truncated = tempname(work)
        write(truncated, original[1:528]) # header plus just 16 bytes of the member
        @test_throws EOFError unpack!(a, truncated)
        # Handwritten headers work on hosts without filesystem symlink rights.
        for kind in (:symlink, :hardlink, :directory, :duplicate, :extra)
            path = tempname(work)
            open(path, "w") do io
                if kind in (:duplicate, :extra, :hardlink)
                    Tar.write_header(io, Tar.Header("summary.sjl", :file, 0o644, length(good), ""))
                    write(io, good, zeros(UInt8, mod(-length(good), 512)))
                end
                name = kind === :extra ? legacy : "summary.sjl"
                type = kind in (:duplicate, :extra) ? :file : kind
                link = kind in (:symlink, :hardlink) ? "summary.sjl" : ""
                Tar.write_header(io, Tar.Header(name, type, 0o644, 0, link))
            end
            @test_throws ArgumentError unpack!(a, path)
        end
        @test read(cached) == good
    end

    @testset "bad imports and publication preserve good data" begin
        @test_throws ArgumentError unpack!(a, other_packed.path)
        @test read(cached) == good
        @test docs_summary(toy_fit(a.store)) == expected
        bad_receipt = IOBuffer()
        serialize(bad_receipt, (; expected..., receipt=other.receipt))
        missing_fields = IOBuffer()
        serialize(missing_fields, (; key=a.key))
        bad_table = IOBuffer()
        serialize(bad_table, (; expected..., tables=(; result=(; x=[1], y=[1, 2]))))
        for bytes in (swapped, good[1:16], UInt8[], b"not a summary", [good; 0x00],
                      take!(bad_receipt), take!(missing_fields), take!(bad_table))
            for name in ("summary.sjl", legacy)
                @test_throws ArgumentError unpack!(a, archive(name, bytes))
                @test read(cached) == good
            end
            # A is still in memory. Publication must validate what it copies.
            write(cached, bytes)
            @test a.summary === expected
            @test_throws ArgumentError docs_summary(a)
            @test_throws ArgumentError pack(toy_fit(a.store))
            commands = IOBuffer()
            @test_throws ArgumentError publish(a; io=commands)
            @test isempty(take!(commands))
            @test read(packed.path) == original
            @test read(cached) == bytes
            write(cached, good)
        end
        @test pack(a).sha256 == packed.sha256
    end

    @testset "a failed download is retryable without sampling" begin
        dir = mktempdir(work)
        path = joinpath(dir, packed.name)
        release = serve(dir)
        try
            @testset "only a valid replacement prunes the previous key" begin
                store = store_at(mktempdir(work); url=release.url)
                previous = toy_fit(store; seed=b.seed)
                unpack!(previous, other_packed.path)
                reader = toy_fit(store)
                cp(other_packed.path, path)
                @test_throws ArgumentError docs_summary(reader)
                @test read(@cache_path(previous.summary)) == swapped
                cp(packed.path, path; force=true)
                @test docs_summary(reader) == expected
                @test !isfile(@cache_path(previous.summary))
            end
            @testset "a repair takes precedence over stale memory" begin
                store = store_at(mktempdir(work); url=release.url)
                reader = toy_fit(store)
                target = @cache_path(reader.summary)
                mkpath(dirname(target))
                write(target, swapped)
                # Simulate a process that already loaded a previously poisoned entry.
                @test reader.summary == other
                @test_throws ArgumentError docs_summary(reader)
                @test fetch!(reader) === reader
                @test docs_summary(reader) == expected
                @test pack(reader).sha256 == packed.sha256
            end
            for harness in (TOY_HARNESS, Harness(1)), bytes in (swapped, good[1:16])
                store = store_at(mktempdir(work); url=release.url)
                reader = toy_fit(store; harness)
                target = @cache_path(reader.summary)
                before = length(release.requests)
                cp(archive("summary.sjl", bytes), path; force=true)
                err = root_error(() -> docs_summary(reader))
                @test err isa ArgumentError
                @test occursin(reader.key, sprint(showerror, err))
                @test occursin(asset_url(reader), sprint(showerror, err))
                @test occursin("fetch!", sprint(showerror, err))
                @test !ispath(target)
                @test length(release.requests) == before + 1
                cp(packed.path, path; force=true)
                @test docs_summary(reader) == expected
                @test docs_summary(toy_fit(store; harness)) == expected
                @test length(release.requests) == before + 2

                # Corrupt local bytes must fail even with a working sampler.
                write(target, bytes)
                @test_throws ArgumentError docs_summary(reader)
                @test_throws ArgumentError pack(reader)
                @test read(target) == bytes
                @test length(release.requests) == before + 2
                @test fetch!(reader) === reader
                @test docs_summary(reader) == expected
                @test length(release.requests) == before + 3
                @test !isdir(joinpath(store.cache, "draws"))
                @test SAMPLER_CALLS[] == calls
            end
        finally
            close(release.server)
        end
    end
end
