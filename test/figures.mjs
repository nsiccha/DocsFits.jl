// Run with Node >= 22.13: node --test test/figures.mjs
// Only the VitePress boundary is stubbed here. AoV owns lifecycle/theme tests.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import { createContext, runInContext } from 'node:vm'
import test from 'node:test'

const source = stripTypeScriptTypes(readFileSync(
  new URL('../assets/vitepress/docsfits-figure.ts', import.meta.url), 'utf8',
)).replaceAll(/^export /gm, '')

// The two forms a figure has on a page, each with the selector that finds it: a
// Markdown fence, and the HTML of an `@example` result (test/runtests.jl checks
// that HTML in a docs build).
const FENCE = { tagName: 'DIV', className: 'language-vega-lite extra', selector: 'div[class*="language-vega-lite"]' }
const EXAMPLE = { tagName: 'PRE', className: '', selector: 'pre:has(> code.language-vega-lite)' }

function fixture({ aov = true, vega = true, controls = false, json = '{"mark":"point"}', form = FENCE,
  setup = (context, router) => context.setupVegaFigures(router) } = {}) {
  const nodes = [], frames = [], timers = [], embeds = [], routes = []
  const page = { children: nodes, insertBefore(note, wrapper) {
    note.classList.node = note
    wrapper.previousElementSibling = note
    nodes.splice(nodes.indexOf(wrapper), 0, note)
  } }
  function element(className = '') {
    return {
      className, textContent: '', isConnected: false, attributes: {}, children: [],
      classList: { contains(name) { return this.node.className.split(' ').includes(name) } },
      style: {},
      setAttribute(key, value) { this.attributes[key] = value },
      appendChild(child) { child.parentElement = this; this.children.push(child) },
      insertAdjacentElement(position, sibling) {
        assert.equal(position, 'afterend')
        sibling.parentElement = this.parentElement
        const siblings = this.parentElement.children
        siblings.splice(siblings.indexOf(this) + 1, 0, sibling)
      },
    }
  }
  function addFence(text = json) {
    const wrapper = Object.assign(element(), form)
    wrapper.classList.node = wrapper
    wrapper.isConnected = true
    // innerHTML is deliberately not the JSON: Shiki supplies styled spans.
    wrapper.querySelector = () => ({ textContent: text, innerHTML: '<span>wrong</span>' })
    wrapper.parentElement = page
    wrapper.replaceWith = host => {
      wrapper.isConnected = false
      host.isConnected = true
      host.parentElement = page
      nodes.splice(nodes.indexOf(wrapper), 1, host)
    }
    nodes.push(wrapper)
    return wrapper
  }
  const wrapper = addFence()
  const receipt = element('receipt-table')
  if (controls) nodes.push(receipt)
  const descendants = node => [node, ...(node.children || []).flatMap(descendants)]
  const document = {
    createElement: tag => Object.assign(element(), { tagName: tag.toUpperCase() }),
    getElementById: id => nodes.flatMap(descendants).find(node => node.id === id),
    querySelectorAll: selectors => nodes.filter(node => node.isConnected && selectors.split(', ').includes(node.selector)),
  }
  const runtime = { embed(id, spec, options) {
    embeds.push({ id, spec, options })
    // AoV may insert interval/ribbon controls beside its plot, or beside the
    // plot's scrolling frame when its parent is one.
    if (controls) {
      const plot = document.getElementById(id)
      const framed = plot.parentElement?.className === 'aov-plot-area'
      ;(framed ? plot.parentElement : plot).insertAdjacentElement('afterend', element('aov-intervals'))
    }
    return Promise.resolve()
  } }
  const context = createContext({
    document, window: {},
    requestAnimationFrame: callback => frames.push(callback),
    setTimeout: callback => timers.push(callback),
  })
  if (aov) context.AoV = runtime
  if (vega) context.vegaEmbed = () => { throw Error('adapter must delegate to AoV') }
  runInContext(source, context)
  const router = { onAfterRouteChange(to) { routes.push(to) } }
  setup(context, router)
  const frame = () => { for (const callback of frames.splice(0)) callback() }
  frame()
  return { wrapper, receipt, nodes, embeds, timers, context, runtime, addFence, routes,
    navigate(to = '/next') { router.onAfterRouteChange(to); frame() },
  }
}
const plain = value => JSON.parse(JSON.stringify(value))
// The page's DOM for `_text_` in a paragraph of its own, and for `_text_ more`.
function paragraph(text, more) {
  const childNodes = [{ tagName: 'EM', textContent: text }, ...(more ? [{ textContent: more }] : [])]
  return { tagName: 'P', className: '', hidden: false, childNodes, textContent: text + (more ?? ''),
    cloneNode(deep) { return { ...this, copy: true, childNodes: deep ? childNodes : [] } } }
}
function captioned(following, form) {
  const f = fixture({ aov: false, form })
  f.wrapper.nextElementSibling = following
  f.nodes.push(following)
  f.context.AoV = f.runtime
  f.timers.shift()()
  return f
}

test('raw fenced JSON reaches AoV unchanged with SVG and neutral boxplot options', () => {
  const spec = { mark: 'point', data: { values: [{ x: 1.23456789012345, label: '<$schema_>' }] },
    config: { style: { 'aov-ink': { color: '#333', opacity: 0.5 } }, boxplot: { median: { color: 'red' } } } }
  const f = fixture({ json: JSON.stringify(spec) })
  assert.deepEqual(plain(f.embeds[0].spec), spec)
  assert.deepEqual(plain(f.embeds[0].options), { renderer: 'svg', actions: false,
    config: { boxplot: { median: { color: 'currentColor' }, rule: { color: 'currentColor' }, ticks: { fill: 'currentColor' } } } })
  assert.equal(f.wrapper.isConnected, false)
  assert.equal(f.nodes[0].className, 'vega-figure')
})

test("a plot sits in AoV's scrolling frame, so a wide figure cannot widen the page", () => {
  const f = fixture()
  const [frame, ...rest] = f.nodes[0].children
  assert.equal(frame.className, 'aov-plot-area')
  assert.equal(frame.children[0].id, f.embeds[0].id)
  assert.equal(rest.length, 0)
})

test('the result of an `@example` block is drawn and captioned like a fence', () => {
  const caption = paragraph('Counts from this run')
  const f = captioned(caption, EXAMPLE)
  assert.equal(f.embeds.length, 1)
  assert.equal(f.wrapper.isConnected, false)
  assert.equal(f.nodes[0].tagName, 'FIGURE')
  assert.equal(f.nodes[0].attributes['data-aov-description'], 'Counts from this run')
  assert.equal(caption.hidden, true)
  f.navigate()
  assert.equal(f.embeds.length, 1)
})

test('the italic paragraph after a fence captions the figure and names its chart', () => {
  const text = 'Median with 50 % and 95 % bands, "x" < 3'
  const caption = paragraph(text)
  const f = captioned(caption)
  const [figure, following] = f.nodes
  assert.equal(figure.tagName, 'FIGURE')
  // AoV reads the name of a chart that has no `description` from here.
  assert.equal(figure.attributes['data-aov-description'], text)
  const figcaption = figure.children.at(-1)
  assert.equal(figcaption.tagName, 'FIGCAPTION')
  // A copy of the whole paragraph keeps the site's paragraph spacing.
  const [copy] = figcaption.children
  assert.ok(copy.copy && copy.tagName === 'P' && copy.childNodes[0].textContent === text)
  assert.equal(copy.hidden, false)
  // Vue counts the page's nodes: a removed one leaves old text behind on navigation.
  assert.equal(following, caption)
  assert.equal(caption.hidden, true)
  assert.equal(f.nodes.length, 2)
})

test('a figure without a caption claims no neighbouring text', () => {
  for (const following of [paragraph('Note', ' that the bands overlap.'), { tagName: 'H2', className: '', childNodes: [] }, null]) {
    const f = fixture({ aov: false })
    f.wrapper.nextElementSibling = following
    f.context.AoV = f.runtime
    f.timers.shift()()
    assert.equal(f.nodes[0].tagName, 'FIGURE')
    assert.equal('data-aov-description' in f.nodes[0].attributes, false)
    assert.deepEqual(f.nodes[0].children.map(child => child.className), ['aov-plot-area'])
    assert.notEqual(following?.hidden, true)
  }
})

test('AoV sibling controls stay inside the figure without shifting page content', () => {
  const f = fixture({ controls: true })
  assert.equal(f.nodes.length, 2)
  assert.equal(f.nodes[1], f.receipt)
  assert.deepEqual(f.nodes[0].children.map(child => child.className), ['aov-plot-area', 'aov-intervals'])
})

test('later routes retain existing hooks and embed each new fence once with unique ids', () => {
  const f = fixture()
  const caption = { textContent: 'A caption outside the fence' }
  f.nodes.push(caption, { id: 'docsfits-figure-2' })
  f.addFence()
  f.navigate('/second')
  f.navigate('/second')
  assert.deepEqual(f.routes, ['/second', '/second'])
  assert.equal(f.embeds.length, 2)
  assert.equal(new Set([...f.embeds.map(e => e.id), 'docsfits-figure-2']).size, 3)
  assert.ok(f.nodes.includes(caption))
})

test("the plugin's theme function draws the same figures from VitePress's context", () => {
  // `const` makes no property of the context, so call it by name inside.
  const f = fixture({ setup: (context, router) => runInContext('enhanceApp', context)({ app: {}, router, siteData: {} }) })
  f.addFence()
  f.navigate('/second')
  assert.deepEqual(f.routes, ['/second'])
  assert.equal(f.embeds.length, 2)
})

test('malformed JSON stays readable with one accessible error across route callbacks', () => {
  const f = fixture({ json: 'not JSON' })
  f.navigate()
  assert.equal(f.embeds.length, 0)
  assert.equal(f.wrapper.isConnected, true)
  assert.equal(f.nodes.length, 2)
  assert.equal(f.nodes[0].attributes.role, 'alert')
  assert.match(f.nodes[0].textContent, /specification did not parse/)
})

for (const missing of ['aov', 'vega']) {
  test(`missing ${missing} keeps the fence readable after the bounded wait`, () => {
    const f = fixture({ [missing]: false })
    let polls = 0
    while (f.timers.length) { f.timers.shift()(); assert.ok(++polls < 60) }
    assert.equal(f.embeds.length, 0)
    assert.equal(f.wrapper.isConnected, true)
  })
}

test('late AoV script renders on retry without replacing the spec early', () => {
  const f = fixture({ aov: false })
  assert.equal(f.wrapper.isConnected, true)
  f.context.AoV = f.runtime
  f.timers.shift()()
  assert.equal(f.embeds.length, 1)
})

test('setup is inert during server rendering', () => {
  const context = createContext({})
  runInContext(source, context)
  assert.doesNotThrow(() => context.setupVegaFigures({}))
})
