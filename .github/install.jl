# Install an environment at the commits its Project.toml and its dependencies pin
# in [sources]. Julia 1.10 ignores [sources], so a CI job runs this instead of
# `Pkg.instantiate()`:
#
#     julia --project=test .github/install.jl
#
# This file names no package. Another repository fetches it with git at a fixed
# commit and runs it the same way (see the guide, docs/src/index.md). A path
# source, such as `DocsFits = {path = ".."}`, selects the checkout under test.
#
# Every version of Julia gets the same packages. If two pins name different
# commits of one package, the script stops before it installs anything.
# It rewrites the environment's Project.toml: run it in a disposable checkout.
using Pkg, TOML

commit(dir) = readchomp(`git -C $dir rev-parse HEAD`)

# The directory of every package that `project_file` and, in turn, its pinned
# dependencies name in [sources]. Clones go to `clones`, one for each commit, so
# two pins agree exactly when they lead to the same directory.
function pinned_packages(project_file, clones)
    clone_of = Dict{Any,String}()  # both (url, rev) and commit => clone
    function clone(name, url, rev)
        get!(clone_of, (url, rev)) do
            dir = mktempdir(clones; prefix="$name-", cleanup=false)
            run(`git init -q $dir`)
            run(`git -C $dir fetch -q --depth=1 $url $rev`)
            run(`git -C $dir checkout -q --detach FETCH_HEAD`)
            get!(clone_of, commit(dir), dir)
        end
    end

    packages = Dict{String,@NamedTuple{dir::String, pin::String}}()
    disagreements = String[]
    queue = [(project_file, "the installed environment")]
    for (file, owner) in queue  # grows while packages are found
        project = TOML.parsefile(file)
        for (name, source) in sort!(collect(get(project, "sources", Dict())); by=first)
            # A dependency also pins packages that only its own tests use.
            file == project_file || haskey(get(project, "deps", Dict()), name) || continue
            if haskey(source, "path")
                dir = realpath(joinpath(dirname(file), source["path"]))
                pin = "$owner takes it from $dir"
            else
                url, rev = source["url"], get(source, "rev", "HEAD")
                root = clone(name, url, rev)
                dir = realpath(joinpath(root, get(source, "subdir", "")))
                pin = "$owner pins $url at $rev"
                commit(root) == rev || (pin *= " (commit $(commit(root)))")
            end
            known = get(packages, name, nothing)
            if known === nothing
                packages[name] = (; dir, pin)
                push!(queue, (joinpath(dir, "Project.toml"), name))
            elseif known.dir != dir && startswith(known.dir, clones)
                # A checkout under test, outside `clones`, replaces every pin.
                push!(disagreements, "$name:\n  $(known.pin)\n  $pin")
            end
        end
    end
    isempty(disagreements) ||
        error("[sources] pins disagree. Pin one commit for each package.\n", join(disagreements, "\n"))
    return packages
end

function install(project_file=Base.active_project())
    clones = realpath(mktempdir(get(ENV, "RUNNER_TEMP", tempdir()); cleanup=false))
    packages = pinned_packages(project_file, clones)
    foreach(name -> println(name, ": ", packages[name].pin), sort!(collect(keys(packages))))

    # Julia 1.11+ rejects URL sources beside path develops. Take [sources] out
    # while resolving, then restore the checkouts under test, which tests may read.
    dirs = [package.dir for package in values(packages)]
    files = joinpath.(dirs, "Project.toml")
    originals = [file => read(file) for file in files if !startswith(file, clones)]
    try
        for file in [project_file; files]
            project = TOML.parsefile(file)
            delete!(project, "sources")
            open(io -> TOML.print(io, project), file, "w")
        end
        Pkg.develop([PackageSpec(; path) for path in dirs])
        Pkg.instantiate()
    finally
        foreach(((file, original),) -> write(file, original), originals)
    end
end

abspath(PROGRAM_FILE) == @__FILE__() && install()
