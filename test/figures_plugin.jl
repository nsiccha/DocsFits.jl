# DocsFits.figures_plugin in a DocumenterVitepress build, up to the files VitePress
# reads. Node (DocumenterVitepress ships it) then loads each generated config.
module FiguresPluginTests

using Test, DocsFits, AlgebraOfVega, Documenter

@testset "the plugin names the packages to load" begin
    @test_throws "load both in docs/make.jl" DocsFits.figures_plugin()
end

using DocumenterVitepress

"Build a site of one page, with `files` in its `.vitepress` folder, and return VitePress's input folder."
function vitepress_input(plugin; files...)
    root = realpath(mktempdir())
    settings = mkpath(joinpath(root, "src", ".vitepress"))
    write(joinpath(root, "src", "index.md"), "# Home\n")
    for (name, text) in files
        write(joinpath(settings, name === :config ? "config.mts" : joinpath(mkpath(joinpath(settings, "theme")), "index.ts")), text)
    end
    makedocs(; root, source="src", build="build", sitename="Site", plugins=[plugin], remotes=nothing,
        pages=["index.md"], checkdocs=:none, doctest=false,
        format=MarkdownVitepress(; repo="github.com/nsiccha/Site.jl", devbranch="main", build_vitepress=false))
    joinpath(root, "build", ".documenter")
end

"The `head` entries of a generated config, one `tag file-or-url` line each."
function head_entries(input)
    config = joinpath(input, ".vitepress", "config.mts")
    script = """
    const { default: site } = await import(process.argv[1])
    console.log(site.title)
    for (const [tag, { src, href }] of site.head) console.log(tag, src ?? href)
    """
    readlines(`$(DocumenterVitepress.nodejs_cmd()) --input-type=module -e $script $("file://" * (Sys.iswindows() ? "/" : "") * replace(config, '\\' => '/'))`)
end

@testset "a site on the default theme needs only the plugin" begin
    input = vitepress_input(DocsFits.figures_plugin())
    script = joinpath(DocsFits.THEME_ASSETS, "docsfits-figure.ts")
    @test occursin("export const enhanceApp", read(script, String))
    theme = read(joinpath(input, ".vitepress", "theme", "index.ts"), String)
    name = match(r"import \{ enhanceApp as (\w+) \} from (\S+);", theme)
    @test name[2] == repr(script)
    @test occursin("$(name[1])({ app, router, siteData });", theme)
    config = read(joinpath(input, ".vitepress", "config.mts"), String)
    @test count(r"^export default"m, config) == 1
end

@testset "the plugin extends whatever configuration a site exports" begin
    entries = "base: 'REPLACE_ME_DOCUMENTER_VITEPRESS', title: 'Mine'"
    head = "head: [['link', { href: 'icon.svg' }]]"
    for (config, own) in (
        "export default { $entries, $head }\n" => ["link icon.svg"],
        "export default {\n  $entries,\n}" => String[],
        "const config = { $entries, $head }\nexport default async () => {\n  return config\n}\n" => ["link icon.svg"],
    )
        input = vitepress_input(DocsFits.figures_plugin(; source=:vendor); config)
        title, entries_found... = head_entries(input)
        @test title == "Mine"
        @test entries_found[eachindex(own)] == own
        added = entries_found[(length(own) + 1):end]
        # Vega, Vega-Lite and Vega-Embed, then AlgebraOfVega's style and script.
        @test first.(split.(added)) == ["script", "script", "script", "link", "script"]
        for entry in added
            file = match(r" /(?:Site\.jl/)?(aov/\S+)$", entry)[1]
            @test isfile(joinpath(input, "public", file))
        end
    end

    @test_throws "exactly one line that starts with `export default`" vitepress_input(
        DocsFits.figures_plugin(); config="const site = { $entries }\nexport { site as default }\n")
end

end # module FiguresPluginTests
