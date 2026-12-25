using Documenter, DocumenterVitepress, DocsFits
import AlgebraOfVega # DocsFits.figures_plugin takes the figures' scripts from it

# The example page's fit. The docs build constructs it with a version-only
# harness: it fetches the summary from the docs-fits release and never samples.
const DOCS_DIR = @__DIR__
include(joinpath(DOCS_DIR, "fits.jl"))
const EXAMPLE_FIT = regression_fit(Harness(HARNESS_VERSION))

makedocs(
    sitename = "DocsFits.jl",
    modules  = [DocsFits],
    plugins  = [DocsFits.figures_plugin()],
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
