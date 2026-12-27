# .github/install.jl follows [sources] pins and refuses two that disagree. The
# packages here are local Git repositories; nothing is downloaded or installed.
module Install
using Test, TOML
include(joinpath(dirname(@__DIR__), ".github", "install.jl"))

git(dir, args...) = readchomp(`git -C $dir -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false $args`)

function write_project(dir; deps=[], sources=Dict())
    project = Dict("deps" => Dict(name => "11111111-1111-4111-8111-111111111111" for name in deps),
                   "sources" => sources)
    open(io -> TOML.print(io, project), joinpath(mkpath(dir), "Project.toml"), "w")
    return joinpath(dir, "Project.toml")
end

"Commit a package's Project.toml (and that of a second package in `lib/Sub`), and return the commit."
function commit_package(dir; kwargs...)
    isdir(dir) || run(`git init -q $dir`)
    write_project(dir; kwargs...)
    write_project(joinpath(dir, "lib", "Sub"))
    git(dir, "add", "-A")
    git(dir, "commit", "-q", "--allow-empty", "-m", "Commit")
    return git(dir, "rev-parse", "HEAD")
end

@testset "Installing pinned packages" begin
    work = realpath(mktempdir())
    leaf, middle = joinpath(work, "Leaf"), joinpath(work, "Middle")
    old = commit_package(leaf)
    new = commit_package(leaf)
    git(leaf, "branch", "current")
    source(url, rev; kwargs...) = Dict("url" => url, "rev" => rev, (String(k) => v for (k, v) in kwargs)...)
    unused = source(joinpath(work, "missing"), "main")
    pin = commit_package(middle; deps=["Leaf"], sources=Dict("Leaf" => source(leaf, new), "OnlyInTests" => unused))
    packages(sources) = pinned_packages(write_project(joinpath(work, "env"); sources), realpath(mktempdir(work)))

    # A dependency's pins are followed, except those of its own tests.
    found = packages(Dict("Middle" => source(middle, pin)))
    @test keys(found) == Set(["Middle", "Leaf"])
    @test commit(found["Leaf"].dir) == new

    # A branch and a commit agree while the branch is at that commit.
    found = packages(Dict("Middle" => source(middle, pin), "Leaf" => source(leaf, "current")))
    @test commit(found["Leaf"].dir) == new

    # Two packages of one repository come from one clone.
    found = packages(Dict("Leaf" => source(leaf, "current"), "Sub" => source(leaf, new; subdir="lib/Sub")))
    @test found["Sub"].dir == joinpath(found["Leaf"].dir, "lib", "Sub")

    # Different commits stop the script. The message names both and who pins them.
    git(leaf, "branch", "previous", old)
    message = try
        packages(Dict("Middle" => source(middle, pin), "Leaf" => source(leaf, "previous")))
        ""
    catch err
        sprint(showerror, err)
    end
    @test occursin("Leaf:\n  the installed environment pins $leaf at previous (commit $old)\n  Middle pins $leaf at $new", message)

    # The checkout under test replaces a dependency's pin of the same package.
    found = packages(Dict("Middle" => source(middle, pin), "Leaf" => Dict("path" => leaf)))
    @test found["Leaf"].dir == leaf

    # A sibling of the clone directory is still a checkout. A replaced pin
    # must not require network access or even a reachable repository.
    clones = mkdir(joinpath(work, "Le"))
    @test is_checkout(joinpath(leaf, "Project.toml"), clones)
    @test !is_checkout(joinpath(clones, "Leaf", "Project.toml"), clones)
    unavailable = commit_package(middle; deps=["Leaf"], sources=Dict("Leaf" => unused))
    project = write_project(joinpath(work, "env"); sources=Dict(
        "Middle" => source(middle, unavailable), "Leaf" => Dict("path" => leaf)))
    @test pinned_packages(project, clones)["Leaf"].dir == leaf
end
end
