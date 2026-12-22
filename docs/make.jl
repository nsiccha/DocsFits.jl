using Documenter, DocumenterVitepress, DocsFits
using AlgebraOfVega: write_vitepress_head

# The example page's fit. The docs build constructs it with a version-only
# harness: it fetches the summary from the docs-fits release and never samples.
const DOCS_DIR = @__DIR__
include(joinpath(DOCS_DIR, "fits.jl"))
const EXAMPLE_FIT = regression_fit(Harness(HARNESS_VERSION))

# The script that draws ```vega-lite figures, from DocsFits' own assets.
DocsFits.vitepress_theme_install(joinpath(DOCS_DIR, "src", ".vitepress", "theme"))
# The scripts and styles those figures need, for config.mts's `head`.
write_vitepress_head(joinpath(DOCS_DIR, "src", ".vitepress", "vega-head.mts"), joinpath(DOCS_DIR, "src", "public"))

makedocs(
    sitename = "DocsFits.jl",
    modules  = [DocsFits],
    format   = DocumenterVitepress.MarkdownVitepress(
        repo = "github.com/nsiccha/DocsFits.jl",
        devurl = "dev",
        devbranch = "master",
    ),
    pages = [
        "Home" => "index.md",
        "Example" => "example.md",
        "API"  => "api.md",
    ],
    checkdocs = :none,
    # A fit missing from the release fails the build instead of leaving an empty table.
    warnonly = Documenter.except(:eval_block),
)

DocumenterVitepress.deploydocs(
    repo = "github.com/nsiccha/DocsFits.jl",
    devbranch = "master",
    push_preview = true,
)
