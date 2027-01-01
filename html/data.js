// The mock household. The same as Board.example() in Core/Examples.swift and CalendarFeed.samples in Core/CalendarFeed.swift.
'use strict'

const step = (title, owner, done = false) => ({ id: uid(), title, owner, done, doneBy: null })
const newTask = (title, owner, more = {}) => ({
  id: uid(), title, owner, listID: null, notes: '', due: null, steps: [], completed: null, created: now(), thankedBy: null, repeatDays: 0,
  repeatMonths: 0, autoDone: null, comments: [], links: [], previous: null, completedBy: null,
  duty: null, help: null, waiting: null, doing: false, why: null, helping: null, ...more,
})
const newRoutine = (title, room, owner, more = {}) => ({
  id: uid(), title, room, owner, minutes: 10, interval: 7, alternating: false, lastDone: null, paused: false, started: null, pausedAt: null,
  pausedTogether: false, days: [], remind: null, guide: null, refill: false, heavy: null, helping: null, ...more,
})
/// style: 'check', 'text', 'table' or 'link', as ListItem in NoteBlocks.swift.
const newItem = (title, section = '', detail = '', more = {}) => ({ id: uid(), title, section, detail, checked: false, source: '', linkedItemID: null, style: 'check', table: null, link: null, ...more })
const newList = (title, kind = 'checklist', more = {}) => ({
  id: uid(), title, kind, pinned: false, linkedID: null, items: [], sections: [], archived: null, useForSuggestions: true, checkedToBottom: true, created: now(), ...more,
})
const newMemory = (text, source, more = {}) => ({ id: uid(), text, source, topic: null, added: null, ...more })
const newDate = (title, kind, day, more = {}) => ({ id: uid(), title, kind, day, years: KINDS[kind].years, lead: KINDS[kind].lead, notes: '', added: now(), skipped: null, ...more })
/// The child's clothes, hobbies and so on: what one of the two looks after.
const newDuty = (title, icon, owner, more = {}) => ({ id: uid(), title, icon, owner, about: '', pieces: [], know: '', heavy: false, own: false, created: now(), ...more })
const newAffair = (group, title, owner, more = {}) => ({ id: uid(), group, title, company: '', price: null, yearly: false, due: null, owner, auto: false, notes: '', added: now(), ...more })
const newPerson = (name, facts, more = {}) => ({ id: uid(), name, facts: facts.map(([name, value = '']) => ({ id: uid(), name, value })), added: now(), ...more })
const newLine = (author, text, more = {}) => ({ id: uid(), author, text, assistant: false, created: now(), via: '', suggestion: null, actions: null, listID: null, taskID: null, topic: null, replyTo: null, chatName: null, ...more })

const emptyBoard = (first, second) => ({
  household: { first, second, checkIn: null }, tasks: [], routines: [], lists: [], memories: [], dates: [], messages: [], eventComments: [], history: [], useSuggestions: true,
  // As in Core/HomeLife.swift. `laundry` and `setup` are single records.
  duties: [], letters: [], affairs: [], people: [], weekNotes: [], weeks: [], laundry: null, setup: null,
})

function exampleBoard() {
  const board = emptyBoard('Anna', 'Mikko')
  board.tasks = [
    newTask(L('Book the daycare meeting'), 'Anna', {
      notes: L('Email Ella’s teacher with times that work for both of us.'), due: now(),
      steps: [step(L('Notice the letter'), 'Mikko', true), step(L('Check both calendars'), 'Anna', true), step(L('Email Ella’s teacher'), 'Anna')],
      comments: [{ id: uid(), author: 'Mikko', text: L('Tuesday afternoon works for me. I’m away on Thursday.'), created: new Date(now() - 3600000) }],
    }),
    newTask(L('Order school photos'), 'Mikko', { completed: now() }),
  ]
  board.routines = [
    newRoutine(L('Change the sheets'), L('Bedroom'), 'Mikko', { interval: 14, alternating: true }),
    newRoutine(L('Clean the shower'), L('Bathroom'), 'Anna', { minutes: 15 }),
    newRoutine(L('Wipe the counters'), L('Kitchen'), 'Anna', { minutes: 5, interval: 3, lastDone: now() }),
    newRoutine(L('Vacuum'), L('Living room'), 'Mikko', { minutes: 15, lastDone: now() }),
  ]
  const checked = { checked: true }
  const groceries = newList(L('Groceries'), 'groceries', {
    pinned: true,
    items: [
      newItem(L('Clementines'), L('Fresh produce'), '6'), newItem(L('Baby spinach'), L('Fresh produce'), L('1 bag')), newItem(L('Avocados'), L('Fresh produce'), '2'),
      newItem(L('Oat milk'), L('Pantry'), L('2 cartons')), newItem(L('Coffee beans'), L('Pantry'), '500 g'),
      ...['Butter', 'Flour', 'Eggs'].map(name => newItem(L(name), '', '', checked)),
    ],
  })
  const christmas = newList(L('Christmas 2026'), 'checklist', {
    pinned: true,
    items: [
      newItem(L('Wrap Ella’s gift'), L('Gifts')), newItem(L('Write cards for grandparents'), L('Gifts')),
      newItem(L('Pick up the cake'), L('Food & family'), L('Wed 23 Dec · 14:00')), newItem(L('Bring the cookie cutters'), L('Food & family')),
      ...['Order the cake', 'Buy stamps', 'Get a tree', 'Hang lights'].map(name => newItem(L(name), '', '', checked)),
    ],
  })
  const schedule = newList(L('Christmas schedule 2026'), 'schedule', {
    linkedID: christmas.id,
    items: [
      newItem(L('Wrap presents after bedtime'), L('Wednesday 23 Dec')), newItem(L('Rice porridge at our place'), L('Thursday 24 Dec'), '10:00'),
      newItem(L('Dinner at Grandma’s'), L('Thursday 24 Dec'), '16:00'), newItem(L('Long walk and a sauna'), L('Friday 25 Dec')),
      newItem(L('Leftovers and board games'), L('Saturday 26 Dec')),
    ],
  })
  christmas.linkedID = schedule.id
  const past = newList(L('Weekend at Grandma’s'), 'packing', { items: [newItem(L('Ella’s blanket'), L('Ella'), '', checked), newItem(L('Pyjamas'), L('Ella'), '', checked)] })
  const packed = ['Mittens', 'Jumpers', 'Socks', 'Hats', 'Thermals', 'Snow pants', 'Jackets', 'Scarves', 'Pyjamas', 'Toothbrushes', 'Shampoo', 'Books', 'Headphones', 'Water bottles', 'First aid kit', 'Sled']
  const lapland = newList(L('Lapland trip'), 'packing', {
    pinned: true,
    items: [
      newItem(L('Snow boots'), L('Ella')), newItem(L('Ella’s blanket'), L('Ella'), '', { source: past.title }),
      newItem(L('Car charger'), L('Car'), '', { source: L('Household memory') }), newItem(L('Road snacks'), L('Car')),
      ...packed.map(name => newItem(L(name), L('Essentials'), '', checked)),
    ],
  })
  board.lists = [groceries, lapland, christmas, schedule, past]
  board.memories = [newMemory(L('Pack the car charger for road trips.'), L('Summer cabin · Mikko'))]
  board.duties = [
    newDuty(L('Daycare and school'), 'backpack', 'Anna', { about: L('Messages, absences, meetings and forms.'), pieces: [L('Read this week’s messages'), L('Tell them about absences')] }),
    newDuty(L('Ella’s clothes'), 'tshirt', 'Anna', {
      about: L('Sizes, what’s missing, buying, and passing on what’s too small.'), pieces: [L('Measure Ella’s height and feet'), L('Take the small ones to the flea market')], know: L('Size 128, shoes 32.'),
    }),
    newDuty(L('Cleaning'), 'sparkles', 'Mikko', { about: L('The routines under Household.') }),
  ]
  const ahead = days => addDays(startOf(now()), days)
  const birthday = ahead(20)
  board.dates = [
    newDate(L('Ella’s birthday'), 'birthday', dayText(new Date(birthday.getFullYear() - 8, birthday.getMonth(), birthday.getDate())), { notes: L('Likes skating and horses. Wears size 128.') }),
    newDate(L('Car inspection'), 'inspection', dayText(ahead(27)), { lead: 30 }),
    newDate(L('Mikko’s passport'), 'passport', dayText(ahead(84)), { years: 5, lead: 90 }),
  ]
  // Without end days, as those would also be among the dates to remember.
  board.affairs = [
    newAffair('insurance', L('Home insurance'), 'Mikko', { company: L('Insurance company'), price: 264, yearly: true }),
    newAffair('bill', L('Electricity'), 'Mikko', { company: L('Electricity company'), price: 74, auto: true }),
    newAffair('contract', L('Home internet'), 'Anna', { company: L('Operator'), price: 30, auto: true }),
  ]
  board.people = [newPerson('Ella', [[L('School or daycare'), L('First grade')], [L('Allergies'), L('Nuts')], [L('Size'), '128']])]
  board.letters = [newMessage('Anna', { to: L('Daycare'), about: L('Ella’s meeting'), ideas: [{ who: 'Anna', text: L('Tuesday afternoon works for both of us') }, { who: 'Mikko', text: L('Thursday doesn’t work') }] })]
  board.laundry = newLaundry('Anna', { days: [1, 3, 5] })
  // Two and three weeks ago.
  const week = back => dayText(addDays(startOf(now()), -((now().getDay() + 6) % 7) - 7 * back))
  board.weeks = [{ id: week(2), lit: [0, 1, 3, 6], moment: L('Skating together after daycare'), thanks: [] }, { id: week(3), lit: [2, 5], moment: '', thanks: [] }]
  return board
}

function sampleEvents() {
  const day = startOf(now())
  const event = (id, title, days, start, end, location, members, more = {}) => ({
    id: 'sample-' + id, title: L(title), start: at(addDays(day, days), ...start), end: at(addDays(day, days), ...end), allDay: false, location: L(location), guests: members, members,
    calendar: 'Huushold', alert: null, notes: '', eventID: null, ...more,
  })
  return [
    event('swimming', 'Ella’s swimming lesson', -2, [17, 30], [18, 15], 'Yrjönkatu swimming hall', ['Mikko']),
    event('dinner', 'Dinner at Liisa’s', 2, [18, 30], [21, 0], 'Kallio', ['Anna', 'Mikko']),
    event('cottage', 'Cottage weekend', 4, [0, 0], [0, 0], 'Sysmä', ['Anna', 'Mikko'], { allDay: true, end: addDays(day, 6) }),
    event('parents', 'Parents’ evening', 9, [18, 0], [19, 0], 'Daycare', ['Anna']),
    event('dentist', 'Dentist', 0, [10, 30], [11, 0], 'Töölö dental clinic', ['Anna'], { alert: 60 }),
    event('concert', 'Ella’s winter concert', 0, [17, 0], [18, 0], 'School hall', ['Anna', 'Mikko'], { alert: 30, notes: L('Bring: indoor shoes') }),
  ]
}

/// Something shared from another app, as in the app's UI tests.
function sharedLetter() {
  const day = days => fmtDigits(addDays(now(), days))
  return {
    id: uid(), title: LANG === 'fi' ? 'Koulun tiedote' : 'News from school', link: null, spoken: false,
    text: LANG === 'fi'
      ? `Hyvät huoltajat,\nKevätkonsertti on ${day(20)} klo 17.30-19.00 liikuntasalissa.\nPalauttakaa kuvauslupalappu viimeistään ${day(6)}.`
      : `Dear parents,\nThe spring concert is on ${day(20)} at 17:30-19:00 in the gym.\nPlease return the photo form by ${day(6)}.`,
  }
}
const fmtDigits = date => `${date.getDate()}.${date.getMonth() + 1}.${date.getFullYear()}`

/// Web finds for the chat and task link cards.
const sampleLinks = () => LANG === 'fi' ? [
  { id: 'https://www.prisma.fi/tuotteet/110880322', title: 'Kuoma Lumi -talvisaappaat', price: '64,95 €', detail: 'koko 27 · uusi · Prisma', note: 'Lämmin vuori koosta 27 alkaen.' },
  { id: 'https://ninyes.fi/en/products/reima-vikkela', title: 'Reima Vikkelä -talvikengät, meripihka', price: '12,50 €', detail: 'koko 27 · käytetty · hintaa ei tarkistettu', note: '' },
] : [
  { id: 'https://www.prisma.fi/tuotteet/110880322', title: 'Kuoma Lumi winter boots', price: '64,95 €', detail: 'size 27 · new · Prisma', note: 'Warm lining from size 27 up.' },
  { id: 'https://ninyes.fi/en/products/reima-vikkela', title: 'Reima Vikkelä winter shoes, amber', price: '12,50 €', detail: 'size 27 · used · price not checked', note: '' },
]
