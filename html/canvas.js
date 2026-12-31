// The page around the phone: the live app, the canvas of every view, design values and the AI connection.
'use strict'

const $ = selector => document.querySelector(selector)
const live = new App($('#phone'), { frame: BARE })
document.body.classList.toggle('bare', BARE)
const byID = id => SCREENS.find(s => s.id === id)
let current = SCREENS[0], view = 'app', stills = new Map()

function toast(text) { const el = $('#toast'); el.textContent = text; el.classList.add('on'); clearTimeout(toast.timer); toast.timer = setTimeout(() => el.classList.remove('on'), 2200) }
const copy = (text, told) => navigator.clipboard.writeText(text).then(() => toast(told), () => toast('Couldn’t copy'))

// MARK: Which view

/// The address keeps the place: #view-task is the app on that view, #canvas and #canvas-task the canvas. A published page allows only plain names.
function read() {
  const [, kind, id] = /^#(canvas|view)?[/-]?(.*)$/.exec(location.hash) ?? []
  view = kind === 'canvas' ? 'canvas' : 'app'
  document.body.dataset.view = view
  const next = byID(id) ?? (id ? SCREENS[0] : current)
  for (const b of document.querySelectorAll('[data-view]')) if (b !== document.body) b.classList.toggle('on', b.dataset.view === (view === 'canvas' && inSystem(next) ? 'system' : view))
  if (view === 'app' && (next !== current || !read.shown)) { show(live, next); read.shown = true }
  const switched = inSystem(current) !== inSystem(next)
  current = next
  if (switched) list()
  if (view === 'canvas') { build(); if (id && !Links.using && !Compare.on) reveal(next) }
  about()
  mark()
  fitPhone()
  Compare.show()
}
const open = (id, where = view) => { const to = where === 'canvas' ? `#canvas-${id}` : `#view-${id}`; if (location.hash === to) { read.shown = false; read() } else location.hash = to }

function mark() {
  for (const b of document.querySelectorAll('#list button')) b.classList.toggle('on', b.dataset.id === current.id)
  for (const [id, still] of stills) still.el.classList.toggle('on', id === current.id)
}
/// The design system has the canvas to itself, and the app's views have it otherwise.
const inSystem = s => s.group === SYSTEM
const found = () => { const words = $('#search').value.toLowerCase().split(/\s+/).filter(Boolean); return SCREENS.filter(s => words.every(w => `${s.group} ${s.title} ${s.id} ${s.swift.join(' ')}`.toLowerCase().includes(w))) }
function list() {
  const shown = found()
  $('#list').innerHTML = [...new Set(shown.map(s => s.group))].map(g => `<h2>${esc(g)}</h2>${shown.filter(s => s.group === g).map(s => `<button data-id="${s.id}">${esc(s.title)}</button>`).join('')}`).join('') || '<h2>No such view</h2>'
  for (const [id, still] of stills) still.el.hidden = !shown.some(s => s.id === id && ($('#search').value.trim() || (Links.using ? !inSystem(s) && still.el.querySelector('.phone').querySelector(Links.using.selector) : inSystem(s) === inSystem(current))))
  for (const row of document.querySelectorAll('.row-of')) row.hidden = !row.querySelector('.still:not([hidden])')
  Links.bar()
  Notes.measure()
  mark()
}

function about() {
  $('#about').innerHTML = `<h2>${esc(current.title)}</h2><p>SwiftUI: <code>${esc(current.swift.join(', '))}</code></p><div class="actions">${inSystem(current) ? '' : `<button data-do="reset">${view === 'app' ? 'Start this view again' : 'Open in the app'}</button>`}<button data-do="name">Copy its name</button></div>${inSystem(current) && stills.size ? `<h2>Where it’s used</h2><div class="used">${Links.about() || 'To see which colours a part uses, pick it in any view with Notes.'}</div>` : ''}`
}

// MARK: The canvas

const camera = { x: 0, y: 0, z: 0.2, ...(() => { try { return JSON.parse(sessionStorage.getItem('huushold.camera')) ?? {} } catch { return {} } })() }
let placed = !!sessionStorage.getItem('huushold.camera')
function move() {
  $('#stage').style.transform = `translate(${camera.x}px, ${camera.y}px) scale(${camera.z})`
  $('#zoom').textContent = Math.round(camera.z * 100) + ' %'
  Notes.follow()
  clearTimeout(move.timer); move.timer = setTimeout(() => { try { sessionStorage.setItem('huushold.camera', JSON.stringify(camera)) } catch { /* private window */ } }, 200)
}
function zoom(factor, x = $('#canvas').clientWidth / 2, y = $('#canvas').clientHeight / 2) {
  const z = Math.min(2, Math.max(0.03, camera.z * factor)), by = z / camera.z
  Object.assign(camera, { x: x - (x - camera.x) * by, y: y - (y - camera.y) * by, z })
  move()
}
function fitAll() {
  const { clientWidth, clientHeight } = $('#canvas'), stage = $('#stage'), z = Math.min(clientWidth / stage.offsetWidth, clientHeight / stage.offsetHeight)
  Object.assign(camera, { z, x: (clientWidth - stage.offsetWidth * z) / 2, y: (clientHeight - stage.offsetHeight * z) / 2 })
  move()
}
function reveal({ id }) {
  const el = stills.get(id)?.el, box = $('#canvas')
  if (!el || el.hidden) return
  let x = 0, y = 0
  for (let at = el; at && at !== $('#stage'); at = at.offsetParent) { x += at.offsetLeft; y += at.offsetTop }
  const z = Math.min(0.8, (box.clientHeight - 50) / 1040)
  Object.assign(camera, { z, x: box.clientWidth / 2 - (x + 215) * z, y: 24 - y * z })
  placed = true
  move()
}
/// Every view in SCREENS, always. A new one shows up here by itself.
function build() {
  if (stills.size) return
  $('#stage').innerHTML = [...new Set(SCREENS.map(s => s.group))].map(g => `<section class="row-of"><h2>${esc(g)}</h2><div>${SCREENS.filter(s => s.group === g).map(s => `<article class="still" tabindex="0" data-id="${s.id}"><p><span>${esc(s.title)}</span><small>${esc(s.swift.join(', '))}</small></p><div class="phone" inert></div></article>`).join('')}</div></section>`).join('')
  for (const el of document.querySelectorAll('.still')) stills.set(el.dataset.id, { el })
  list()
  if (!placed) { fitAll(); zoom(1) } else move()
  drawStills()
}
function drawStills() {
  drawStills.round = (drawStills.round ?? 0) + 1
  const { round } = drawStills, waiting = [...stills]
  const next = () => {
    if (round !== drawStills.round) return
    const until = performance.now() + 30
    while (waiting.length && performance.now() < until) {
      const [id, still] = waiting.shift()
      still.app ??= new App(still.el.querySelector('.phone'), { frame: true })
      show(still.app, byID(id))
    }
    if (waiting.length) setTimeout(next); else { document.body.dataset.drawn = 'yes'; Notes.measure(); Notes.draw(); about(); if (round === 1 && Notes.open) Notes.bring(Notes.open) }
  }
  delete document.body.dataset.drawn
  next()
}

{
  const canvas = $('#canvas'), pointers = new Map()
  let moved = 0
  canvas.addEventListener('wheel', event => {
    event.preventDefault()
    const box = canvas.getBoundingClientRect()
    if (event.ctrlKey || event.metaKey) zoom(Math.exp(-event.deltaY * (event.deltaMode ? 0.05 : 0.008)), event.clientX - box.left, event.clientY - box.top)
    else { const by = event.deltaMode ? 30 : 1; camera.x -= (event.shiftKey ? event.deltaY : event.deltaX) * by; camera.y -= (event.shiftKey ? 0 : event.deltaY) * by; move() }
  }, { passive: false })
  canvas.addEventListener('pointerdown', event => { if (event.button > 1) return; pointers.set(event.pointerId, [event.clientX, event.clientY]); if (pointers.size === 1) moved = 0 })
  addEventListener('pointermove', event => {
    const was = pointers.get(event.pointerId)
    if (!was) return
    const is = [event.clientX, event.clientY], other = [...pointers].find(([id]) => id !== event.pointerId)?.[1], box = canvas.getBoundingClientRect()
    moved += Math.hypot(is[0] - was[0], is[1] - was[1])
    if (other) zoom(Math.hypot(is[0] - other[0], is[1] - other[1]) / (Math.hypot(was[0] - other[0], was[1] - other[1]) || 1), (is[0] + other[0]) / 2 - box.left, (is[1] + other[1]) / 2 - box.top)
    else { camera.x += is[0] - was[0]; camera.y += is[1] - was[1]; move() }
    if (moved > 5) canvas.classList.add('moving')
    pointers.set(event.pointerId, is)
  })
  for (const end of ['pointerup', 'pointercancel']) addEventListener(end, event => { pointers.delete(event.pointerId); canvas.classList.remove('moving') })
  canvas.addEventListener('click', event => { if (moved > 5 || Notes.click(event)) return; const still = event.target.closest('.still'); if (still) open(still.dataset.id, inSystem(byID(still.dataset.id)) ? 'canvas' : 'app') })
  canvas.addEventListener('keydown', event => { const still = event.target.closest('.still'); if (still && event.key === 'Enter') open(still.dataset.id, inSystem(byID(still.dataset.id)) ? 'canvas' : 'app') })
}

// MARK: Design values, changed here first and then written into Palette.swift, Style.swift and app.css

const root = document.documentElement, original = {}
for (const [, values] of VALUES) for (const name in values) original[name] = getComputedStyle(root).getPropertyValue('--' + name).trim()
let changed = Object.fromEntries(Object.entries(BARE ? {} : saved.get('design', {})).filter(([name]) => name in original))
const valueOf = name => changed[name] ?? original[name]
function setValue(name, value) {
  if (value === original[name]) delete changed[name]; else changed[name] = value
  name in changed ? root.style.setProperty('--' + name, value) : root.style.removeProperty('--' + name)
  saved.set('design', Object.keys(changed).length ? changed : null)
  for (const [id, still] of stills) if (inSystem(byID(id))) still.app?.draw()
  Notes.measure()
  Compare.after?.draw()
}
function design() {
  const row = (name, label) => {
    const value = valueOf(name), colour = value.startsWith('#')
    return `<label data-name="${name}" class="${name in changed ? 'changed' : ''}"><span>${esc(label)}</span>${colour ? `<input type="text" value="${value}" aria-label="${esc(label)}, hex"><input type="color" value="${value}">` : `<input type="range" min="${name.startsWith('page-side') ? 8 : 0}" max="${Math.max(48, parseInt(original[name]) * 2)}" value="${parseInt(value)}"><output>${parseInt(value)}</output>`}</label>`
  }
  $('#design').innerHTML = `<h2>Design values</h2><p>Changes show in the app and on the whole canvas, and stay in this browser only.</p><div class="actions"><button data-do="compare">Compare</button>${PUBLISHED ? '' : '<button data-do="apply-design">Make the change</button>'}<button data-do="copy-design">Copy changes</button><button data-do="undo-design">Undo all</button></div>${VALUES.map(([title, values]) => `<h2>${title}</h2>${Object.entries(values).map(([name, label]) => row(name, label)).join('')}`).join('')}`
}
$('#design').addEventListener('input', ({ target }) => {
  const label = target.closest('label'), { name } = label.dataset
  let value = target.type === 'range' ? target.value + 'px' : target.value.trim().toUpperCase()
  if (target.type !== 'range' && !/^#[0-9A-F]{6}$/.test(value)) return
  setValue(name, value)
  label.classList.toggle('changed', name in changed)
  if (target.type === 'range') label.querySelector('output').textContent = target.value; else for (const input of label.querySelectorAll('input')) if (input !== target) input.value = input.type === 'color' ? value.toLowerCase() : value
})

// MARK: Who answers

function connect() {
  const http = location.protocol.startsWith('http'), { key, bridge } = AI
  const now = AI.remote(live.store)
  $('#connect').innerHTML = `<h2>Who answers in Ask</h2><p>${now === 'mock' ? '<span class="good">Mock AI</span>, with ready-made replies. They work like real ones: changes, cards and Undo. Quick capture, shared texts and daily suggestions use it too.' : now === 'claude' ? '<span class="good">Claude on this computer</span>, through the bridge.' : now === 'key' ? `<span class="good">OpenAI</span>, with your key (${esc(key.model)}).` : 'The app’s own replies, without an AI.'} The household is made up.</p>
    <div class="actions"><button data-do="mock">${now === 'mock' ? 'Stop using mock AI' : 'Use mock AI'}</button>${bridge ? `<button data-do="claude">${now === 'claude' ? 'Stop using Claude' : 'Use Claude'}</button>` : ''}${key.value ? `<button data-do="use-key">${now === 'key' ? 'Stop using OpenAI' : 'Use OpenAI'}</button><button data-do="forget">Remove key</button>` : ''}</div>
    ${now === 'mock' ? `<h2>Try asking</h2>${Mock.examples().map(([kind, text]) => `<button class="try" data-ask="${esc(text)}"><small>${esc(kind)}</small>${esc(text)}</button>`).join('')}` : ''}
    ${bridge || PUBLISHED ? '' : `<p>${bridge === null && http ? 'Looking for Claude…' : `To use Claude, run <code>python3 Tools/claude-bridge.py</code> and open <code>http://127.0.0.1:8787</code>.`}</p>`}
    ${key.value || PUBLISHED ? '' : `<form><input type="password" name="key" autocomplete="off" placeholder="OpenAI API key (sk-…)" aria-label="OpenAI API key"><button ${key.busy ? 'disabled' : ''}>${key.busy ? 'Checking…' : 'Use this key'}</button></form><p>The key stays in this tab and is sent only to OpenAI.</p>`}
    ${key.message ? `<p class="bad">${esc(key.message)}</p>` : ''}`
}
const answers = source => { Object.assign(live.store.prefs, { source, claude: live.store.prefs.claude || source === 'claude' }); if (source !== 'key') saved.set('answers', source); live.draw() }
/// Asks one of the mock questions on the Ask page.
function ask(text) {
  document.body.classList.remove('trying')
  $('[data-do=ai]').setAttribute('aria-pressed', false)
  if (view !== 'app' || live.store.tab !== 'ask' || live.sheets.length || live.local['chat-tab']?.work) { read.shown = false; location.hash = '#view-ask'; read() }
  live.run(() => { live.store.draft(threadKey(live.local['chat-tab']?.thread ?? {})).text = text })
  live.el.querySelector('[data-id="chat.send"]')?.click()
}
$('#connect').addEventListener('submit', event => { event.preventDefault(); const typed = new FormData(event.target).get('key'); AI.saveKey(live, typed) })
let connection = ''
live.drawn = () => { const { key, bridge } = AI, is = JSON.stringify([key.value.length, key.busy, key.message, key.model, bridge, AI.remote(live.store), LANG]); if (is !== connection) { connection = is; connect() } }

// MARK: Buttons

const values = () => `Change these design values in the app and in html/app.css:\n${Object.keys(changed).map(n => `- ${n}: ${original[n]} → ${changed[n]}`).join('\n')}`
const DO = {
  in: () => zoom(1.25), out: () => zoom(0.8), actual: () => zoom(1 / camera.z), fit: fitAll,
  full: button => { const on = $('#stage').classList.toggle('full'); button.setAttribute('aria-pressed', on) },
  design: button => { const on = document.body.classList.toggle('designing'); button.setAttribute('aria-pressed', on); saved.set('designing', on || null); if (on) design() },
  reset: () => { read.shown = false; open(current.id, 'app') },
  name: () => copy(`“${current.title}” (html/screens.js: ${current.id}, SwiftUI: ${current.swift.join(', ')})`, 'Copied. Paste it to Claude.'),
  'copy-design': () => { if (Object.keys(changed).length) copy(values(), 'Copied. Paste it to Claude.'); else toast('Nothing changed yet') },
  compare: () => Compare.open(), 'apply-design': () => { if (Object.keys(changed).length) Notes.values(values(), { ...changed }); else toast('Nothing changed yet') },
  'undo-design': () => { for (const name of Object.keys(changed)) setValue(name, original[name]); design() },
  notes: () => { Notes.pick(!Notes.picking || view !== 'canvas'); if (Notes.picking && view !== 'canvas') location.hash = `#canvas-${current.id}` },
  'copy-notes': () => copy(Notes.copied(), 'Copied. Paste it to Claude.'), 'undo-note': () => Notes.undo(),
  'sync-now': () => Notes.call({ do: 'sync' }).catch(error => toast(error.message)).then(() => Notes.poll()), 'sync-stop': () => Notes.call({ do: 'stop', id: Notes.state.sync }).then(() => Notes.poll()),
  'sync-undo': () => Notes.undoChange(Notes.state.sync), 'sync-seen': () => { saved.set('sync-seen', Notes.state.sync); Notes.sync() },
  ai: button => button.setAttribute('aria-pressed', document.body.classList.toggle('trying')), mock: () => answers(AI.remote(live.store) === 'mock' ? 'local' : 'mock'),
  claude: () => answers(AI.remote(live.store) === 'claude' ? 'local' : 'claude'), 'use-key': () => answers(AI.remote(live.store) === 'key' ? 'local' : 'key'),
  forget: () => { AI.removeKey(live); live.draw() },
}
document.addEventListener('click', event => {
  if (event.target.closest('.phone')) return
  const button = event.target.closest('button')
  if (!button) return
  const { view: to, lang, do: work, id, ask: question } = button.dataset
  if (question) ask(question)
  if (to) { const id = inSystem(current) === (to === 'system') ? current.id : SCREENS.find(s => inSystem(s) === (to === 'system')).id; location.hash = to === 'app' ? `#view-${id}` : id === current.id ? '#canvas' : `#canvas-${id}` }
  if (lang) { LANG = lang; saved.set('lang', lang); language(); show(live, current); if (stills.size) drawStills() }
  if (work) DO[work](button)
  if (id && button.closest('#list')) open(id, inSystem(byID(id)) ? 'canvas' : view)
})
$('#search').addEventListener('input', list)
$('#search').addEventListener('keydown', event => { const [first] = found(); if (event.key === 'Enter' && first) open(first.id) })
function language() { for (const b of document.querySelectorAll('[data-lang]')) b.classList.toggle('on', b.dataset.lang === LANG) }
function fitPhone() { const box = $('#app'), small = innerWidth <= 760; $('.device').style.setProperty('--fit', small ? Math.min(1, box.clientWidth / 430) : Math.min(1, Math.max(0.5, (box.clientHeight - 44) / 932))); $('.device').style.setProperty('--tall', small ? Math.max(560, box.clientHeight / Math.min(1, box.clientWidth / 430)) + 'px' : '932px') }

// MARK: Reload when a file changes

const files = [...document.querySelectorAll('script[src], link[rel=stylesheet]')].map(el => ({ el, path: el.getAttribute(el.src ? 'src' : 'href') }))
async function watch() {
  if (!document.hidden && !Notes.state?.writing && !Merge.busy) for (const file of files) {
    try {
      const response = await fetch(file.path, { method: 'HEAD', cache: 'no-store' }), stamp = response.ok && response.headers.get('Last-Modified')
      if (Merge.busy) break
      if (stamp && file.stamp && stamp !== file.stamp) { if (file.el.href) file.el.href = `${file.path}?${Date.now()}`; else { location.reload(); return } }
      if (stamp) file.stamp = stamp
    } catch { /* the server is away for a moment */ }
  }
  setTimeout(watch, 1200)
}

if (!BARE) { Notes.start(); Compare.start(); Merge.begin(); Links.start() }
for (const name in changed) setValue(name, changed[name])
if (saved.get('designing') && !BARE) DO.design($('[data-do=design]'))
{ const source = saved.get('answers', PUBLISHED ? 'mock' : 'local'); Object.assign(live.store.prefs, { source: PUBLISHED && source === 'claude' ? 'mock' : source, claude: source === 'claude' && !PUBLISHED }) }
language()
list()
addEventListener('hashchange', read)
addEventListener('resize', fitPhone)
read()
if (!BARE) AI.checkBridge(live)
if (!BARE && /^(?:localhost|127\.|\[::1\]|192\.168\.|10\.|.*\.local$)/.test(location.hostname)) watch()
