// The shared pieces of UI/Style.swift, and what surrounds every screen: clock, dock, sheets, menus and alerts.
'use strict'

/// Pages under a tab, by route name (RoutePage in PeekView.swift), and sheets by name. The view files fill these.
const PAGES = {}
const SHEETS = {}
const TABS = { home: ['house', 'Home'], lists: ['note.text', 'Notes'], household: ['person.2', 'Household'], ask: ['bubble.left', 'Ask'] }

// MARK: Pieces

function avatar(name, size = 24, cut = false, gap = 0) {
  const first = name === A.store.board.household.first
  return `<span class="avatar ${first ? 'first' : ''} ${cut ? 'cut' : ''}" title="${esc(name)}" style="width:${size}px;height:${size}px;font-size:${size * 0.46}px;margin-left:${gap}px">${esc(name.charAt(0).toUpperCase())}</span>`
}
const memberPair = (size = 32) => `<span class="h">${avatar(A.store.me, size)}${avatar(A.store.partner, size, true, -size * 0.18)}</span>`
const profileButton = () => `<button class="m44 h" aria-label="${T('Household settings')}" ${tap(() => A.present('settings'), 'settings.open')}>${memberPair()}</button>`
const pageHeader = (title, subtitle = '', trailing = profileButton()) => `<div class="page-header"><div class="v g4 grow"><h1 class="t-page one">${esc(title)}</h1>${when(subtitle, `<p class="s14 w4 muted">${esc(subtitle)}</p>`)}</div><div class="side">${trailing}</div></div>`
const primary = (title, on, { ic, id, off, plain } = {}) => `<button class="${plain ? 'plain-cap' : 'primary'}" ${off ? 'disabled' : ''} ${tap(on, id)}>${ic ? icon(ic, 15, '', 2) : ''}${esc(title)}</button>`
const little = (title, on, { dark, id, off } = {}) => `<button class="little ${dark ? 'dark' : ''}" ${off ? 'disabled' : ''} ${tap(on, id)}>${esc(title)}</button>`
const closeButton = (on = () => A.dismiss()) => `<button class="close" aria-label="${T('Close')}" ${tap(on, 'sheet.close')}>${icon('xmark', 13, '', 2.4)}</button>`
const sheetTop = title => `<div class="h between g12"><h1 class="t-sheet">${esc(title)}</h1>${closeButton()}</div>`
const heading = (title, trailing = '') => `<div class="heading"><h2 class="t-head">${esc(title)}</h2>${trailing}</div>`
const sectionLink = title => `<span class="h g7 m44"><span class="t-head">${esc(title)}</span>${icon('chevron.right', 12, '', 2.2)}</span>`
const linkHeading = (title, open, id, addLabel, add, addId, showLabel = false) => `<div class="link-heading"><button ${tap(open, id)}>${sectionLink(title)}</button><button class="h g6 m44" style="min-width:44px;justify-content:flex-end" aria-label="${esc(addLabel)}" ${tap(add, addId)}>${icon('plus', showLabel ? 13 : 16)}${showLabel ? `<span class="s14">${esc(addLabel)}</span>` : ''}</button></div>`
const addRow = (title, on, id = '') => `<button class="add-row" ${tap(on, id)}><span class="w22">${icon('plus', 17)}</span>${esc(title)}</button>`
const actionLink = (title, ic, on, id = '') => `<button class="h g14" style="min-height:46px;font-weight:400" ${tap(on, id)}><span class="w22 muted">${icon(ic, 16)}</span>${esc(title)}</button>`
const linkRow = (title, ic, on, id = '') => `<button class="link-row" ${tap(on, id)}><span class="w22 muted">${icon(ic, 17)}</span><span class="grow s17">${esc(title)}</span></button>`
const segments = (choices, selected, on, id = '') => `<div class="segments">${each(choices, ([value, title]) => `<button class="${value === selected ? 'on' : ''}" ${tap(() => on(value), id && id + '.' + value)}>${esc(title)}</button>`)}</div>`
const tickMark = on => `<i class="tick-mark ${on ? 'on' : ''}">${on ? icon('checkmark', 11, '', 3.2) : ''}</i>`
const tickButton = (on, label, work, { id = '', off = false } = {}) => `<button class="tick" aria-label="${esc(label)}" ${off ? 'disabled' : ''} ${tap(work, id)}>${tickMark(on)}</button>`
const rowText = ({ title, detail = '', owner, done, trailing }) => `<span class="row-text"><span class="v g3 grow"><span class="title ${done ? 'muted' : ''}">${esc(title)}</span>${when(detail, `<span class="detail">${esc(detail)}</span>`)}</span>${when(trailing, `<span class="s14 muted num fix">${esc(trailing)}</span>`)}${owner ? avatar(owner) : ''}</span>`
const libraryRow = (title, subtitle, ic, on, id = '') => `<button class="lib-row" ${tap(on, id)}><span class="w22 muted">${icon(ic, 17)}</span><span class="title one grow">${esc(title)}</span><span class="detail fix">${esc(subtitle)}</span></button>`
const folded = (title, open, toggle, rows, id = '') => `<div class="v"><button class="h g14 m44 s15 w4 faint" ${tap(toggle, id)}><span class="w22"><span class="chev ${open ? 'open' : ''}">${icon('chevron.right', 12, '', 2.2)}</span></span>${esc(title)}</button>${open ? rows() : ''}</div>`
const undoBar = (text, undo, id = '') => `<div class="bar"><span class="one">${esc(text)}</span><button class="fix" ${tap(undo, id)}>${T('Undo')}</button></div>`
const emptyView = (title, ic, text = '') => `<div class="empty">${icon(ic, 44, 'muted', 1.3)}<b>${esc(title)}</b>${esc(text)}</div>`
const iconButton = (ic, label, on, { id = '', size = 17, color = '', off = false } = {}) => `<button class="sq" style="justify-content:center;width:36px" aria-label="${esc(label)}" ${off ? 'disabled' : ''} ${tap(on, id)}>${icon(ic, size, color)}</button>`
const spinner = '<span class="spin"></span>'

/// A row that swipes left. The first button is the one a long swipe does.
function swipeRow(key, buttons, front, { full = true } = {}) {
  const width = buttons.length * 80 + 4, open = A.swiped === key
  const back = each([...buttons].reverse(), b => `<button class="${b.calm ? 'calm' : ''}" aria-label="${esc(b.t)}" ${tap(() => { A.swiped = null; b.on() }, b.id)}>${icon(b.icon, 17)}${b.label ? esc(b.t) : ''}</button>`)
  const first = A.handlers.push(buttons[0].on) - 1
  return `<div class="swipe ${open ? 'open' : ''}" data-sw="${esc(key)}" data-width="${width}" ${full ? `data-full="${first}"` : ''}><div class="back">${back}</div><div class="front" ${open ? `style="transform:translateX(${-width}px)"` : ''}>${front}</div></div>`
}

// MARK: Forms

const cells = (rows, { head = '', foot = '' } = {}) => `<div class="section">${when(head, `<div class="sec-head">${esc(head)}</div>`)}${when(rows.filter(Boolean).length, () => `<div class="cells">${rows.filter(Boolean).join('')}</div>`)}${when(foot, `<div class="sec-foot">${esc(foot)}</div>`)}</div>`
const cell = inner => `<div class="cell">${inner}</div>`
const cellButton = (title, on, { ic, id = '', color = '', value = '', off = false, chevron = false } = {}) => `<button class="cell ${color}" ${off ? 'disabled style="opacity:.45"' : ''} ${tap(on, id)}>${ic ? `<span class="w22">${icon(ic, 17)}</span>` : ''}<span class="grow">${esc(title)}</span>${when(value, `<span class="value">${esc(value)}</span>`)}${chevron ? `<span class="faint">${icon('chevron.right', 12, '', 2.4)}</span>` : ''}</button>`
const cellToggle = (title, on, set, { ic, id = '', off = false } = {}) => `<button class="cell" role="switch" aria-checked="${!!on}" ${off ? 'disabled style="opacity:.45"' : ''} ${tap(() => set(!on), id)}>${ic ? `<span class="w22">${icon(ic, 17)}</span>` : ''}<span class="grow">${esc(title)}</span><span class="toggle ${on ? 'on' : ''}"></span></button>`
const cellPicker = (title, choices, selected, set, { id = '' } = {}) => `<button class="cell" ${tap(() => menu(choices.map(([value, t]) => ({ t, checked: value === selected, on: () => set(value) }))), id)}><span class="grow">${esc(title)}</span><span class="value h g6">${esc(choices.find(([value]) => value === selected)?.[1] ?? '')}${icon('chevron.up.chevron.down', 12)}</span></button>`
const cellStepper = (title, value, set, { min = 1, max = 365, by = 1 } = {}) => cell(`<span class="grow">${esc(title)}</span><span class="stepper"><button aria-label="−" ${tap(() => set(Math.max(min, value - by)))}>−</button><button aria-label="+" ${tap(() => set(Math.min(max, value + by)))}>+</button></span>`)
const cellField = options => cell(field(options))
function cellDate(title, k, date, set, timed = true) {
  const day = field({ k: k + '.day', type: 'date', value: dayText(date), cls: 'date-pill', on: v => { const d = dayDate(v); if (d) set(at(d, date.getHours(), date.getMinutes())) } })
  const time = timed ? field({ k: k + '.time', type: 'time', value: `${pad(date.getHours())}:${pad(date.getMinutes())}`, cls: 'date-pill', on: v => { const [h, m] = v.split(':').map(Number); if (!isNaN(m)) set(at(date, h, m)) } }) : ''
  return cell(`<span class="grow">${esc(title)}</span>${day}${time}`)
}

// MARK: Around the screens

const statusBar = () => `<div class="status"><span>${esc(fmt(now(), 'time'))}</span><span>${icon('wifi', 14, '', 2.4)}<svg width="27" height="13" viewBox="0 0 27 13"><rect x=".5" y=".5" width="23" height="12" rx="4" fill="none" stroke="currentColor" opacity=".4"/><rect x="2" y="2" width="20" height="9" rx="2.6" fill="currentColor"/><path d="M25 4.4v4.2c.9-.3 1.5-1.1 1.5-2.1S25.900 4.700 25 4.400z" fill="currentColor" opacity=".5"/></svg></span></div>`
/// The bar of a pushed page or an iOS sheet.
const navBar = ({ back, title = '', end = '', start = '' }) => `<div class="nav">${start || (back ? `<button class="back" ${tap(back.on, 'nav.back')}>${icon(back.down ? 'chevron.down' : 'chevron.left', 17, '', 2)}${esc(back.t)}</button>` : '<span></span>')}${title ? `<span class="mid-title"><span class="one">${esc(title)}</span></span>` : ''}<span class="end">${end}</span></div>`
const navText = (title, on, { id = '', off = false, bold = false, color = 'violet' } = {}) => `<button class="m44 h ${off ? 'faint' : color} ${bold ? 'w6' : ''}" ${off ? 'disabled' : ''} ${tap(on, id)}>${esc(title)}</button>`
const scroll = (key, inner, { end = false } = {}) => `<div class="scroll" data-scroll="${esc(key)}" ${end ? 'data-end' : ''}>${inner}</div>`
/// A sheet with an iOS bar and a form.
const formSheet = (key, { title, cancel = L('Cancel'), save, form }) => navBar({ title, start: cancel ? navText(cancel, () => A.dismiss(), { id: 'form.cancel' }) : '', end: save ? navText(save.t, () => { save.on(); A.dismiss() }, { off: save.off, bold: true, id: save.id ?? 'form.save' }) : '' }) + `<div class="body">${scroll(key, `<div class="form">${form}</div>`)}</div>`

function dustOf(store) {
  const fresh = homeFreshness(store.board.routines), amount = store.prefs.dust && fresh !== null ? Math.min(1, Math.max(0, (0.7 - fresh) / 0.6)) : 0
  return { amount, bunnies: amount <= 0 ? 0 : amount < 0.5 ? 1 : amount < 0.7 ? 2 : 3, cobweb: Math.min(1, Math.max(0, (amount - 0.55) / 0.3)) }
}

function dock(store) {
  const button = name => `<button class="tab ${store.tab === name ? 'on' : ''}" ${tap(() => { store.path = []; store.tab = name; A.swiped = null }, 'tab.' + name)}>${icon(TABS[name][0], 19)}<span>${T(TABS[name][1])}</span></button>`
  const held = A.held
  return `<div class="dock">${when(dustOf(store).amount > 0, '<canvas data-dust="pile"></canvas>')}${button('home')}${button('lists')}<button class="capture" data-hold aria-label="${T('Quick capture')}" ${tap(() => A.present('capture'), 'capture.open')}>${icon('square.and.pencil', 19, '', 1.8)}</button>${button('household')}${button('ask')}${when(held, () => `<div class="recording"><span class="s18 w4 ${held.words ? '' : 'muted'}">${held.words ? esc(held.words) : T('Listening…')}</span><span class="h g8 detail">${held.writing ? spinner + T('One moment…') : T('Let go when you’re done, or slide aside to cancel')}</span>${when(!held.writing, () => `<span class="h g8 detail">${icon('lock', 13)}${T('Slide up to go hands-free')}</span>`)}</div>`)}</div>`
}

function phoneView(app) {
  const { store, sheets } = app
  if (app.special) return app.special() + menuView(app) + alertView(app)
  let screen
  if (store.loadError) screen = `<div class="body mid" style="justify-content:center">${emptyView(L('Couldn’t open Huushold'), 'externaldrive.badge.exclamationmark', store.loadError)}</div>`
  else if (store.joining) screen = joiningView(store)
  else if (!store.started) screen = welcomeView(store)
  else {
    const top = store.path.at(-1)
    const page = top && PAGES[top.name](top, { back: { t: L(TABS[store.tab][1]), on: () => { store.path.pop(); app.swiped = null } }, key: 'page' + store.path.length + (top.id ?? '') })
    screen = `<div class="body">${page ?? PAGES[store.tab]({}, {})}<div class="fade"></div></div>${when(!app.typing, () => dock(store))}`
  }
  const dusty = store.started && !store.loadError && store.path.at(-1)?.name !== 'calendar' && dustOf(store).amount > 0
  return `<div class="screen">${screen}</div>${each(sheets, sheetView)}${when(dusty, '<canvas class="dust" data-dust="glass"></canvas>')}${when(store.notice, () => `<div class="notice"><span class="grow">${esc(store.notice)}</span>${closeButton(() => { store.notice = null })}</div>`)}${menuView(app)}${alertView(app)}${statusBar()}<div class="home-bar"></div>`
}

function sheetView(sheet) {
  const type = SHEETS[sheet.type], fresh = !sheet.shown && !A.frame
  sheet.shown = true
  const top = sheet.path.at(-1)
  const inner = top ? PAGES[top.name](top, { back: { t: '', on: () => sheet.path.pop() }, key: sheet.id + sheet.path.length }) : type.view(sheet.props, sheet)
  return `<div class="sheet-wrap" data-sheet="${sheet.id}"><div class="sheet ${(typeof type.size === 'function' ? type.size() : type.size) ?? ''} ${fresh ? 'new' : ''}" role="dialog"><span class="grab"></span>${type.bar === false ? `<div class="body">${inner}</div>` : `<div class="body" style="padding-top:12px">${inner}</div>`}</div></div>`
}

function menuView(app) {
  const open = app.menu
  if (!open) return ''
  const items = open.stack.at(-1) ?? open.items, box = app.el.getBoundingClientRect(), scale = app.scale(), at = open.at ?? box
  const row = item => item.line ? '<hr>' : item.section ? `<small>${esc(item.section)}</small>` : `<button class="${item.danger ? 'danger' : ''}" ${item.off ? 'disabled' : ''} ${tap(() => { if (item.sub) { open.stack.push(item.sub.filter(Boolean)); return } app.menu = null; item.on?.() }, item.id ?? 'menu.item')}><span class="w22">${item.checked ? icon('checkmark', 14, '', 2.4) : item.icon ? icon(item.icon, 15) : ''}</span><span class="grow">${esc(item.t)}</span>${item.sub ? icon('chevron.right', 11, '', 2.4) : ''}</button>`
  const height = Math.min(520, items.length * 43 + 14), y = (at.bottom - box.top) / scale + 6
  const x = Math.min(162, Math.max(12, (at.right - box.left) / scale - 256 + ((at.left - box.left) / scale < 140 ? 200 : 0)))
  const top = y + height > 900 ? Math.max(62, (at.top - box.top) / scale - height - 6) : y
  return `<div class="scrim" ${tap(() => { app.menu = null })}><div class="menu" style="left:${x}px;top:${top}px" ${tap(() => {})}>${open.stack.length ? row({ t: '…', icon: 'chevron.left', id: 'menu.back', sub: null, on: () => {} }).replace(/data-h="\d+"/, tap(() => { open.stack.pop() })) + '<hr>' : ''}${each(items, row)}</div></div>`
}

function alertView(app) {
  const box = app.alert
  if (!box) return ''
  const close = b => () => { app.alert = null; app.forget('alert'); b.on?.(app.alertText ?? box.field?.value ?? ''); app.alertText = null }
  const buttons = box.buttons ?? [], long = box.sheet || buttons.length > 2 || buttons.some(b => b.t.length > 16)
  return `<div class="scrim dim" ${box.must ? '' : tap(() => { app.alert = null; app.alertText = null })}><div class="alert" role="alertdialog" ${tap(() => {})}><b>${esc(box.title)}</b>${when(box.text, `<p>${esc(box.text)}</p>`)}${when(box.field, () => field({ k: 'alert.field', id: 'alert.field', value: app.alertText ?? box.field.value ?? '', hint: box.field.hint, on: v => { app.alertText = v }, enter: () => close(buttons.at(-1))() }))}<div class="buttons ${long ? 'stacked' : ''}">${each(buttons, b => `<button class="${b.danger ? 'danger' : ''} ${b.main ? 'main' : ''}" ${tap(close(b), 'alert.button')}>${esc(b.t)}</button>`)}</div></div></div>`
}
const cancelButton = on => ({ t: L('Cancel'), on })
const confirmBox = (title, action, on, text = '') => alertBox({ title, text, sheet: true, buttons: [{ t: action, danger: true, on }, cancelButton()] })

// MARK: Dust (UI/DustLayer.swift)

const SPECKS = (() => { let seed = 7; const next = () => (seed = seed * 16807 % 2147483647) / 2147483647; return Array.from({ length: 170 }, () => ({ x: next(), y: next(), size: next(), shade: next(), turn: next() * 6.28, lands: next() * 0.95, hairs: next() > 0.88 ? 1 + Math.floor(next() * 3) : 0 })) })()
function drawDust(canvas) {
  const dust = dustOf(A.store), { amount } = dust, w = 430, h = canvas.dataset.dust === 'pile' ? 32 : 932
  canvas.width = w * 2; canvas.height = h * 2
  const c = canvas.getContext('2d')
  c.scale(2, 2)
  const shade = alpha => `rgba(181,174,162,${alpha})`
  if (canvas.dataset.dust === 'pile') {
    c.fillStyle = shade(0.42); c.beginPath(); c.moveTo(0, h)
    for (let x = 0; x <= w; x += 3) { const across = x / w, ends = Math.abs((across - 0.5) * 2) ** 1.6, bumps = 0.65 + 0.25 * Math.sin(across * 23) + 0.2 * Math.sin(across * 61 + 1); c.lineTo(x, h - 9 * amount * ends * bumps) }
    c.lineTo(w, h); c.fill();
    [[0.93, 20], [0.045, 15], [0.74, 16]].slice(0, dust.bunnies).forEach(([x, size]) => {
      const r = size / 2, cx = w * x, cy = h - r - 1
      c.fillStyle = shade(1)
      for (const side of [-1, 1]) { c.save(); c.translate(cx + side * r * 0.36, cy - r * 0.7); c.rotate(side * 16 * Math.PI / 180); c.beginPath(); c.ellipse(0, -r * 0.3, r * 0.2, r * 0.6, 0, 0, 7); c.fill(); c.restore() }
      c.beginPath(); for (let s = 0; s < 44; s++) { const angle = s / 44 * 2 * Math.PI, reach = r * (s % 2 ? 0.86 : 0.98); c.lineTo(cx + Math.cos(angle) * reach, cy + Math.sin(angle) * reach) } c.fill()
      c.fillStyle = '#151514'
      for (const side of [-1, 1]) { c.beginPath(); c.ellipse(cx + side * r * 0.34, cy, r * 0.13, r * 0.17, 0, 0, 7); c.fill() }
    })
    return
  }
  for (const [x, y, strength] of [[0, 1, 0.2], [1, 0, 0.16], [0, 0.1, 0.1], [1, 0.85, 0.16]]) { const g = c.createRadialGradient(w * x, h * y, 0, w * x, h * y, w * 0.75); g.addColorStop(0, shade(strength * amount)); g.addColorStop(1, shade(0)); c.fillStyle = g; c.fillRect(0, 0, w, h) }
  for (const s of SPECKS) {
    if (s.lands >= amount) continue
    const alpha = Math.min(1, (amount - s.lands) * 6) * (0.14 + 0.3 * s.shade), x = w * s.x, y = h * s.y
    c.fillStyle = c.strokeStyle = shade(alpha)
    if (s.hairs) { const length = s.hairs > 1 ? 7 + 4 * s.size : 9 + 12 * s.size; c.save(); c.translate(x, y); c.lineWidth = 0.8; for (let n = 0; n < s.hairs; n++) { c.rotate(s.turn + 1); c.beginPath(); c.moveTo(-length / 2, 0); c.quadraticCurveTo(0, length * (s.shade - 0.3), length / 2, 0); c.stroke() } c.restore() }
    else { c.beginPath(); c.arc(x, y, (0.9 + 2 * s.size * s.size) / 2, 0, 7); c.fill() }
  }
  if (dust.cobweb) {
    const threads = [[-74, 0], [-66, 24], [-44, 46], [-20, 60], [0, 78]], y = 59
    c.strokeStyle = shade(0.38 * dust.cobweb); c.lineWidth = 0.8; c.beginPath()
    for (const t of threads) { c.moveTo(w, y); c.lineTo(w + t[0], y + t[1]) }
    for (const reach of [0.3, 0.55, 0.82]) for (let n = 0; n < 4; n++) { const [a, b] = [threads[n], threads[n + 1]]; c.moveTo(w + a[0] * reach, y + a[1] * reach); c.quadraticCurveTo(w + (a[0] + b[0]) / 2 * reach * 0.84, y + (a[1] + b[1]) / 2 * reach * 0.84, w + b[0] * reach, y + b[1] * reach) }
    c.stroke()
  }
}

// MARK: Dictation

/// Speech to text where the browser has it (Chrome, Safari).
function dictate(on, end = () => {}) {
  const Speech = window.SpeechRecognition ?? window.webkitSpeechRecognition
  if (!Speech || PUBLISHED) return null
  const speech = new Speech(), app = A
  let before = ''
  speech.lang = LANG === 'fi' ? 'fi-FI' : 'en-US'; speech.interimResults = speech.continuous = true
  speech.onresult = event => { before = [...event.results].map(r => r[0].transcript).join(' ').trim(); app.run(() => on(before)) }
  speech.onend = () => app.run(() => end(before))
  // Until the microphone opens this doesn't hear anything. Holding the button then shows an example instead.
  speech.deaf = true
  speech.onaudiostart = () => { speech.deaf = false }
  try { speech.start() } catch { return null }
  return speech
}
function micButton(k, value, set) {
  const on = A.dictating?.k === k
  return `<button class="sq" style="width:38px;justify-content:center;color:var(--${on ? 'violet' : 'ink'})" aria-label="${on ? T('Stop dictation') : T('Dictate on this device')}" ${tap(() => {
    const app = A
    if (on) { app.dictating.speech.stop(); app.dictating = null; return }
    const start = value.trim(), speech = dictate(text => set([start, text].filter(Boolean).join(' ')), () => { if (app.dictating?.k === k) app.dictating = null })
    if (speech) app.dictating = { k, speech }; else note(PUBLISHED ? 'This published copy can’t use the microphone. Hold the middle button for an example.' : 'Dictation needs Chrome or Safari.')
  }, 'dictate')}>${icon(on ? 'stop.fill' : 'mic', 17)}</button>`
}
/// Holding the middle button: speak, then let go.
function holdStart(app) { if (app.special === SPECIAL.watch) return watchHold(app); app.held = { words: '' }; app.held.speech = dictate(words => { if (app.held) app.held.words = words }) }
/// Sliding up locks it, and the same recording goes on in the full view. Sliding aside drops it.
function holdMove(app, x, y) {
  const { held } = app
  if (!held) return
  const up = -y > Math.abs(x)
  held.away = !up && Math.hypot(x, y) > 90
  if (!up || -y < 64) return
  app.held = null
  openDump(app, { text: held.words, speech: held.speech })
}
function holdEnd(app) {
  const held = app.held
  app.held = null
  held?.speech?.abort()
  if (!held || held.away) return
  // Without a microphone here, an example shows what comes next.
  const text = held.words || (held.speech && !held.speech.deaf ? '' : LANG === 'fi' ? 'Osta maitoa ja leipää. Muistuta minua huomenna klo 9.00 soittamaan hammaslääkärille.' : 'Buy milk and bread. Remind me to call the dentist tomorrow at 9:00.')
  if (text) app.present('review', { item: { id: uid(), title: '', text, link: null, spoken: true } })
}
