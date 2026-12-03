# The generated head and files must describe the same installed runtime.
include(joinpath(@__DIR__, "..", "docs", "vega-runtime.jl"))
@testset "VitePress runtime assets" begin
    mktempdir() do dir
        head = joinpath(dir, "src", ".vitepress", "vega-runtime.mts")
        @test write_vega_runtime(head) == head
        text = read(head, String)
        @test all(url -> occursin(repr(url), text), vega_cdn_urls())
        @test all(hash -> occursin(repr(hash), text), vega_sri_hashes())
        @test count("sha384-", text) == 3
        generated = joinpath(dir, "src", "public", "aov")
        for file in ("aov-runtime.js", "aov.css")
            bytes = read(joinpath(vega_vendor_dir(), file))
            stem, ext = splitext(file)
            name = stem * "-" * bytes2hex(sha256(bytes)) * ext
            @test read(joinpath(generated, name)) == bytes
            @test occursin(repr(name), text)
        end
        @test length(readdir(generated)) == 2
        @test write_vega_runtime(head) == head
        @test read(head, String) == text
    end
end
