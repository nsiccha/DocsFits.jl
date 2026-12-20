# Run in a disposable CI checkout with --project=test or --project=docs.
using Pkg, TOML

function install()
    root = dirname(@__DIR__)
    env = dirname(Base.active_project())
    deps = mktempdir(ENV["RUNNER_TEMP"]; cleanup=false)
    paths = Dict("DocsFits" => root)

    # Julia 1.10 ignores [sources]. AlgebraOfVega brings the other unregistered
    # dependencies. Only its runtime dependencies belong in these environments.
    for dir in (root, env, joinpath(deps, "AlgebraOfVega"))
        project = TOML.parsefile(joinpath(dir, "Project.toml"))
        for (name, source) in project["sources"]
            haskey(project["deps"], name) || continue
            haskey(paths, name) && continue
            path = joinpath(deps, name)
            run(`git clone -q --no-checkout $(source["url"]) $path`)
            run(`git -C $path checkout -q $(source["rev"])`)
            paths[name] = path
        end
    end

    # Julia 1.11+ rejects URL sources alongside path develops. Restore the
    # package project afterwards so the installation example can be tested.
    package = joinpath(root, "Project.toml")
    original = read(package)
    try
        for dir in (env, values(paths)...)
            file = joinpath(dir, "Project.toml")
            project = TOML.parsefile(file)
            haskey(project, "sources") || continue
            delete!(project, "sources")
            open(io -> TOML.print(io, project), file, "w")
        end
        Pkg.develop([PackageSpec(; path) for path in values(paths)])
        Pkg.instantiate()
    finally
        write(package, original)
    end
end

install()
