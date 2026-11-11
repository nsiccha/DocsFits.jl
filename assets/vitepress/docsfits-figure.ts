// Build-time figures for VitePress docs pages (DocsFits.jl).
//
// `DocsFits.vega_figure` / `DocsFits.fit_figure` emit a figure as a fenced
// ```vega-lite block holding its Vega-Lite specification as JSON. VitePress
// renders that as
//
//     <div class="language-vega-lite …"><button …><span …><pre><code>…</code></pre></div>
//
// and this module swaps a chart in for the whole wrapper.
//
// Why a code fence: it is the one construct a generated string crosses
// untouched. Markdown reads `$schema` as math and `_` as emphasis outside a
// fence, DocumenterVitepress escapes `<`/`>` in text nodes, and `@raw html`
// is static. Inside a fence Markdown does not interpret, and VitePress marks
// code blocks `v-pre`, so Vue does not either. Read `textContent`: Shiki may
// split the JSON across styled spans, and `textContent` restores it exactly.
//
// The runtime: load vega, vega-lite and vega-embed in `config.mts`'s `head`,
// at the versions AlgebraOfVega's `vega_cdn_urls()` returns, for example
//
//     ['script', {src: 'https://cdn.jsdelivr.net/npm/vega@5.33.1'}],
//     ['script', {src: 'https://cdn.jsdelivr.net/npm/vega-lite@5.23.0'}],
//     ['script', {src: 'https://cdn.jsdelivr.net/npm/vega-embed@6.29.0'}],
//
// If the runtime never arrives the fence is left alone, still showing the
// specification and with it the figure's numbers.
//
// Wire it in `theme/index.ts`:
//
//     import { setupVegaFigures } from './docsfits-figure'
//     export default { extends: DefaultTheme, enhanceApp({ router }) { setupVegaFigures(router) } }
//
// The same mechanism as WarmupHMC's `docs/src/.vitepress/theme/vega-figure.ts`.

declare const vegaEmbed: any

// Vega cannot read CSS custom properties, so the docs' light/dark colours are
// handed over explicitly and re-applied when the reader toggles the theme.
function vegaConfig(dark: boolean) {
  const fg = dark ? '#c9d1d9' : '#3c3c43'
  const muted = dark ? '#8b949e' : '#67676c'
  const grid = dark ? 'rgba(255,255,255,0.10)' : 'rgba(60,60,67,0.12)'
  return {
    background: 'transparent',
    axis: {
      labelColor: muted, titleColor: fg,
      domainColor: grid, tickColor: grid, gridColor: grid,
    },
    legend: { labelColor: muted, titleColor: fg },
    header: { labelColor: fg, titleColor: fg },
    title: { color: fg, subtitleColor: muted },
    view: { stroke: 'transparent' },
  }
}

const isDark = () => document.documentElement.classList.contains('dark')

// Every ```vega-lite block on the page; `[class*=]` tolerates the other
// classes VitePress adds to the wrapper.
const blocks = () =>
  Array.from(document.querySelectorAll<HTMLElement>('div[class*="language-vega-lite"]'))

// AlgebraOfVega exports a theme-following colour (`visual(...; color=:ink)`) as
// the named style `aov-ink`, fixed at #333 outside AlgebraOfVega's own runtime;
// draw it in the docs' text colour instead, so it reads in both themes.
function themed(spec: any, dark: boolean) {
  const ink = spec?.config?.style?.['aov-ink']
  if (!ink) return spec
  const copy = structuredClone(spec)
  copy.config.style['aov-ink'] = { ...ink, color: vegaConfig(dark).title.color }
  return copy
}

function embed(host: HTMLElement, spec: any) {
  return vegaEmbed(host, themed(spec, isDark()), {
    actions: false,
    renderer: 'svg',
    config: vegaConfig(isDark()),
  })
}

function renderOne(wrapper: HTMLElement) {
  const code = wrapper.querySelector('code')
  if (!code) return

  let spec: any
  try {
    spec = JSON.parse(code.textContent || '')
  } catch (err) {
    // A malformed specification is a build-side defect: keep the fence as the
    // evidence and say so above it.
    if (!wrapper.previousElementSibling?.classList.contains('vega-figure-error')) {
      const note = document.createElement('p')
      note.className = 'vega-figure-error'
      note.textContent = 'Figure unavailable: the embedded Vega-Lite specification did not parse.'
      wrapper.parentElement?.insertBefore(note, wrapper)
    }
    return
  }

  // Replace the whole wrapper (copy button and language label included), so
  // the JSON leaves the page's search index and copy text once it is drawn.
  const host = document.createElement('div')
  host.className = 'vega-figure'
  wrapper.replaceWith(host)
  ;(host as any).__vegaSpec = spec
  embed(host, spec).catch((err: any) => {
    host.textContent = 'Figure unavailable: ' + String(err)
  })
}

// The palette is baked into the drawn SVG, so a theme toggle re-embeds.
function rerenderExisting() {
  document.querySelectorAll<HTMLElement>('.vega-figure').forEach(host => {
    const spec = (host as any).__vegaSpec
    if (spec) embed(host, spec).catch(() => {})
  })
}

function waitForVega(attempt = 0) {
  if (typeof vegaEmbed !== 'undefined') {
    blocks().forEach(renderOne)
    return
  }
  // About 5 s of 100 ms polls; past that the runtime is unreachable and every
  // fence stays as it is.
  if (attempt > 50) return
  setTimeout(() => waitForVega(attempt + 1), 100)
}

export function setupVegaFigures(router: any) {
  if (typeof window === 'undefined') return // SSR build: nothing to draw

  const schedule = () => requestAnimationFrame(() => waitForVega())

  // First paint, then every SPA navigation: VitePress swaps page content
  // without a reload, so the next page's figures have never been embedded.
  schedule()
  const onAfterRouteChange = router.onAfterRouteChange
  router.onAfterRouteChange = (to: string) => {
    onAfterRouteChange?.(to)
    schedule()
  }

  new MutationObserver(() => rerenderExisting()).observe(document.documentElement, {
    attributes: true,
    attributeFilter: ['class'],
  })
}
