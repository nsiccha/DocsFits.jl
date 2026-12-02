using Test, SHA, DocsFits

@testset "upload commands preserve literal paths" begin
    mktempdir() do work
        bin = mkpath(joinpath(work, "bin"))
        # OpenSSH joins command arguments with spaces and passes the result to
        # a remote shell. Reproduce that second parse without a network or gh.
        scripts = Dict(
            "ssh" => raw"""
                #!/bin/sh
                [ "$1" != -- ] || shift
                [ "$1" = fixture-host ] || exit 91
                shift
                exec sh -c "$*"
                """,
            "gh" => raw"""
                #!/bin/sh
                [ "$1 $2" = 'release view' ] || exit 92
                case "$*" in *--json*) echo fixture.tar ;; esac
                """,
            "curl" => raw"""
                #!/bin/sh
                [ "$1" = -fsSL ] && [ "$3" = -o ] || exit 93
                cp "$DOCSFITS_TEST_ASSET" "$4"
                """,
        )
        for (name, body) in scripts
            path = joinpath(bin, name)
            write(path, body)
            chmod(path, 0o755)
        end
        store = FitStore(; repo="example/fixture", cache=joinpath(work, "cache"))
        for name in ("plain", "space in path", "a'quote",
                     raw"literal $HOME `printf substituted` $(touch injected) *")
            dir = mkpath(joinpath(work, name))
            path = joinpath(dir, "fixture.tar")
            write(path, "summary bytes for " * name)
            packed = PackedFit("fixture", "key", path, "fixture.tar",
                               bytes2hex(open(sha256, path)), store)
            for host in (nothing, "fixture-host")
                block = upload_command(packed; host)
                cmd = Cmd(`bash -c $block`; dir=work)
                cmd = addenv(cmd, "PATH" => bin * ":" * ENV["PATH"],
                             "DOCSFITS_TEST_ASSET" => path)
                logfile = joinpath(work, "command.log")
                process = open(logfile, "w") do output
                    run(pipeline(ignorestatus(cmd); stdout=output, stderr=output))
                end
                log = read(logfile, String)
                @test process.exitcode == 0
                @test occursin("serves " * packed.sha256, log)
                @test !ispath(joinpath(work, "injected"))
            end
        end
    end
end
