module DocsFitsDocumenterVitepressExt

using AlgebraOfVega: AlgebraOfVega
using DocsFits: THEME_ASSETS
using DocumenterVitepress: DocumenterVitepress, Documenter

struct FiguresPlugin <: Documenter.Plugin
    "Files to add to the site's public folder: AlgebraOfVega's `aov` folder."
    public::String
end

const HAS_HOOK = isdefined(DocumenterVitepress, :vitepress_enhance_app)

function FiguresPlugin(; source::Symbol)
    HAS_HOOK || error("DocsFits.figures_plugin needs a DocumenterVitepress with the hook " *
        "`vitepress_enhance_app`: version 0.3.15 or later of https://github.com/nsiccha/DocumenterVitepress.jl. " *
        "This site has version $(pkgversion(DocumenterVitepress)).")
    public = mktempdir()
    # The module travels with the files it loads, so the built site stays complete
    # for a later preview.
    AlgebraOfVega.write_vitepress_head(joinpath(public, "aov", "vega-head.mts"), public; source)
    FiguresPlugin(public)
end

DocumenterVitepress.vitepress_assets(plugin::FiguresPlugin) = [plugin.public]

@static if HAS_HOOK
    DocumenterVitepress.vitepress_enhance_app(::FiguresPlugin) =
        [(name="enhanceApp", import_path=joinpath(THEME_ASSETS, "docsfits-figure.ts"))]
end

# Extend what the site exports instead of editing its `head` list: the export can
# be an object or a function, and need not have such a list.
function DocumenterVitepress.vitepress_config_transform(::FiguresPlugin, config::String)
    site_export = r"^export\s+default\b"m
    count(site_export, config) == 1 || error("DocsFits.figures_plugin extends the site's configuration: " *
        "`.vitepress/config.mts` must have exactly one line that starts with `export default`.")
    replace(config, site_export => "const docsFitsSite: any =") * """

    // DocsFits.figures_plugin: the scripts and styles that draw the figures.
    import docsFitsHead from '../public/aov/vega-head.mts'
    const docsFitsConfig = await (typeof docsFitsSite === 'function' ? docsFitsSite() : docsFitsSite)
    export default {
      ...docsFitsConfig,
      head: [...(docsFitsConfig.head ?? []), ...docsFitsHead(docsFitsConfig.base ?? '/')],
    }
    """
end

end # module
