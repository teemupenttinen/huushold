// The base the screens stand on: language, dates, icons, and an App that draws one phone.
// Everything is plain script (no build step), so the page also opens straight from the folder.
'use strict'

// MARK: Settings of this page

/// Set in the published copy, which Tools/html-artifact.mjs makes. It can't reach another server or the microphone.
const PUBLISHED = 'published' in document.documentElement.dataset
const query = new URLSearchParams(location.search)
const saved = {
  get: (key, fallback = null) => { try { return JSON.parse(localStorage.getItem('huushold.' + key)) ?? fallback } catch { return fallback } },
  set: (key, value) => { try { value === null ? localStorage.removeItem('huushold.' + key) : localStorage.setItem('huushold.' + key, JSON.stringify(value)) } catch { /* private window */ } },
}
/// The app is in Finnish unless English is chosen in iOS Settings.
let LANG = query.get('lang') || saved.get('lang', 'fi')

/// The mock household always lives on the same day, so the screens look the same tomorrow. ?now=2026-12-26T12:12 moves it.
const BASE = new Date(query.get('now') || '2026-12-17T09:41:00')
const OPENED = Date.now()
const now = () => new Date(BASE.getTime() + Date.now() - OPENED)

// MARK: Texts

/// A text by its key in the app's catalog: L('%lld open', 3). The key is the English text in Swift, with %@ and %lld for values.
function L(key, ...values) {
  const entry = window.STRINGS[key]
  const [fi, en] = Array.isArray(entry) ? entry : [entry, null]
  const text = LANG === 'fi' ? fi ?? key : en ?? key
  let next = 0
  return text.replace(/%(?:(\d+)\$)?(?:@|lld|d|%)/g, (match, place) => match === '%%' ? '%' : String(values[place ? place - 1 : next++] ?? ''))
}
const esc = text => String(text ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))
/// L, escaped for HTML.
const T = (key, ...values) => esc(L(key, ...values))
/// Words of iOS itself, which the app's catalog doesn't have.
const S = (en, fi) => LANG === 'fi' ? fi : en
const upper = text => text.charAt(0).toUpperCase() + text.slice(1)
const same = (a, b) => a.trim().toLowerCase() === b.trim().toLowerCase()
const joined = names => new Intl.ListFormat(LANG === 'fi' ? 'fi' : 'en', { type: 'conjunction' }).format(names)

// MARK: Dates

const DAY = 86400000
const startOf = date => new Date(date.getFullYear(), date.getMonth(), date.getDate())
const addDays = (date, days) => { const d = new Date(date); d.setDate(d.getDate() + days); return d }
const between = (a, b) => Math.round((startOf(b) - startOf(a)) / DAY)
const sameDay = (a, b) => between(a, b) === 0
const isToday = date => sameDay(date, now())
const pad = n => String(n).padStart(2, '0')
const dayText = date => `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`
const dayDate = text => { const p = String(text).split('-').map(Number); const d = new Date(p[0], p[1] - 1, p[2]); return p.length === 3 && dayText(d) === text ? d : null }
const at = (date, hour, minute = 0) => new Date(date.getFullYear(), date.getMonth(), date.getDate(), hour, minute)
const STYLES = {
  time: { hour: 'numeric', minute: '2-digit', hourCycle: 'h23' },
  weekday: { weekday: 'long' }, dayMonth: { day: 'numeric', month: 'long' }, full: { weekday: 'long', day: 'numeric', month: 'long' },
  short: { day: 'numeric', month: 'short' }, shortYear: { day: 'numeric', month: 'short', year: 'numeric' },
  taskDay: { weekday: 'short', day: 'numeric', month: 'short' }, monthYear: { month: 'long', year: 'numeric' }, digits: { day: 'numeric', month: 'numeric', year: 'numeric' },
  review: { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit', hourCycle: 'h23' },
  longYear: { day: 'numeric', month: 'long', year: 'numeric' }, narrow: { weekday: 'short' },
}
const formats = {}
const fmt = (date, style) => (formats[LANG + style] ??= new Intl.DateTimeFormat(LANG === 'fi' ? 'fi-FI' : 'en-US', STYLES[style])).format(date)
/// "Today", "Tomorrow", then the date.
function dueDay(date) {
  const days = between(now(), date)
  return days === 0 ? L('Today') : days === 1 ? L('Tomorrow') : days === -1 ? L('Yesterday') : fmt(date, 'taskDay')
}
function ago(date) {
  const seconds = Math.round((date - now()) / 1000)
  const relative = new Intl.RelativeTimeFormat(LANG === 'fi' ? 'fi' : 'en', { numeric: 'auto' })
  if (seconds > -60) return relative.format(0, 'second')
  if (seconds > -3600) return relative.format(Math.round(seconds / 60), 'minute')
  if (seconds > -DAY / 1000) return relative.format(Math.round(seconds / 3600), 'hour')
  return relative.format(-between(date, now()), 'day')
}

// MARK: Icons

/// A symbol by its SF Symbols name, at the point size used in Swift.
function icon(name, size = 17, color = '', weight = 1.6) {
  const shape = window.ICONS[name]
  if (!shape) { (window.missingIcons ??= new Set()).add(name); return `<i class="ic missing" style="font-size:${size}px">?</i>` }
  const px = Math.round(size * 1.18 * 10) / 10
  return `<svg class="ic" viewBox="0 0 24 24" width="${px}" height="${px}" stroke-width="${weight}" ${color ? `style="color:var(--${color})"` : ''}>${shape}</svg>`
}

// MARK: One phone

/// The app whose screen is being drawn. Set while drawing and while a tap is handled.
let A = null
let counter = 0
const uid = () => 'x' + (++counter).toString(36) + Math.random().toString(36).slice(2, 7)

class App {
  /// `frame` is true for a still on the canvas: it takes no taps and never talks to an AI.
  constructor(el, { frame = false } = {}) {
    this.el = el
    this.frame = frame
    this.handlers = []
    this.local = {}
    this.store = new Store(this)
    this.sheets = []
    this.menu = this.alert = null
    this.typing = false
    if (!frame) this.listen()
  }

  /// Back to the sample household. What answers questions stays as chosen.
  reset() {
    const { source, claude, agreed } = this.store.prefs
    Object.assign(this, { local: {}, sheets: [], menu: null, alert: null, alertText: null, special: null, held: null, typing: false, swiped: null, store: new Store(this) })
    if (!this.frame) Object.assign(this.store.prefs, { source, claude, agreed })
  }

  /// State a view keeps for itself, like @State. The key names the view.
  state(key, initial = {}) { return this.local[key] ??= structuredClone(initial) }
  forget(prefix) { for (const key in this.local) if (key.startsWith(prefix)) delete this.local[key] }

  /// Run something as this app, then draw again.
  run(work) {
    const before = A
    A = this
    try { return work?.() } finally { if (!this.frame) this.store.record(); A = before; this.draw() }
  }

  present(type, props = {}) { this.sheets.push({ id: uid(), type, props, path: [] }) }
  dismiss() { const gone = this.sheets.pop(); if (gone) this.forget(gone.id); gone?.props.closed?.() }
  /// The pages pushed where you are: in the open sheet, or under the tab.
  get path() { return this.sheets.length && SHEETS[this.sheets.at(-1).type].stack ? this.sheets.at(-1).path : this.store.path }
  push(name, id) { this.path.push({ name, id }) }

  draw() {
    if (this.composing) { this.stale = true; return }
    const before = A
    A = this
    const { el } = this
    const scrolls = new Map([...el.querySelectorAll('[data-scroll]')].map(s => [s.dataset.scroll, [s.scrollTop, s.scrollLeft]]))
    const active = el.contains(document.activeElement) ? document.activeElement : null
    const focus = active?.dataset.k
    const caret = focus && 'selectionStart' in active ? (() => { try { return [active.selectionStart, active.selectionEnd] } catch { return null } })() : null
    this.handlers = []
    this.fields = {}
    this.redrawing = true
    try { el.innerHTML = phoneView(this) + ideasPill(this) } catch (error) { el.innerHTML = `<pre class="broken">${esc(error.stack)}</pre>`; console.error(error) }
    for (const s of el.querySelectorAll('[data-scroll]')) { const old = scrolls.get(s.dataset.scroll); if (old) [s.scrollTop, s.scrollLeft] = old }
    el.querySelectorAll('textarea').forEach(grow)
    el.querySelectorAll('canvas[data-dust]').forEach(drawDust)
    const wanted = this.focus ?? focus
    if (wanted && !this.frame) {
      const field = el.querySelector(`[data-k="${CSS.escape(wanted)}"]`)
      if (field) {
        field.focus({ preventScroll: this.focus == null })
        if (caret && this.focus == null) try { field.setSelectionRange(...caret) } catch { /* a date field */ }
        else if (field.value) try { field.setSelectionRange(field.value.length, field.value.length) } catch { /* a date field */ }
      }
    }
    this.focus = null
    this.redrawing = false
    const end = this.scrollEnd
    this.scrollEnd = null
    if (end) for (const s of el.querySelectorAll('[data-end]')) s.scrollTop = s.scrollHeight
    A = before
    this.drawn?.()
  }

  /// Tap something by its accessibility identifier, as the app's UI tests do.
  tap(id, index = 0) {
    const target = this.el.querySelectorAll(`[data-id="${CSS.escape(id)}"]`)[index]
    if (!target) throw new Error('Nothing to tap: ' + id)
    this.hit(target.closest('[data-h]') ?? target, target)
  }
  type(id, text) {
    const field = this.el.querySelector(`[data-id="${CSS.escape(id)}"]`)
    if (!field) throw new Error('No field: ' + id)
    this.run(() => this.fields[field.dataset.k]?.on(text))
  }
  hit(target, from = target) {
    const work = this.handlers[target.dataset.h]
    if (!work || target.hasAttribute('disabled')) return
    this.anchor = from.getBoundingClientRect()
    this.run(() => work(target))
  }

  listen() {
    const { el } = this
    let held = null, press = null, swipe = null, quiet = 0
    const cancel = () => { clearTimeout(press); press = null }
    el.addEventListener('click', event => {
      if (Date.now() < quiet) { event.preventDefault(); return }
      const target = event.target.closest('[data-h]')
      if (event.target.closest('a[href]')) return
      if (target && el.contains(target)) this.hit(target)
    })
    el.addEventListener('contextmenu', event => {
      const target = event.target.closest('[data-ctx]')
      if (!target || event.target.closest('input,textarea')) return
      event.preventDefault()
      this.anchor = { left: event.clientX, right: event.clientX, top: event.clientY, bottom: event.clientY, width: 0, height: 0 }
      this.run(() => this.handlers[target.dataset.ctx]?.(target))
    })
    el.addEventListener('pointerdown', event => {
      if (event.button) return
      const start = [event.clientX, event.clientY]
      const hold = event.target.closest('[data-hold]')
      const ctx = event.target.closest('[data-ctx]')
      if (hold) press = setTimeout(() => { held = start; quiet = Infinity; this.run(() => holdStart(this)) }, 350)
      else if (ctx && event.pointerType !== 'mouse') press = setTimeout(() => {
        quiet = Date.now() + 700
        this.anchor = { left: start[0], right: start[0], top: start[1], bottom: start[1], width: 0, height: 0 }
        this.run(() => this.handlers[ctx.dataset.ctx]?.(ctx))
      }, 480)
      const row = event.target.closest('.swipe')
      if (row && !event.target.closest('input,textarea')) swipe = { row, start, base: this.swiped === row.dataset.sw ? -row.dataset.width : 0 }
    })
    addEventListener('pointermove', event => {
      const move = from => [event.clientX - from[0], event.clientY - from[1]]
      if (swipe) {
        const [x, y] = move(swipe.start)
        if (!swipe.on && Math.abs(x) > 10 && Math.abs(x) > Math.abs(y) * 1.4) { swipe.on = true; cancel(); getSelection()?.removeAllRanges() }
        if (swipe.on) {
          swipe.x = Math.min(0, swipe.base + x / this.scale())
          swipe.row.classList.add('open')
          swipe.row.querySelector('.front').style.transform = `translateX(${swipe.x}px)`
        } else if (Math.abs(y) > 10) { swipe = null; cancel() }
      } else if (press && Math.hypot(...move([event.clientX, event.clientY])) > 10) cancel()
      if (held) { const [x, y] = move(held); this.run(() => holdMove(this, Math.hypot(x, y) > 90)) }
    })
    addEventListener('pointerup', () => {
      cancel()
      if (held) { held = null; quiet = Date.now() + 300; this.run(() => holdEnd(this)) }
      if (swipe?.on) {
        quiet = Date.now() + 300
        const { row, x } = swipe, width = +row.dataset.width
        this.run(() => {
          // A long swipe does the first thing, as in iOS.
          if (row.dataset.full && -x > row.offsetWidth * 0.62) { this.swiped = null; this.handlers[row.dataset.full]?.() }
          else this.swiped = -x > width / 2 ? row.dataset.sw : null
        })
      }
      swipe = null
    })
    el.addEventListener('compositionstart', () => { this.composing = true })
    el.addEventListener('compositionend', event => {
      this.composing = false
      const field = this.fields[event.target.dataset?.k]
      if (field) this.run(() => field.on(event.target.value))
    })
    el.addEventListener('input', event => {
      const field = this.fields[event.target.dataset.k]
      if (event.target.matches('textarea')) grow(event.target)
      if (field && !this.composing) this.run(() => field.on(event.target.type === 'checkbox' ? event.target.checked : event.target.value))
    })
    el.addEventListener('keydown', event => {
      const field = this.fields[event.target.dataset?.k]
      if (event.key === 'Escape') { event.target.blur?.(); if (this.menu || this.alert) this.run(() => { this.menu = null; if (this.alert && !this.alert.must) this.alert = null }) }
      if (!field || event.isComposing) return
      if (event.key === 'Enter' && !event.shiftKey && field.enter) { event.preventDefault(); this.run(() => field.enter(event.target.value)) }
      if (event.key === 'Backspace' && !event.target.value && field.empty) { event.preventDefault(); this.run(field.empty) }
    })
    el.addEventListener('focusin', event => {
      if (this.redrawing) return
      const field = this.fields[event.target.dataset?.k]
      if (field?.focus) this.run(field.focus)
    })
    el.addEventListener('focusout', event => {
      if (this.redrawing) return
      const field = this.fields[event.target.dataset?.k], value = event.target.value
      if (!field?.blur) return
      // The next tap's own handler goes first, as when a button takes the tap in iOS.
      setTimeout(() => { if (!(el.contains(document.activeElement) && document.activeElement.dataset.k === event.target.dataset.k)) this.run(() => field.blur(value)) }, 120)
    })
  }
  scale() { return this.el.getBoundingClientRect().width / 430 || 1 }

  /// Keep drawing in step with work that takes a while.
  update() { this.draw() }
}

function grow(area) {
  if (CSS.supports('field-sizing', 'content')) return
  area.style.height = 'auto'
  area.style.height = area.scrollHeight + 'px'
}

// MARK: Writing markup

/// Makes an element answer to a tap: `<button ${tap(() => …, 'its.identifier')}>`.
function tap(work, id = '') {
  A.handlers.push(work)
  return `data-h="${A.handlers.length - 1}"${id ? ` data-id="${esc(id)}"` : ''}`
}
/// What a long press or a right click opens.
function context(work) { A.handlers.push(work); return `data-ctx="${A.handlers.length - 1}"` }
const when = (condition, markup) => condition ? (typeof markup === 'function' ? markup() : markup) : ''
const each = (items, draw) => items.map(draw).join('')

/// A text field. `on` gets every change, `enter` the Return key, `blur` the end of typing.
function field({ k, id = '', value = '', hint = '', on = () => {}, enter, blur, empty, focus, multi = false, rows = 1, cls = '', type = 'text', disabled = false }) {
  A.fields[k] = { on, enter, blur, empty, focus }
  const attributes = `data-k="${esc(k)}" data-id="${esc(id)}" class="input ${cls}" placeholder="${esc(hint)}" aria-label="${esc(hint)}" ${disabled ? 'disabled' : ''}`
  // iOS writes dates its own way, so the browser's field lies unseen over the text.
  if (type === 'date' || type === 'time') return `<label class="date-field"><span class="${cls}">${esc(type === 'time' ? fmt(new Date(`2026-01-01T${value}`), 'time') : dayDate(value) ? fmt(dayDate(value), 'shortYear') : '–')}</span><input type="${type}" value="${esc(value)}" onclick="this.showPicker?.()" ${attributes}></label>`
  return multi
    ? `<textarea rows="${rows}" ${attributes}>${esc(value)}</textarea>`
    : `<input type="${type}" value="${esc(value)}" autocomplete="off" ${attributes}>`
}

/// A menu at what was tapped. Items: { t, icon, on, danger, checked, sub, section, line, off }.
function menu(items) { A.menu = { items: items.filter(Boolean), at: A.anchor, stack: [] } }
/// An iOS alert, or an action sheet with `sheet: true`.
function alertBox(box) { A.alert = box }
const note = text => alertBox({ title: 'Huushold', text, buttons: [{ t: L('OK') }] })
