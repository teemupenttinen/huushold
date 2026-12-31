// The design system: the app's colours, type, sizes, icons and shared pieces, each on a board of its own.
// The boards use the same variables and functions as the screens, so they show what the app has now.
'use strict'

const SYSTEM = 'Design system'

/// The values that can be tried out under Design. Colours are from Palette.swift, sizes from Style.swift.
const VALUES = [
  ['Colours', { ink: 'Text and dark buttons', snow: 'Page', paper: 'Text on dark buttons', violet: 'Accent', check: 'Tick', mist: 'Panel', field: 'Field', raised: 'Raised', butter: 'Warm panel', sun: 'Warm surface', muted: 'Muted text', faint: 'Faint text', hairline: 'Hairline', ring: 'Tick ring', 'anna-bg': 'First person', 'anna-ink': 'First person’s initial', 'mikko-bg': 'Second person', 'mikko-ink': 'Second person’s initial' }],
  ['Sizes', { 'page-title': 'Page title', 'sheet-title': 'Sheet title', heading: 'Heading', 'row-title': 'Row title', 'section-gap': 'Between sections', 'page-side': 'Page margin', 'panel-radius': 'Panel corners' }],
]
const COLOUR_GROUPS = [['Text', ['ink', 'muted', 'faint', 'paper']], ['Accent', ['violet', 'check']], ['Surfaces', ['snow', 'mist', 'field', 'raised', 'butter', 'sun']], ['Lines', ['hairline', 'ring']], ['People', ['anna-bg', 'anna-ink', 'mikko-bg', 'mikko-ink']]]

/// A variable's value now, with what is being tried out under Design.
const token = name => window.getComputedStyle ? getComputedStyle(document.documentElement).getPropertyValue('--' + name).trim() : ''
const board = (title, about, inner) => `<div class="ds scroll" data-scroll="ds"><h1 class="t-sheet">${esc(title)}</h1><p class="s14 w4 muted">${esc(about)}</p>${inner}</div>`
const part = (title, inner) => `<section><h2 class="s13 muted">${esc(title)}</h2>${inner}</section>`
/// One piece with its names in SwiftUI and in the HTML.
const piece = (name, code, inner, is = name) => `<div class="ds-piece" data-piece="${esc(is)}"><p class="ds-name"><b>${esc(name)}</b><code>${esc(code)}</code></p>${inner}</div>`
const nothing = () => {}

/// Where each part is on the boards, and what draws it on the screens. Links between the two are made from this.
const SYSTEM_PARTS = [
  ['ds-type', { 'Page title': '.t-page', 'Sheet title': '.t-sheet', Heading: '.t-head', 'Row title': '.row-text .title', Detail: '.detail' }],
  ['ds-buttons', { PrimaryButton: '.primary', 'CapsuleActionStyle, not primary': '.plain-cap', LittleButton: '.little', AddRow: '.add-row', 'SheetTop, close': '.close' }],
  ['ds-rows', { PageHeader: '.page-header', NestHeading: '.heading', LinkHeading: '.link-heading', RowText: '.row-text', TickButton: '.tick', LibraryRow: '.lib-row' }],
  ['ds-forms', { ChoiceButton: '.segments', Toggle: '.toggle', Form: '.cells', Stepper: '.stepper', 'Text field': '.input' }],
  ['ds-marks', { NestAvatar: '.avatar', Tick: '.tick-mark', ProgressView: '.spin', Panel: '.panel', 'Undo bar': '.bar', ContentUnavailableView: '.empty' }],
  ['ds-icons', { Icons: 'svg.ic' }],
].flatMap(([board, parts]) => Object.entries(parts).map(([name, selector]) => ({ name, board, selector })))

Object.assign(SPECIAL, {
  dsColours: () => board('Colours', 'One accent marks what is current or needs you. Everything else is quiet.', each(COLOUR_GROUPS, ([title, names]) => part(title, each(names, name =>
    `<div class="ds-colour" data-piece="${name}"><i style="background:var(--${name})"></i><span class="v g2 grow"><span class="s16">${esc(VALUES[0][1][name])}</span><code>${esc(name)}</code></span><code>${esc(token(name).toUpperCase())}</code></div>`)))),

  dsType: () => board('Type', 'Serif names the content. What describes it or acts on it is small, muted sans.', part('Serif, New York', each([['t-page', 'Page title', 'Font.page', 'page-title'], ['t-sheet', 'Sheet title', 'Font.sheet', 'sheet-title'], ['t-head', 'Heading', 'Font.heading', 'heading']], ([cls, title, code, name]) =>
    piece(`${title} · ${parseFloat(token(name)) || ''}`, code, `<span class="${cls}">${T('Household')}</span>`, title))) + part('Sans, DM Sans', each([['17px', 400, 'Row title', T('Groceries'), 'var(--row-title)'], ['16px', 500, 'Button', T('Save')], ['15px', 400, 'Choice', T('Tasks')], ['14px', 500, 'Action beside a heading', T('Add a task')], ['13px', 400, 'Detail', T('Nothing due today')]], ([size, weight, title, text, is]) =>
    piece(`${title} · ${parseFloat(is ? token('row-title') : size) || ''}`, `.nest(${parseFloat(is ? token('row-title') : size) || ''}, .${weight === 400 ? 'regular' : 'medium'})`, `<span style="font-size:${is ?? size};font-weight:${weight}">${text}</span>`, title)))),

  dsSizes: () => board('Sizes and spacing', 'The space above a section is clearly more than the space between its heading and its rows.', part('Spacing', each([['section-gap', 'Between sections', 'CGFloat.sectionGap'], ['page-side', 'Page margin', '.page()']], ([name, title, code]) => piece(`${title} · ${parseFloat(token(name)) || ''}`, code, `<i class="ds-bar" style="width:var(--${name})"></i>`)))
    + part('Heights', each([[56, 'Row with text', 'RowText'], [52, 'Main button, add row', 'CapsuleActionStyle'], [44, 'Smallest area to tap', 'minHeight: 44'], [38, 'Small button', 'LittleButton']], ([size, title, code]) => piece(`${title} · ${size}`, code, `<i class="ds-bar" style="height:${size}px;width:100%"></i>`)))
    + part('Corners', `<div class="h g16 wrap">${each([['var(--panel-radius)', 'Panel', parseFloat(token('panel-radius')) || ''], ['10px', 'Choice', 10], ['26px', 'Capsule', 'full'], ['50%', 'Circle', 'full']], ([radius, title, size]) => `<span class="v g8 mid"><i class="ds-corner" style="border-radius:${radius}"></i><span class="s13 w4 muted">${esc(title)} · ${size}</span></span>`)}</div>`)),

  dsButtons: () => board('Buttons', 'One dark button in a view at most. Ordinary actions stay muted.',
    piece('PrimaryButton', 'primary()', primary(L('Save'), nothing)) + piece('With an icon', 'primary({ ic })', primary(L('Add a task'), nothing, { ic: 'plus' })) + piece('CapsuleActionStyle, not primary', 'primary({ plain })', primary(L('Cancel'), nothing, { plain: true })) + piece('Disabled', 'primary({ off })', primary(L('Save'), nothing, { off: true }))
    + piece('LittleButton', 'little()', `<div class="h g8">${little(L('Undo'), nothing)}${little(L('Save'), nothing, { dark: true })}</div>`)
    + piece('AddRow', 'addRow()', addRow(L('Add a task'), nothing)) + piece('ActionLink', 'actionLink()', actionLink(L('History'), 'clock', nothing)) + piece('SheetTop, close', 'closeButton()', closeButton(nothing))),

  dsRows: () => board('Headings and rows', 'A heading that opens something has an arrow. Rows have a ring, a name and an owner.',
    piece('PageHeader', 'pageHeader()', pageHeader(L('Household'), L('Nothing due today'))) + piece('NestHeading', 'heading()', heading(L('Tasks'), `<button>${T('Show all')}</button>`)) + piece('LinkHeading', 'linkHeading()', linkHeading(L('Notes'), nothing, '', L('Add a task'), nothing))
    + piece('RowText with TickButton', 'rowText(), tickButton()', each(A.store.board.tasks.slice(0, 2), (task, n) => `<div class="row" data-piece="${n ? 'TickButton' : 'RowText'}">${tickButton(n === 1, L('Complete'), nothing)}${rowText({ title: task.title, detail: n ? '' : L('Today'), owner: task.owner || A.store.me, done: n === 1 })}</div>`))
    + piece('LibraryRow', 'libraryRow()', libraryRow(A.store.board.lists[0].title, '5', 'note.text', nothing))),

  dsForms: () => board('Forms and choices', 'Settings and editors use iOS forms.', piece('ChoiceButton', 'segments()', segments([['a', L('Tasks')], ['b', L('Notes')], ['c', L('Household')]], 'a', nothing))
    + piece('Form with Toggle and Picker', 'cellToggle(), cellPicker()', cells([`<div data-piece="Toggle">${cellToggle(L('Reminders'), true, nothing)}</div>`, cellToggle(L('History'), false, nothing), cellPicker(L('Owner'), [['a', 'Anna'], ['b', 'Mikko']], 'a', nothing)]), 'Form')
    + piece('Stepper and button', 'cellStepper(), cellButton()', cells([cellStepper(L('Repeat'), 7, nothing), cellButton(L('Delete'), nothing, { ic: 'trash', color: 'red' })]), 'Stepper')
    + piece('Text field', 'field()', cells([cellField({ k: 'ds.empty', value: '', hint: L('Name'), on: nothing }), cellField({ k: 'ds.full', value: A.store.me, hint: L('Name'), on: nothing })]))),

  dsMarks: () => board('People and marks', 'Warm is the first person and green the second, everywhere.', piece('NestAvatar', 'avatar()', `<div class="h g14">${each([24, 32, 48], size => avatar(A.store.me, size) + avatar(A.store.partner, size))}</div>`) + piece('MemberPair', 'memberPair()', memberPair(40))
    + piece('Tick', 'tickMark()', `<div class="h g14">${tickMark(false)}${tickMark(true)}</div>`) + piece('ProgressView', 'spinner', spinner)
    + piece('Panel', '.panel()', `<div class="v g12"><div class="panel s16 w4">mist</div><div class="panel butter s16 w4">butter</div></div>`)
    + piece('Undo bar', 'undoBar()', `<div style="margin:0 -24px">${undoBar(L('Message deleted'), nothing)}</div>`) + piece('ContentUnavailableView', 'emptyView()', `<div style="margin:-50px 0">${emptyView(L('No suggestions'), 'sparkles')}</div>`)),

  dsIcons: () => board('Icons', 'SF Symbols in the app. The HTML draws them with Lucide.', `<div class="ds-icons" data-piece="Icons">${each(Object.keys(window.ICONS).sort(), name => `<span>${icon(name, 20)}<small>${esc(name)}</small></span>`)}</div>`),
})
