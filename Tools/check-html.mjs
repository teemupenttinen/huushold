#!/usr/bin/env node
// Checks that the HTML version (html/) still matches the app. Needs only Node, no packages:
//
//     node Tools/check-html.mjs
//
// It fails when a SwiftUI view has no place in html/screens.js, when texts, AI instructions or colours differ from
// the Swift sources, when Swift files have changed since html/ was last in step, when a page or sheet isn't on the canvas, or when a view doesn't draw in Finnish or English.
import { readFileSync, readdirSync, statSync } from 'node:fs'
import { dirname, join, relative } from 'node:path'
import { fileURLToPath } from 'node:url'
import vm from 'node:vm'
import { buildPrompts, buildStrings } from './html-strings.mjs'
import { pending } from './html-synced.mjs'

const root = join(dirname(fileURLToPath(import.meta.url)), '..'), read = path => readFileSync(join(root, path), 'utf8')
const problems = new Set(), fail = text => problems.add(text)
const files = folder => readdirSync(join(root, folder)).flatMap(name => { const path = join(folder, name); return statSync(join(root, path)).isDirectory() ? files(path) : [path] })
const scripts = [...read('html/index.html').matchAll(/<script src="([^"]+)"/g)].map(m => m[1])

// Texts and AI instructions come from the Swift sources.
// A preview from the canvas changes only html/ for a while, so it doesn't have to match the app yet.
const preview = process.argv.includes('--preview')
if (!preview) for (const [file, build] of [['strings.js', buildStrings], ['prompts.js', buildPrompts]])
  if (read('html/' + file) !== build()) fail(`html/${file} is out of date. Run: node Tools/html-strings.mjs`)

// Swift files changed since html/ was last brought in step. The bridge leaves this out while it is doing just that.
if (!process.argv.includes('--ignore-synced')) {
  const behind = pending()
  if (behind.length) fail(`html/ may be behind the app: ${behind.join(', ')}. See the change with node Tools/html-synced.mjs, make it in html/, then run node Tools/html-synced.mjs --done`)
}

// Colours, as in Palette.swift.
const css = read('html/app.css')
for (const [, name, hex] of read('Huushold/UI/Palette.swift').matchAll(/static let (\w+) = Color\(rgb: 0x(\w{6})\)/g)) {
  const here = new RegExp(`--${name}: #(\\w{6})`).exec(css)?.[1]
  if (!preview && here?.toUpperCase() !== hex.toUpperCase()) fail(`Colour ${name} is #${hex} in Palette.swift and ${here ? '#' + here : 'missing'} in html/app.css`)
}

// Views written in Swift.
const swift = new Map()
for (const file of ['Huushold', 'HuusholdWidget', 'HuusholdShare'].flatMap(files).filter(f => f.endsWith('.swift')))
  for (const [, name] of read(file).matchAll(/^\s*(?:(?:private|fileprivate|public|internal) )*struct (\w+)(?:<[^>]*>)?\s*:[^{]*\b(?:View|ViewModifier|ButtonStyle|Widget|WidgetBundle)\b/gm)) swift.set(name, file)

/// Enough of a page to draw the phone as text.
class Element {
  html = ''
  dataset = {}
  style = {}
  classList = { add() {}, remove() {}, toggle() {}, contains: () => false }
  set innerHTML(value) { this.html = value }
  get innerHTML() { return this.html }
  getBoundingClientRect() { return { left: 0, top: 0, right: 430, bottom: 932, width: 430, height: 932 } }
  contains() { return false }
  addEventListener() {}
  querySelector(selector) { return this.querySelectorAll(selector)[0] ?? null }
  querySelectorAll(selector) {
    const id = /^\[data-id="(.+)"\]$/.exec(selector)?.[1]
    if (!id) return []
    return [...this.html.matchAll(/<[^>]*>/g)].map(m => m[0]).filter(tag => tag.includes(`data-id="${id}"`)).map(tag => {
      const el = new Element()
      for (const [, name, value] of tag.matchAll(/data-(\w+)="([^"]*)"/g)) el.dataset[name] = value
      el.closest = () => el
      el.hasAttribute = name => new RegExp(`\\s${name}(?=[\\s>=])`).test(tag)
      return el
    })
  }
}

let count = 0, boards = 0
for (const lang of ['fi', 'en']) {
  const window = { addEventListener() {} }, errors = []
  const context = vm.createContext(Object.assign(window, {
    window, location: { search: '?lang=' + lang, protocol: 'file:', hostname: '' }, document: { activeElement: null, addEventListener() {}, createElement: () => new Element(), documentElement: new Element() },
    localStorage: { getItem: () => null, setItem() {}, removeItem() {} }, sessionStorage: { getItem: () => null, setItem() {}, removeItem() {} }, navigator: {}, CSS: { escape: text => text, supports: () => true },
    console: { ...console, error: error => errors.push(error) }, URL, URLSearchParams, AbortController, AbortSignal, DOMException, structuredClone, setTimeout: () => 0, clearTimeout() {}, fetch: () => Promise.reject(new Error('offline')), Element,
  }))
  for (const name of scripts.filter(n => !['compare.js', 'merge.js', 'notes.js', 'canvas.js'].includes(n))) vm.runInContext(read('html/' + name), context, { filename: 'html/' + name })
  const { SYSTEM, SCREENS, PARTS, NOT_SCREENS, PAGES, SHEETS, SPECIAL, STRINGS } = vm.runInContext('({ SYSTEM, SCREENS, PARTS, NOT_SCREENS, PAGES, SHEETS, SPECIAL, STRINGS })', context)

  const shown = new Set(), drawn = new Map()
  context.markShown = (kind, name) => shown.add(`${kind} ${name}`)
  vm.runInContext(`for (const [kind, all] of [['page', PAGES], ['sheet', SHEETS], ['special', SPECIAL]]) for (const name in all) {
    const holder = typeof all[name] === 'function' ? all : all[name], key = holder === all ? name : 'view', draw = holder[key]
    holder[key] = (...given) => { markShown(kind, name); return draw(...given) }
  }`, context)
  for (const screen of SCREENS) {
    errors.length = 0
    context.entry = screen
    const html = vm.runInContext('{ const app = new App(new Element(), { frame: true }); show(app, entry); app.draw(); app.el.innerHTML }', context)
    if (screen.group === SYSTEM) boards++; else count++
    drawn.set(screen.id, html)
    if (errors.length) fail(`View “${screen.id}” (${lang}) fails: ${errors[0]?.stack?.split('\n').slice(0, 2).join(' ') ?? errors[0]}`)
    else if (/\bundefined\b|\bNaN\b|\[object |Invalid Date/.test(html.replace(/<[^>]*>/g, ' '))) fail(`View “${screen.id}” (${lang}) shows undefined, NaN or an object`)
  }
  const { VALUES, COLOUR_GROUPS, SYSTEM_PARTS } = vm.runInContext('({ VALUES, COLOUR_GROUPS, SYSTEM_PARTS })', context)
  for (const { name, board } of SYSTEM_PARTS) if (!drawn.get(board)?.includes(`data-piece="${name}"`)) fail(`“${name}” in SYSTEM_PARTS is not on the board ${board} in html/design-system.js`)
  for (const [, name] of read('Huushold/UI/Palette.swift').matchAll(/static let (\w+) = Color\(rgb:/g)) if (!VALUES[0][1][name] || !COLOUR_GROUPS.some(([, names]) => names.includes(name))) fail(`Colour ${name} is not in the design system. Add it to VALUES and COLOUR_GROUPS in html/design-system.js`)
  for (const icon of context.missingIcons ?? []) fail(`The SF Symbol ${icon} has no drawing in html/icons.js`)
  if (lang === 'en') continue

  for (const [kind, all] of [['page', PAGES], ['sheet', SHEETS], ['special', SPECIAL]]) for (const name in all) if (!shown.has(`${kind} ${name}`)) fail(`The ${kind} “${name}” is not on the canvas. Add it to html/screens.js`)
  const ids = SCREENS.map(s => s.id), mapped = new Set([...SCREENS.flatMap(s => s.swift), ...Object.keys(PARTS), ...NOT_SCREENS])
  for (const id of ids) if (ids.indexOf(id) !== ids.lastIndexOf(id)) fail(`Two views have the id “${id}”`)
  for (const [name, file] of swift) if (!mapped.has(name)) fail(`${name} (${file}) has no view in html/screens.js`)
  for (const name of mapped) if (!swift.has(name) && !read('HuusholdWidget/HuusholdWidgets.swift').includes(name) && !read('Huushold/Core/Reminders.swift').includes(`struct ${name}:`)) fail(`html/screens.js names ${name}, which is no longer in the app`)
  for (const [part, draw] of Object.entries(PARTS)) if (vm.runInContext(`typeof ${draw}`, context) !== 'function') fail(`html/screens.js says ${part} is drawn by ${draw}(), which doesn’t exist`)
  if (!preview) {
  const texts = new Set(Object.keys(STRINGS))
  for (const name of scripts) for (const [, quoted] of read('html/' + name).matchAll(/(?<![\w.])[LT]\(('(?:[^'\\\n]|\\.)*')/g)) { const key = vm.runInNewContext(quoted); if (!texts.has(key)) fail(`html/${name} uses “${key}”, which is not in Localizable.xcstrings`) }
  }
}

if (problems.size) { console.error([...problems].map(p => '✗ ' + p).join('\n')); process.exit(1) }
console.log(`✓ html/ matches the app: ${swift.size} SwiftUI views, ${count / 2} views on the canvas and ${boards / 2} boards of the design system in Finnish and English.`)
