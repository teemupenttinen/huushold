// Every view and state of the app, once. The canvas, the list at the side and Tools/check-html.mjs all read this.
// `swift` names the SwiftUI views a screen shows. `set` brings a fresh sample household to that state.
'use strict'

const SCREENS = []
let currentGroup = ''
const group = (name, screens) => { currentGroup = name; screens() }
const screen = (id, title, swift, set = () => {}) => SCREENS.push({ id, group: currentGroup, title, swift: swift ? swift.split(' ') : [], set })
/// Something being tried out here first: it has no SwiftUI views yet.
const draft = (id, title, set) => screen('draft-' + id, title, '', set)
const onWatch = set => (app, store) => { app.special = SPECIAL.watch; watchState(app); set(app, store) }
const watchScreen = (id, title, swift, set) => SCREENS.push({ id, group: currentGroup, title, swift: swift.split(' '), watch: true, set: onWatch(set) })
/// Something on Apple Watch without SwiftUI views: drawn by watchOS itself, or a design that isn't built yet.
const planned = (id, title, set = () => {}, by = 'Not in the app yet') => SCREENS.push({ id, group: currentGroup, title, swift: [], by, watch: true, set: onWatch(set) })

// Ways to get somewhere
const go = (tab, ...path) => (app, store) => { store.tab = tab; store.path = path }
const sheet = (type, props = () => ({}), values) => (app, store) => { app.present(type, props(store)); if (values) seed(app, app.sheets.at(-1).id, typeof values === 'function' ? values(store) : values) }
/// Fills in what a view keeps for itself, after it has been drawn once.
function seed(app, key, values) { app.draw(); Object.assign(app.local[key] ??= {}, values) }
const then = (...steps) => (app, store) => { for (const step of steps) step(app, store) }
const tapped = (id, index = 0) => app => { app.draw(); app.tap(id, index) }
const held = (id, index = 0) => app => { app.draw(); const target = app.el.querySelectorAll(`[data-id="${id}"]`)[index].closest('[data-ctx]'); app.anchor = target.getBoundingClientRect(); app.run(() => app.handlers[target.dataset.ctx](target)) }
const exampleKey = () => ({ value: 'sk-example-not-a-real-key-A1b2', models: [PROMPTS.model, 'gpt-6.1-luna'], model: PROMPTS.model, busy: false, message: null })
const withKey = (app, store) => Object.assign(store.prefs, { exampleKey: exampleKey(), source: 'key', agreed: true })
const taskID = store => store.board.tasks[0].id
const noteOf = (store, n) => store.board.lists[n].id // 0 groceries, 1 Lapland, 2 Christmas, 3 schedule, 4 packed before
const emptyHousehold = (app, store) => { store.board = emptyBoard('Anna', 'Mikko'); store.demo = false }
const fi = (finnish, english) => LANG === 'fi' ? finnish : english

// Example replies
const minutesAgo = n => new Date(now() - n * 60000)
function talk(store, question, answer, more = {}, thread = {}, minutes = 12) {
  const asked = newLine(more.by ?? 'Anna', question, { ...thread, created: minutesAgo(minutes) })
  delete more.by
  const line = newLine('Huushold', answer, { ...thread, assistant: true, via: L('Via Claude on your Mac'), replyTo: asked.id, created: minutesAgo(minutes - 1), ...more })
  store.board.messages.push(asked, line)
  return line
}
function tyres(app, store) {
  const run = new AgentRun(store)
  const call = (name, args) => run.perform(name, JSON.stringify(args))
  call('create_task', { title: fi('Varaa talvirenkaiden vaihto', 'Book winter tyres'), due: dayText(addDays(now(), 4)) })
  call('remember', { text: fi('Renkaat ovat säilytyksessä rengasliikkeessä.', 'Tyres are stored at the shop.'), topic: fi('Auto', 'Car') })
  call('create_routine', { title: fi('Puhdista vedenkeitin', 'Descale kettle'), room: L('Kitchen'), interval_days: 60 })
  return talk(store, fi('Hoida renkaat, ja vedenkeitin pitäisi puhdistaa välillä', 'Sort out the tyres, and the kettle needs descaling now and then'), fi('Lisäsin tehtävän renkaista ja rutiinin vedenkeittimelle. Muistan myös, missä renkaat ovat.', 'I added a task for the tyres and a routine for the kettle. I’ll also remember where the tyres are.'), { actions: run.log() })
}
const records = (app, store) => {
  const event = sampleEvents()[5], task = store.board.tasks[0], { board } = store
  talk(store, fi('Mitä tänään on?', 'What’s on today?'), [
    fi('Kaksi menoa ja yksi tehtävä.', 'Two events and one task.'), '', `## ${fi('Tänään', 'Today')}`,
    recordMarkdown(sampleEvents()[4].title, 'event', 'sample-dentist'), recordMarkdown(event.title, 'event', event.id), recordMarkdown(task.title, 'task', task.id), '',
    `## ${fi('Muuta', 'Also')}`, recordMarkdown(board.lists[0].title, 'list', board.lists[0].id), recordMarkdown(board.routines[0].title, 'routine', board.routines[0].id), recordMarkdown(board.dates[0].title, 'date', board.dates[0].id), recordMarkdown(board.memories[0].text, 'memory', board.memories[0].id),
  ].join('\n'))
}
const table = (app, store) => talk(store, fi('Vertaa kahta mökkiä', 'Compare the two cabins'), [
  fi('Tässä **molemmat** rinnakkain:', 'Here are **both** side by side:'), '', fi('| Mökki | Hinta | Sauna |', '| Cabin | Price | Sauna |'), '|---|---|---|', fi('| Sysmä | 180 € / yö | Rannassa |', '| Sysmä | 180 € / night | By the lake |'), fi('| Kuhmo | 140 € / yö | Sisällä |', '| Kuhmo | 140 € / night | Indoors |'), '',
  `### ${fi('Muista', 'Remember')}`, fi('- Liinavaatteet eivät kuulu hintaan', '- Bed linen isn’t included'), fi('- Avaimet haetaan *ennen kuutta*', '- Collect the keys *before six*'),
].join('\n'))
const finds = (app, store, thread = {}) => talk(store, fi('Etsi Ellalle talvikengät, koko 27', 'Find winter boots for Ella, size 27'), [fi('Kaksi hyvää vaihtoehtoa:', 'Two good options:'), ...sampleLinks().map(linkMarkdown)].join('\n'), {}, thread)
const ideas = (app, store) => {
  const { board } = store, change = (kind, ref, more) => ideaChange({ change: kind, ref: '', title: '', owner: '', due: '', items: [], days: 0, ...more }, ref, store), soon = addDays(startOf(now()), 2)
  const base = { by: soon, timed: false, steps: [], notes: '', owner: null, anyDay: false }
  Object.assign(store.prefs, { tailored: true })
  store.ahead.today = []
  store.ahead.ideas = [
    { ...base, id: 'ai|cottage', kind: 'other', title: L('Cottage weekend'), date: addDays(startOf(now()), 4), message: fi('Mökkiviikonloppuun on neljä päivää, eikä ostoslistalla ole vielä eväitä.', 'The cottage weekend is in four days and the shopping note has no food for it yet.'), origin: 'From your calendar', link: { kind: 'event', id: 'sample-cottage' }, options: [[change('add_items', { kind: 'list', id: board.lists[0].id }, { items: [fi('Makkaraa', 'Sausages'), fi('Leipää', 'Bread')] })]] },
    { ...base, id: 'ai|daycare', kind: 'other', title: board.tasks[0].title, date: soon, message: fi('Päiväkodin tapaaminen on siirtynyt jo kolmesti. Hoitaisiko Mikko sen?', 'The daycare meeting has been put off three times. Could Mikko take it?'), link: { kind: 'task', id: board.tasks[0].id }, options: [[change('give_task', { kind: 'task', id: board.tasks[0].id }, { owner: 'Mikko' })], [change('move_task', { kind: 'task', id: board.tasks[0].id }, { due: dayText(soon) })]] },
  ]
}
const steps = store => ({ kind: 'steps', title: store.board.tasks[0].title, lines: [fi('Ehdota kahta aikaa', 'Suggest two times'), fi('Lisää tapaaminen kalenteriin', 'Add the meeting to the calendar')], target: taskID(store), applied: null })
const plans = store => ({ kind: 'tasks', title: fi('Joulun valmistelut', 'Getting ready for Christmas'), lines: [fi('Osta kynttilöitä', 'Buy candles'), fi('Paista piparit', 'Bake gingerbread')], applied: null })
/// A chat with a request under way.
const waiting = (key, lines = []) => app => seed(app, key, { work: { lines, stop: new AbortController() } })

group('Home', () => {
  screen('home', 'Home', 'TodayView TodayCalendarSection EventRow AheadSection NestDock CaptureButton TaskRow AddRow DockItem ProfileButton PageHeader NestHeading')
  screen('home-new-task', 'Writing a new task', 'NewTaskRow NewTaskField', app => seed(app, 'home', { line: 'new', draft: fi('Osta kynttilöitä huomenna', 'Buy candles tomorrow') }))
  screen('home-done', 'Done today, unfolded', 'FoldedDone DoneBy ThanksHeart', (app, store) => { store.credit(store.board.tasks[1], 'Mikko'); store.board.tasks[1].completedBy = 'Mikko'; store.complete(store.board.tasks[0]); store.finished = null; seed(app, 'home', { done: true, tasks: true, routines: true }) })
  screen('home-finished', 'A task just finished, with Undo', 'UndoBar', (app, store) => store.complete(store.board.tasks[0]))
  screen('home-removed', 'A task just deleted, with Undo', 'UndoTaskBar SwipeToDelete', (app, store) => store.deleteTask(taskID(store)))
  screen('home-dust', 'Dust when cleaning waits', 'DustLayer DustOnGlass DustOnBar DustPile DustBunny', (app, store) => { for (const r of store.board.routines) Object.assign(r, { lastDone: addDays(now(), -60), started: addDays(now(), -90) }) })
  screen('home-empty', 'A new household', 'AheadSection', emptyHousehold)
  screen('home-shared', 'Something shared is waiting', 'SharedWaiting', (app, store) => store.shared.push(sharedLetter()))
  screen('home-speaking', 'Holding the middle button to speak', 'RecordingCard HoldStyle', app => { app.held = { words: fi('Osta maitoa ja muistuta huomenna', 'Buy milk and remind me tomorrow') } })
  screen('home-listening', 'Before any words', 'RecordingCard', app => { app.held = { words: '' } })
  screen('home-notice', 'A message from the app', 'NoticeBanner', (app, store) => { store.notice = L('You and %@ both changed %@%@. Your version was kept; %@’s is in History.', 'Mikko', L('the task %@', `“${store.board.tasks[0].title}”`), '', 'Mikko') })
})

group('Suggestions and dates', () => {
  screen('suggestions-none', 'No suggestions', 'AheadSection', then((app, store) => { store.board.dates = []; store.introduced = true }, scrolled))
  screen('suggestions-date', 'A suggestion from a date', 'AheadCard', scrolled)
  screen('suggestions-ai', 'Ready changes from the AI', 'AheadCard', then(withKey, ideas, scrolled))
  screen('suggestions-looking', 'Looking for suggestions', 'AheadSection SuggestionRunner', then(withKey, (app, store) => { store.board.dates = []; store.prefs.tailored = true; store.ahead.writing = true }, scrolled))
  screen('suggestions-failed', 'The last look failed', 'AheadSection', then(withKey, (app, store) => { store.prefs.tailored = true; store.ahead.problem = L('No connection to ChatGPT. Check your connection and try again.').replaceAll('ChatGPT', 'OpenAI'); seed(app, 'ahead', { refreshed: true }) }, scrolled))
  screen('suggestions-taken', 'Taken, with Undo', 'AheadDone', then((app, store) => store.take(store.suggestions[0], 'Anna'), scrolled))
  screen('suggestions-consent', 'Letting the AI look daily', 'AheadConsent', then(withKey, tapped('ahead.ai')))
  screen('dates', 'Dates to remember', 'DatesView', go('household', { name: 'dates' }))
  screen('dates-empty', 'No dates yet', 'DatesView', then(emptyHousehold, go('household', { name: 'dates' })))
  screen('date-new', 'New date', 'DateEditor', sheet('date'))
  screen('date-edit', 'Edit a date', 'DateEditor', sheet('date', s => ({ id: s.board.dates[2].id })))
})

group('Tasks', () => {
  screen('tasks', 'All tasks', 'TasksView TaskRow ChoiceButton', go('home', { name: 'tasks' }))
  screen('tasks-empty', 'No tasks', 'TasksView', then(emptyHousehold, go('home', { name: 'tasks' })))
  screen('task', 'A task', 'TaskDetailView TaskDescription CommentRow MessageText TaskAddRow ActionLink', (app, store) => { store.path = [{ name: 'task', id: taskID(store) }] })
  screen('task-links', 'A task with saved web pages', 'WebCard CardIcon LinkMenuItems', (app, store) => { store.board.tasks[0].links = sampleLinks(); store.path = [{ name: 'task', id: taskID(store) }] })
  screen('task-describe', 'Writing details and a step', 'TaskDescription TaskAddRow', (app, store) => { store.path = [{ name: 'task', id: taskID(store) }]; seed(app, 'task' + taskID(store), { describing: true, adding: true }) })
  screen('task-done', 'A finished task', 'TaskCredit ThanksHeart', (app, store) => { store.path = [{ name: 'task', id: store.board.tasks[1].id }]; Object.assign(store.board.tasks[1], { completedBy: 'Mikko', thankedBy: 'Anna' }) })
  screen('task-discussion', 'Discussion with Huushold', 'ChatView ReviewCard MessageText', (app, store) => { const thread = { taskID: taskID(store) }; talk(store, fi('Mitä tästä puuttuu?', 'What’s missing here?'), fi('Kaksi vaihetta voisi auttaa.', 'Two more steps could help.'), { suggestion: steps(store) }, thread); store.path = [{ name: 'task', id: taskID(store) }]; app.scrollEnd = true; toEnd(app) })
  screen('task-edit', 'Edit a task', 'TaskEditor RepeatPicker', sheet('task', s => ({ id: taskID(s) })))
})

group('Calendar', () => {
  screen('calendar', 'Month', 'CalendarMonthView DayCell EventRow', go('home', { name: 'calendar' }))
  screen('event', 'An event', 'EventDetailView EventDiscussion', go('home', { name: 'event', id: 'sample-concert' }))
  screen('event-comments', 'An event with comments', 'EventDiscussion CommentRow', then((app, store) => store.board.eventComments.push({ event: 'sample-concert', comment: { id: uid(), author: 'Mikko', text: fi('Minä haen Ellan harjoituksista.', 'I’ll pick Ella up from practice.'), created: minutesAgo(50) } }), go('home', { name: 'event', id: 'sample-concert' })))
  screen('event-new', 'New event (iOS editor)', 'CalendarMonthView', sheet('event'))
  screen('calendars', 'Choosing calendars', 'CalendarPickerView', (app, store) => { Object.assign(store.prefs, { calendarAccess: 'granted', calendars: ['Family', 'Perhe'] }); app.present('calendars') })
  screen('calendars-ask', 'Before calendar access', 'CalendarPickerView', sheet('calendars'))
  screen('calendars-denied', 'Calendar access denied', 'CalendarPickerView', (app, store) => { store.prefs.calendarAccess = 'denied'; app.present('calendars') })
})

group('Capture and sharing', () => {
  screen('capture', 'Quick capture', 'CaptureView SheetTop DictationButton TextAttachmentButton', sheet('capture'))
  const thoughts = () => fi('Osta maitoa\nVaraa kampaaja\nAuton laturi on keltaisessa kassissa', 'Buy milk\nBook a haircut\nThe car charger is in the yellow bag')
  screen('capture-review', 'Tasks to review', 'CaptureView', (app, store) => sheet('capture', undefined, { note: thoughts(), drafts: thoughts().split('\n').slice(0, 2).map(t => newTask(t, 'Anna')) })(app, store))
  screen('capture-ai', 'With an AI', 'CaptureView PhotoTray', then(withKey, (app, store) => sheet('capture', undefined, { note: thoughts() })(app, store)))
  screen('capture-sorting', 'The AI is sorting', 'CaptureView', then(withKey, (app, store) => sheet('capture', undefined, { note: thoughts(), working: { progress: [L('Added task “%@”', fi('Varaa kampaaja', 'Book a haircut'))], stop: new AbortController() } })(app, store)))
  screen('capture-sorted', 'Sorted, with Undo', 'ActionsCard ReplyText', then(withKey, (app, store) => { const result = tyres(app, store); sheet('capture', undefined, { result })(app, store) }))
  screen('capture-consent', 'Letting OpenAI sort', 'CaptureView', then(withKey, (app, store) => { store.prefs.agreed = false; sheet('capture', undefined, { note: thoughts() })(app, store) }, tapped('capture.sort')))
  const dump = values => app => openDump(app, { text: sampleSaid(), ...values })
  const sortedDump = more => (app, store) => openDump(app, { text: sampleSaid(), step: 'sorted', items: readDump(mockDump('Said:\n' + sampleSaid(), store), store), ...more })
  screen('dump', 'Emptying your head, hands-free', 'DumpView DumpWaves FullScreenPage', dump({ active: true }))
  screen('dump-start', 'Before any words', 'DumpView', dump({ active: true, text: '' }))
  screen('dump-type', 'Typing it instead', 'DumpView', dump({ active: false }))
  screen('dump-denied', 'Not allowed to listen', 'DumpView', dump({ active: false, text: '', problem: L('Allow microphone access in Settings to use dictation.'), denied: true }))
  screen('dump-sorting', 'Sorting it out', 'DumpView', dump({ step: 'sorting' }))
  screen('dump-sorted', 'What came of it', 'DumpView DumpRow DumpQuestion', sortedDump())
  screen('dump-local', 'Sorted on this iPhone, as the AI couldn’t be reached', 'DumpView DumpRow', (app, store) => openDump(app, { text: sampleSaid(), step: 'sorted', note: L('The AI couldn’t be reached, so this was sorted on this iPhone.'), items: findDump(sampleSaid(), store) }))
  screen('dump-none', 'Everything was left out', 'DumpView', sortedDump({ items: [] }))
  screen('dump-consent', 'Letting OpenAI sort it', 'DumpView', then(withKey, (app, store) => { store.prefs.agreed = false }, dump({ active: false }), tapped('dump.stop')))
  screen('dump-saved', 'Saved, with Undo', 'UndoTaskBar', then(sortedDump(), tapped('dump.save')))
  screen('review-shared', 'Reviewing something shared', 'ReviewSheet SharedReviewView SuggestedRow', sheet('review', () => ({ item: sharedLetter() })))
  screen('review-reading', 'The AI is reading it', 'SharedReviewView', sheet('review', () => ({ item: sharedLetter() }), { reading: true }))
  screen('review-spoken', 'Reviewing what was said', 'SharedReviewView SuggestedRow', sheet('review', () => ({ item: { id: uid(), title: '', link: null, spoken: true, text: fi('Osta maitoa ja leipää. Muistuta minua huomenna klo 9.00 soittamaan hammaslääkärille.', 'Buy milk and bread. Remind me to call the dentist tomorrow at 9:00.') } })))
  screen('share', 'Share to Huushold, from another app', 'ShareView', app => { app.special = SPECIAL.share })
  screen('share-unreadable', 'Nothing readable to share', 'ShareView', app => { app.special = SPECIAL.share; seed(app, 'share', { unreadable: true }) })
})

group('Notes', () => {
  const note = n => (app, store) => { store.tab = 'lists'; store.path = [{ name: 'list', id: noteOf(store, n) }] }
  screen('notes', 'Notes', 'ListsView LibraryRow', go('lists'))
  screen('notes-search', 'Searching notes', 'ListsView', then(go('lists'), app => seed(app, 'lists', { searching: true, search: fi('jou', 'chr') })))
  screen('notes-empty', 'No notes', 'ListsView', then(emptyHousehold, go('lists')))
  screen('notes-removed', 'A note just deleted, with Undo', 'RemovedNoteBar', then(go('lists'), (app, store) => { store.deleteNote(noteOf(store, 4)) }))
  screen('note-groceries', 'Groceries', 'ListDetailView CommitField NoteTool', note(0))
  screen('note-packing', 'Packing', 'ListDetailView', note(1))
  screen('note-checklist', 'A checklist with a linked schedule', 'ListDetailView', note(2))
  screen('note-schedule', 'A schedule', 'ListDetailView', note(3))
  screen('note-options', 'Note options', 'ListDetailView', then(note(0), tapped('note.options')))
  screen('note-mixed', 'Text, a table and a web page', 'ListDetailView TableBlock WebCard', (app, store) => {
    const list = newList(fi('Mökin vuokraus', 'Renting a cabin'), 'checklist', { items: [newItem(fi('Kysytään ensin Liisalta, onko Sysmän mökki vapaana.', 'Ask Liisa first if the Sysmä cabin is free.'), '', '', { style: 'text' }), newItem('', '', '', { style: 'table', table: fi([['Mökki', 'Hinta'], ['Sysmä', '180 €'], ['Kuhmo', '140 €']], [['Cabin', 'Price'], ['Sysmä', '180 €'], ['Kuhmo', '140 €']]) }), newItem(fi('Varaa viikonloppu', 'Book the weekend')), newItem(sampleLinks()[0].title, '', '', { style: 'link', link: sampleLinks()[0] })] })
    store.board.lists.unshift(list); store.tab = 'lists'; store.path = [{ name: 'list', id: list.id }]
  })
  screen('note-chat', 'Asking about a note', 'ChatView ReplyText', (app, store) => { talk(store, fi('Mitä puuttuu puurosta?', 'What do we need for porridge?'), fi('Riisi ja kaneli. Lisäänkö ne?', 'Rice and cinnamon. Shall I add them?'), {}, { listID: noteOf(store, 0) }); note(0)(app, store); toEnd(app) })
  screen('note-item', 'Edit an entry', 'ListItemEditor LibrarySheetFrame', sheet('item', s => ({ list: noteOf(s, 0), item: s.board.lists[0].items[0] })))
  screen('note-paste', 'Paste from Apple Notes', 'ListPasteSheet', sheet('paste', s => ({ id: noteOf(s, 0) }), () => ({ text: fi('- [ ] Riisi\n- [ ] Kaneli\n- [x] Voi', '- [ ] Rice\n- [ ] Cinnamon\n- [x] Butter') })))
  screen('note-rename', 'Rename a note', 'ListRenameSheet', then(note(0), sheet('rename', s => ({ id: noteOf(s, 0) }))))
  screen('note-link', 'Link a schedule', 'ListLinkSheet LibraryChoice', sheet('link', s => ({ id: noteOf(s, 1) })))
  screen('note-copy', 'Use again', 'ListCopySheet LibraryChoice', sheet('copy', s => ({ id: noteOf(s, 2) })))
  screen('archive', 'Archive', 'ArchiveView ArchivedRow', then((app, store) => { store.board.lists[4].archived = addDays(now(), -12) }, go('lists', { name: 'archive' })))
  screen('archive-empty', 'Nothing archived', 'ArchiveView', go('lists', { name: 'archive' }))
})

group('Household', () => {
  screen('household', 'Household', 'HouseholdView MemberPair LinkRow NestAvatar', go('household'))
  screen('household-all', 'All routines', 'HouseholdView', then(go('household'), app => seed(app, 'household', { all: true })))
  screen('household-empty', 'No routines yet', 'HouseholdView', then(emptyHousehold, go('household')))
  screen('routine-new', 'New routine', 'RoutineEditor', sheet('routine'))
  screen('routine-edit', 'Edit a routine', 'RoutineEditor', sheet('routine', s => ({ id: s.board.routines[2].id })))
  screen('reset', 'Home reset, choosing time', 'CleaningSession', sheet('reset'))
  screen('reset-on', 'Home reset, cleaning', 'CleaningSession TickButton', sheet('reset', undefined, s => ({ ids: s.board.routines.slice(0, 2).map(r => r.id), done: [s.board.routines[0].id] })))
  screen('weekly', 'Weekly check-in', 'WeeklyView', sheet('weekly'))
  screen('memory', 'Memory', 'MemoryView', (app, store) => { store.board.memories.push(newMemory(fi('Wifi-salasana on jääkaapin kyljessä.', 'The wifi password is on the side of the fridge.'), 'Anna', { topic: fi('Koti', 'Home'), added: now() })); go('household', { name: 'memory' })(app, store) })
  screen('memory-empty', 'Nothing remembered yet', 'MemoryView', then(emptyHousehold, go('household', { name: 'memory' })))
  screen('memory-new', 'New memory', 'MemoryEditor', sheet('memory'))
  screen('memory-edit', 'Edit a memory', 'MemoryEditor', sheet('memory', s => ({ id: s.board.memories[0].id })))
})

group('Ask', () => {
  const ask = go('ask')
  screen('ask', 'Ask, before the first question', 'ChatView', ask)
  screen('ask-records', 'A reply with things from Huushold', 'ReplyText ReplyCard', then(records, ask))
  screen('ask-table', 'A reply with a table', 'ReplyText', then(table, ask))
  screen('ask-actions', 'Changes made, with Undo', 'ActionsCard', then(tyres, ask))
  screen('ask-undone', 'Changes undone', 'ActionsCard', then((app, store) => AgentRun.undo(store, tyres(app, store)), ask))
  // What the AI does with the rest of the home. The tools are really run, so the lines and Undo are the real ones.
  const did = (question, answer, ...calls) => (app, store) => { const run = new AgentRun(store); run.context(''); for (const [name, args] of calls) run.perform(name, JSON.stringify(typeof args === 'function' ? args(run) : args)); return talk(store, question, run.linked(typeof answer === 'function' ? answer(run) : answer), { actions: run.log() }) }
  const refOf = (run, letter, n = 0) => [...run.refs.keys()].filter(k => k[0] === letter && !k.includes('.'))[n]
  const homeRecords = allowed => (app, store) => {
    const more = { about: '', pieces: [], know: '', heavy: false, own: false, created: now() }
    store.board.duties = [{ id: uid(), title: fi('Juhlat ja lahjat', 'Parties and gifts'), icon: 'gift', owner: 'Anna', ...more }, { id: uid(), title: fi('Päiväkoti', 'Daycare'), icon: 'backpack', owner: 'Anna', ...more }]
    store.board.setup = { ...store.board.setup, detailsToAI: allowed }
  }
  screen('ask-weekday', 'A reminder for the other one and a weekday routine', 'ActionsCard', then(did(fi('Muistuta Mikkoa huomenna seitsemältä ottamaan lelu päiväkotiin. Imurointi lauantaisin kello kymmenen.', 'Remind Mikko tomorrow at seven to take the toy to daycare. Vacuuming on Saturdays at ten.'), fi('Mikko saa muistutuksen huomenna, ja imurointi on nyt lauantaisin.', 'Mikko gets the reminder tomorrow, and vacuuming is now on Saturdays.'),
    ['create_task', () => ({ title: fi('Ota lelu päiväkotiin', 'Take the toy to daycare'), owner: 'Mikko', due: stamp(at(addDays(now(), 1), 7)) })], ['update_routine', run => ({ routine: refOf(run, 'r', 3), weekdays: ['sat'], remind: '10:00' })]), ask))
  screen('ask-home', 'Responsibilities, laundry and a message', 'ActionsCard ReplyCard', then(homeRecords(false), did(fi('Mikko huolehtii hammaslääkäriajoista ja pyykeistä. Anna viikkaa tällä kertaa. Kirjoitetaan päiväkodille viesti torstaista.', 'Mikko looks after the dentist appointments and the laundry. Anna folds this time. Let’s write the daycare a message about Thursday.'), run => `${fi('Nämä ovat nyt paikoillaan. Lähetätte viestin itse, kun se on valmis:', 'All set. You send the message yourselves once it’s ready:')}\n[[${refOf(run, 'q')}]]\n[[${refOf(run, 'o', 2)}]]`,
    ['save_responsibility', { title: fi('Hammaslääkäriajat', 'Dentist appointments'), owner: 'Mikko' }], ['update_laundry', { owner: 'Mikko', parts: ['fold'], by: 'Anna' }], ['save_message', run => ({ to: fi('Päiväkoti', 'Daycare'), about: fi('Ellan torstai', 'Ella’s Thursday'), responsibility: refOf(run, 'o', 1), ideas: [fi('Haku jo kello 14', 'Pick-up already at 14:00')] })]), ask))
  screen('ask-week', 'A heavy week', 'ActionsCard', then(homeRecords(false), did(fi('Tämä viikko on raskas, synttärit painaa', 'This week is heavy, the birthday weighs on me'), fi('Kirjasin sen. Siirretäänkö jotain ensi viikkoon?', 'I noted it. Shall we move something to next week?'), ['say_week', run => ({ words: fi('Raskas viikko, synttärit painaa', 'A heavy week, the birthday weighs on me'), heavy: [refOf(run, 'o')] })]), ask))
  screen('ask-details', 'Insurance and facts about a person', 'ActionsCard ReplyCard', then(homeRecords(true), did(fi('Kotivakuutus päättyy 1.3. ja Ellan kengänkoko on nyt 29', 'The home insurance ends on 1 March, and Ella’s shoe size is now 29'), run => `${fi('Tallensin molemmat. Muistutan vakuutuksesta kuukautta ennen.', 'I saved both. I’ll bring the insurance up a month before.')}\n[[${refOf(run, 'a')}]]`,
    ['save_affair', { group: 'insurance', title: fi('Kotivakuutus', 'Home insurance'), due: '2027-03-01' }], ['save_person_fact', { person: 'Ella', name: fi('Kengänkoko', 'Shoe size'), value: '29' }]), ask))
  screen('ask-routine', 'A weekday routine to approve, without an AI', 'ReviewCard', then((app, store) => { const said = fi('Jääkaapin läpikäynti torstaisin kello kuusi', 'Go through the fridge on Thursdays at six'), { text, suggestion } = localAnswer(said, {}, store); talk(store, said, text, { suggestion }) }, ask))
  screen('ask-web', 'Finds from the web', 'WebCard SaveLinkButton', then((app, store) => finds(app, store), ask))
  screen('ask-review', 'A draft to approve', 'ReviewCard', then((app, store) => talk(store, fi('Mitä jouluun pitää tehdä?', 'What’s left for Christmas?'), fi('Tässä kaksi tehtävää.', 'Here are two tasks.'), { suggestion: plans(store) }), ask))
  screen('ask-saved', 'A draft approved', 'ReviewCard', then((app, store) => store.review(talk(store, fi('Mitä jouluun pitää tehdä?', 'What’s left for Christmas?'), fi('Tässä kaksi tehtävää.', 'Here are two tasks.'), { suggestion: plans(store) })), ask))
  screen('ask-suggestion', 'Editing a draft', 'ReviewCard', then(ask, (app, store) => sheet('suggestion', () => ({ line: talk(store, '?', '!', { suggestion: plans(store) }) }))(app, store)))
  screen('ask-partner', 'A question from the partner', 'ChatView', then((app, store) => talk(store, fi('Milloin konsertti alkaa?', 'When does the concert start?'), fi('Tänään klo 17.00 koulun salissa.', 'Today at 17:00 in the school hall.'), { by: 'Mikko' }), ask))
  screen('ask-working', 'Working on it', 'ChatView', then(withKey, (app, store) => store.board.messages.push(newLine('Anna', fi('Suunnittele mökkiviikonloppu', 'Plan the cottage weekend'))), ask, waiting('chat-tab', [L('Created note “%@”', fi('Mökkiviikonloppu', 'Cottage weekend'))])))
  screen('ask-failed', 'It didn’t work', 'ChatView', then(withKey, ask, (app, store) => { seed(app, 'chat-tab', { error: L('No connection to ChatGPT. Check your connection and try again.').replaceAll('ChatGPT', 'OpenAI') }); store.draft('general').text = fi('Mitä tänään on?', 'What’s on today?') }))
  screen('ask-deleted', 'Messages deleted, with Undo', 'ChatView', then(ask, (app, store) => { const line = talk(store, '?', '!'); app.draw(); const gone = store.exchange(line); store.board.messages = []; seed(app, 'chat-tab', { deleted: gone }) }))
  screen('ask-consent', 'Letting the AI manage the household', 'ChatView', then(withKey, (app, store) => { store.prefs.agreed = false; store.draft('general').text = fi('Mitä tänään on?', 'What’s on today?') }, ask, tapped('chat.send')))
  screen('ask-answers', 'Answers from', 'ChatView', then(withKey, (app, store) => { store.prefs.claude = true }, ask, tapped('chat.options'), tapped('menu.item', 0)))
  screen('chats', 'Chats', 'ChatsList', then((app, store) => { finds(app, store, { topic: 'shoes' }); talk(store, fi('Mitä puuttuu puurosta?', 'What do we need for porridge?'), fi('Riisi ja kaneli.', 'Rice and cinnamon.'), {}, { listID: noteOf(store, 0) }, 90); talk(store, fi('Mitä tänään on?', 'What’s on today?'), fi('Kaksi menoa ja yksi tehtävä.', 'Two events and one task.')) }, ask, app => seed(app, 'chat-tab', { browsing: true })))
  screen('chat-sheet', 'A chat over a note', 'ChatView', (app, store) => { store.tab = 'lists'; store.path = [{ name: 'list', id: noteOf(store, 1) }]; app.present('chat', { thread: { list: noteOf(store, 1) } }) })
  screen('peek', 'A task opened over the chat', 'RoutePage PeekPage LinksOnTop', then(records, ask, (app, store) => store.open({ kind: 'task', id: taskID(store) })))
})

group('Settings', () => {
  const page = name => app => { app.present('settings'); app.sheets.at(-1).path.push({ name }) }
  screen('settings', 'Household settings', 'SettingsView LocalClaudeRow', sheet('settings'))
  screen('settings-developer', 'With the developer rows on', 'LocalClaudeRow', (app, store) => { Object.assign(store.prefs, { claude: true, devnotes: true }); app.present('settings'); toEnd(app) })
  screen('history', 'History', 'HistoryView', (app, store) => { store.complete(store.board.tasks[0]); store.finished = null; store.board.lists[0].items[0].checked = true; store.record(); store.deleteTask(store.board.tasks[1].id); store.removedTask = null; store.record('Mikko'); page('history')(app) })
  screen('history-one', 'History of one task', 'HistoryView', (app, store) => { store.board.tasks[0].owner = 'Mikko'; store.record(); app.present('history', { title: L('History'), key: 'task' + taskID(store) }) })
  screen('history-empty', 'No history yet', 'HistoryView', page('history'))
  screen('settings-calendars', 'Calendars, from settings', 'CalendarPickerView', then((app, store) => Object.assign(store.prefs, { calendarAccess: 'granted', calendars: ['Family', 'Perhe'] }), page('calendars')))
  screen('chatgpt', 'Sign in with ChatGPT', 'ChatGPTConnectionView', sheet('connection'))
  screen('chatgpt-settings', 'ChatGPT, from settings', 'ChatGPTConnectionView', page('chatgpt'))
  screen('chatgpt-on', 'ChatGPT connected', 'ChatGPTConnectionView', (app, store) => { Object.assign(store.prefs, { account: 'connected', plan: true }); app.present('connection') })
  screen('key', 'Adding an OpenAI key', 'OpenAIKeyView', page('apikey'))
  screen('key-ask', 'Adding a key from Ask', 'OpenAIKeyView', sheet('key'))
  screen('key-saved', 'OpenAI key saved', 'OpenAIKeyView', then(withKey, page('apikey')))
  const notes = store => store.devNotes.push({ id: uid(), kind: 'Bug', text: 'The heading jumps when a task is ticked.', screen: 'Home', at: now() }, { id: uid(), kind: 'Idea', text: 'Show the weather next to the calendar.', screen: 'Home', at: now() })
  screen('devnotes', 'Feedback notes', 'DevNotesView DevNoteRow', (app, store) => { notes(store); page('devnotes')(app) })
  screen('devnotes-empty', 'No feedback notes', 'DevNotesView', page('devnotes'))
  screen('devnote', 'Writing a feedback note', 'DevNoteEditor', (app, store) => { store.prefs.devnotes = true; app.present('devnote', { screen: 'Home' }) })
})

group('Starting', () => {
  screen('welcome', 'Welcome', 'WelcomeView', (app, store) => { store.started = false })
  screen('welcome-names', 'Welcome, names filled in', 'WelcomeView PrimaryButton', (app, store) => { store.started = false; seed(app, 'welcome', { first: 'Anna', second: 'Mikko' }) })
  screen('joining', 'Joining a household', 'AppRoot', (app, store) => { store.joining = { status: L('Syncing with iCloud…'), working: true } })
  screen('join', 'An invitation opened', 'AppRoot', () => joinAlert())
  screen('load-error', 'The household couldn’t be opened', 'AppRoot', (app, store) => { store.loadError = L('Huushold couldn’t open the local household. Your stored data hasn’t been replaced. %@', fi('Tiedoston muoto on virheellinen.', 'The data isn’t in the correct format.')) })
})

group('Outside the app', () => {
  const special = name => app => { app.special = SPECIAL[name] }
  screen('widgets', 'Home Screen widgets', 'TodoView NoteView Panel PanelRow', special('widgets'))
  screen('widgets-planner', 'Tasks and calendar widget', 'PlannerView EventsPanel EventLine', special('widgetsPlanner'))
  screen('widgets-planner-empty', 'Tasks and calendar, no calendar or nothing to show', 'PlannerView EventsPanel', special('widgetsPlannerEmpty'))
  screen('widgets-large', 'Large, and nothing to show', 'TodoView Setup', special('widgetsLarge'))
  screen('lock', 'Lock Screen widgets', 'LockList', special('lock'))
  const notice = kind => (app, store) => { sampleGuides(store); samplePlan(store); app.local.notice = { kind, did: '' }; app.special = SPECIAL.notice }
  screen('notice', 'A reminder to clean', '', notice('routine'))
  screen('notice-refill', 'A reminder of something that runs out', '', notice('refill'))
  screen('notice-morning', 'The morning briefing arrives', '', notice('morning'))
})

group('Apple Watch', () => {
  const siri = phase => app => Object.assign(watchState(app), { page: 'say', phase, said: watchExample() })
  const entry = (state, more = {}) => ({ id: uid(), text: watchExample(), state, ...more })
  const shown = (...given) => app => { const e = entry(...given); Object.assign(watchState(app), { page: 'entry', entries: [e], shown: e.id }) }
  /// What the AI does with the example, made with its own tools.
  const sorted = (app, store) => {
    const run = new AgentRun(store), tomorrow = addDays(startOf(now()), 1)
    run.context('')
    run.perform('create_task', JSON.stringify({ title: fi('Varaa hammaslääkäri', 'Book the dentist'), due: stamp(at(tomorrow, 9)) }))
    run.perform('add_items', JSON.stringify({ list: run.ref('list', noteOf(store, 0)), items: [{ title: fi('Maito', 'Milk') }] }))
    return newLine('Huushold', fi('Lisäsin nämä.', 'I added these.'), { assistant: true, actions: run.log() })
  }
  const line = 'SaidView SaidCard SaidMark WatchButtonStyle', drawn = 'Drawn by watchOS (WatchShortcuts, AddToHuusholdIntent)'
  const question = () => ({ text: fi('Siirrä tapaaminen', 'Move the meeting'), reply: fi('Mille päivälle siirrän vasukeskustelun?', 'Which day should I move the daycare meeting to?') })
  planned('watch-siri', '1. Hold the crown and say “Add to Huushold”', siri('call'), drawn)
  planned('watch-ask', '2. Siri asks what to add', siri('ask'), drawn)
  planned('watch-heard', '3. You say anything', siri('heard'), drawn)
  watchScreen('watch-sending', '4. The iPhone asks the AI', 'SaidView', shown('sending'))
  watchScreen('watch-done', '5. Added, with Undo', 'SaidView ChangesCard WatchButtonStyle', (app, store) => shown('done', { line: sorted(app, store) })(app))
  watchScreen('watch-undone', 'Undone', 'SaidView ChangesCard', (app, store) => { const line = sorted(app, store); AgentRun.undo(store, line); shown('done', { line })(app) })
  watchScreen('watch-answer', 'It needs to know more', 'SaidView SayButton', app => shown('answer', question())(app))
  watchScreen('watch-later', 'The AI takes long', line, shown('working'))
  watchScreen('watch-away', 'The iPhone isn’t nearby', line, shown('away'))
  watchScreen('watch-review', 'No AI is connected', line, shown('review'))
  watchScreen('watch-consent', 'The AI isn’t allowed yet', line, shown('consent'))
  watchScreen('watch-locked', 'The iPhone hasn’t been unlocked', line, shown('locked'))
  watchScreen('watch-failed', 'The AI didn’t answer', line, shown('failed'))
  watchScreen('watch-setup', 'The iPhone has no household', line, shown('setup'))
  watchScreen('watch-home', 'The app, before anything is said', 'WatchHome SayButton WatchButtonStyle', app => { watchState(app).page = 'home' })
  watchScreen('watch-said', 'The app, with what was said', 'WatchHome SaidRow SaidMark', (app, store) => Object.assign(watchState(app), { page: 'home', entries: [entry('away', { text: fi('Osta lamppuja', 'Buy light bulbs') }), entry('done', { line: sorted(app, store) }), entry('answer', question()), entry('failed', { text: fi('Vie matot pesuun', 'Take the rugs to be washed') })] }))
})

group('Apple Watch, later (design only)', () => {
  const page = (name, more = {}) => app => Object.assign(watchState(app), { page: name, ...more })
  planned('watch', 'The watch face')
  planned('watch-today', 'Today, yours first', page('today'))
  planned('watch-today-later', 'Today, with Later open', (app, store) => { store.board.tasks.push(newTask(fi('Uusi passi', 'Renew the passport'), 'Anna', { due: addDays(startOf(now()), 9) }), newTask(fi('Vie kirjat takaisin', 'Return the books'), 'Mikko')); page('today', { more: true })(app); toEnd(app) })
  planned('watch-ticked', 'Ticked, and can be taken back', app => { page('today')(app); app.draw(); app.tap('watch.tick', 0) })
  planned('watch-waiting', 'Something said is waiting', page('today', { entries: [{ id: 'said', text: watchExample(), state: 'away' }] }))
  planned('watch-empty', 'Nothing left to do', then(emptyHousehold, page('today')))
  planned('watch-notes', 'Notes', page('notes'))
  planned('watch-groceries', 'Groceries', (app, store) => page('note', { note: noteOf(store, 0) })(app))
  planned('watch-stack', 'In the Smart Stack', page('stack'))
  planned('watch-alert', 'A reminder, with Mark as done', page('alert'))
})

group('Responsibilities and helping', () => {
  const as = (name, ...more) => then((app, store) => { sampleHelp(store, name) }, ...more)
  const duty = n => (app, store) => { store.tab = 'household'; store.path = [{ name: 'duties' }, { name: 'duty', id: store.board.duties[n].id }] }
  const party = (app, store) => { store.path = [{ name: 'task', id: store.board.tasks.find(t => t.steps.length === 4).id }] }
  const told = (app, store) => { store.board.duties[1].heavy = store.board.duties[2].heavy = true; store.board.weekNotes = [{ id: uid(), by: 'Anna', words: fi('Synttärit ovat kesken, enkä ehdi lukea koulun viestejä.', 'The party is half done, and I can’t keep up with the school messages.'), at: now() }] }
  const heavy = (app, store) => { store.board.routines.find(r => r.owner === 'Anna' && !doneToday(r)).heavy = now() }
  const quiet = (app, store) => { for (const t of store.board.tasks) t.help = 'own' }
  screen('help', 'Suggestions: where you could help', 'HelpSuggestions HelpDoneRow HelpCard HelpCardText TakeHelp', as('Mikko', scrolled))
  screen('help-part', 'Taking a part', 'TakeHelp', as('Mikko', party, tapped('help.take')))
  screen('help-taken', 'Taken, with Undo', 'HelpDoneRow', as('Mikko', tapped('help.take', 1), scrolled))
  screen('help-none', 'Nothing needs a hand', 'AheadSection', as('Mikko', quiet, scrolled))
  screen('help-routine', 'A routine that’s heavy', 'HeavyRoutineCard', as('Mikko', quiet, heavy, scrolled))
  screen('help-helping', 'Home: what the other one took', 'HelpTaken', as('Anna', (app, store) => { const [, , faucet, boots] = store.board.tasks; for (const t of [faucet, boots]) Object.assign(t, { owner: 'Mikko', helping: 'Anna' }); Object.assign(store.board.routines.find(r => r.owner === 'Anna' && !doneToday(r)), { owner: 'Mikko', helping: 'Anna' }) }))
  screen('household-together', 'Household: what’s done together', 'HouseholdView', as('Mikko', go('household'), scrolled))
  screen('duties', 'Responsibilities', 'DutiesView', as('Mikko', told, go('household', { name: 'duties' })))
  screen('duties-empty', 'No responsibilities yet', 'DutiesView', as('Mikko', (app, store) => { store.board.duties = [] }, go('household', { name: 'duties' })))
  screen('duty', 'The other one’s responsibility', 'DutyView', as('Mikko', duty(4)))
  screen('duty-taken', 'Something that helps, taken', 'DutyView HelpDoneRow', as('Mikko', duty(1), tapped('duty.piece')))
  screen('duty-own', 'Your own responsibility', 'DutyView', as('Anna', duty(2)))
  screen('duty-task', 'Writing a task into it', 'DutyView NewTaskField', as('Anna', duty(2), tapped('duty.newtask')))
  screen('duty-new', 'New responsibility', 'DutyEditor', as('Anna', sheet('duty')))
  screen('duty-edit', 'Editing a responsibility', 'DutyEditor', as('Anna', sheet('duty', store => ({ id: store.board.duties[0].id })), scrolled))
  screen('duty-deleted', 'A responsibility that was deleted', 'DutyView', go('household', { name: 'duty', id: 'gone' }))
  screen('task-help', 'A task to help with', 'TaskHelp', as('Mikko', party))
  screen('task-help-own', 'Your task, and what the other one sees', 'TaskHelp', as('Anna', party))
  screen('task-help-doing', 'A task in progress', 'TaskHelp', as('Mikko', (app, store) => { store.path = [{ name: 'task', id: store.board.tasks.find(t => t.owner === 'Mikko' && t.doing).id }] }))
  screen('week-help', 'Weekly: saying what’s heavy', 'WeekHelpView', as('Anna', sheet('helpweek')))
  screen('week-help-answer', 'Weekly: what the other one said', 'WeekHelpView', as('Mikko', told, heavy, sheet('helpweek')))
})

/// More of them than in the sample household, some ending soon.
function sampleHomefile(store) {
  const ahead = n => dayText(addDays(now(), n)), mutual = L('Insurance company')
  store.board.affairs = []
  for (const x of [
    newAffair('insurance', L('Home insurance'), 'Mikko', { company: mutual, price: 264, yearly: true, due: ahead(41) }),
    newAffair('insurance', fi('Autovakuutus', 'Car insurance'), 'Mikko', { company: mutual, price: 612, yearly: true, due: ahead(152) }),
    newAffair('insurance', fi('Ellan tapaturmavakuutus', 'Ella’s accident insurance'), 'Anna', { company: fi('Toinen yhtiö', 'Another company'), price: 96, yearly: true, due: ahead(210) }),
    newAffair('bill', L('Electricity'), 'Mikko', { company: L('Electricity company'), price: 74.5, auto: true }),
    newAffair('bill', fi('Vesi', 'Water'), 'Anna', { company: fi('Taloyhtiö', 'Housing company'), price: 48 }),
    newAffair('bill', fi('Iltapäiväkerho', 'After-school club'), 'Anna', { company: fi('Kaupunki', 'City'), price: 120, auto: true }),
    newAffair('contract', L('Home internet'), 'Mikko', { company: L('Operator'), price: 30, due: ahead(18), auto: true, notes: fi('Määräaikainen hinta päättyy. Kysy uusi tarjous.', 'The fixed price ends, so ask for a new offer.') }),
    newAffair('contract', fi('Suoratoisto', 'Streaming'), 'Anna', { price: 14, auto: true }),
  ]) saveAffair(store, x)
  store.board.people.push(newPerson('Mikko', [[L('Passport expires'), fmt(addDays(now(), 84), 'digits')]]))
}
group('The home’s details', () => {
  const at = part => then((app, store) => sampleHomefile(store), go('household', { name: 'homefile' }), app => seed(app, 'homefile', { part })), as = (...steps) => then(at('money'), ...steps)
  const read = (app, store) => ({ affair: findAffair(samplePaper(), store.me), problem: null })
  screen('homefile', 'Insurance, bills and contracts', 'HomeDetailsView AffairsPart EndingAffairRow', as())
  screen('homefile-all', 'The rest of the list', 'AffairsPart DetailsPermission', as(scrolled))
  screen('homefile-task', 'A task made of one that ends soon', 'EndingAffairRow', as(tapped('homefile.task')))
  screen('homefile-ai', 'The AI may use these', 'DetailsPermission', as((app, store) => { store.board.setup = { detailsToAI: true } }, scrolled))
  screen('homefile-empty', 'Nothing saved yet', 'AffairsPart', then(emptyHousehold, go('household', { name: 'homefile' })))
  screen('homefile-edit', 'An insurance', 'AffairEditor DetailsSheetPage', as((app, store) => app.present('affair', { id: store.board.affairs[0].id })))
  screen('homefile-new', 'Adding a bill', 'AffairEditor', as(sheet('affair', () => ({ group: 'bill' }))))
  screen('homefile-price', 'A price that isn’t one', 'AffairEditor', as(sheet('affair', () => ({ group: 'bill' })), app => { app.draw(); app.type('affair.title', L('Electricity')); app.type('affair.price', fi('noin 70', 'about 70')) }))
  screen('homefile-scan', 'From a photo', 'AffairScan PaperSketch', as(sheet('scan')))
  screen('homefile-scan-ai', 'From a photo, with the AI', 'AffairScan', then(withKey, as(sheet('scan'))))
  screen('homefile-consent', 'Letting the AI read the paper', 'AffairScan', then(withKey, (app, store) => { store.prefs.agreed = false }, as(sheet('scan'), tapped('scan.photo'))))
  screen('homefile-reading', 'Reading the photo', 'AffairScan', as(sheet('scan', undefined, { stage: 'reading' })))
  screen('homefile-check', 'Checking what was read', 'AffairEditor PaperNote', as((app, store) => app.present('affair', { read: read(app, store) })))
  screen('homefile-check-local', 'Read on the iPhone when the AI didn’t answer', 'PaperNote', as((app, store) => app.present('affair', { read: { ...read(app, store), problem: L('%@ This was read on your iPhone instead.', L('No connection to ChatGPT. Check your connection and try again.')) } })))
  screen('homefile-unclear', 'The photo can’t be read', 'AffairScan', as(sheet('scan', undefined, { stage: 'failed' })))
  screen('homefile-people', 'The family', 'PeoplePart PersonFacts FactRow', at('people'))
  screen('homefile-people-empty', 'Nobody added yet', 'PeoplePart', then(at('people'), (app, store) => { store.board.people = [] }))
  screen('homefile-person', 'Adding a person', 'PersonAdder', then(at('people'), sheet('person')))
  screen('homefile-fact', 'Adding a detail', 'FactAdder', then(at('people'), sheet('fact', store => ({ id: store.board.people[0].id }))))
})

group('Cleaning', () => {
  const planned = (app, store) => { sampleGuides(store); samplePlan(store) }, page = go('household', { name: 'plan' })
  const clean = (title, values) => (app, store) => { store.tab = 'household'; app.present('clean', { id: store.board.routines.find(r => r.title === title()).id }); if (values) seed(app, app.sheets.at(-1).id, values(store)) }
  const bath = () => L('Clean the bathroom'), edit = find => (app, store) => { page(app, store); app.present('routine', { id: store.board.routines.find(find).id }) }
  screen('plan', 'The cleaning plan by day', 'CleaningPlanView', then(planned, page))
  screen('plan-rooms', 'The cleaning plan by room', 'CleaningPlanView', then(planned, page, app => seed(app, 'plan', { by: 'rooms' })))
  screen('plan-ready', 'Adding something ready-made', 'CleaningPlanView', then(page, app => seed(app, 'plan', { offering: true }), scrolled))
  screen('plan-empty', 'No plan yet', 'CleaningPlanView', then(emptyHousehold, page))
  screen('rhythm', 'A routine on a weekday, with a reminder', 'RoutineEditor RhythmFields WeekdayRow', then(planned, edit(r => r.days.length === 1)))
  screen('rhythm-every', 'Something that runs out', 'RoutineEditor RhythmFields', then(planned, edit(r => r.refill)))
  screen('clean', 'The bathroom: what to take and how', 'RoutineGuideView', then(planned, clean(bath)))
  screen('clean-quick', 'Only five minutes, some done', 'RoutineGuideView', then(planned, clean(bath, store => ({ quick: true, done: store.board.routines[0].guide.steps.slice(0, 2).map(x => x.id) }))))
  screen('clean-end', 'Safety, a child’s part and own notes', 'RoutineGuideView NeverMix OwnNotes', then(planned, (app, store) => { store.board.routines[0].guide.own = fi('Liinat ovat pesukoneen päällä.', 'The cloths are on top of the washing machine.') }, clean(bath), scrolled))
  screen('clean-round', 'The little things of every day', 'RoutineGuideView', then(planned, page, (app, store) => app.present('clean', { id: store.board.routines.find(isDaily).id })))
  screen('clean-none', 'A routine without instructions', 'RoutineGuideView', clean(() => L('Clean the shower')))
  screen('clean-write', 'Writing the instructions', 'GuideEditor', then(planned, clean(bath), (app, store) => app.present('guide', { id: store.board.routines[0].id })))
  screen('clean-write-new', 'Writing them from nothing', 'GuideEditor', then(clean(() => L('Clean the shower')), (app, store) => app.present('guide', { id: store.board.routines.find(r => r.title === L('Clean the shower')).id })))
  screen('canuse', 'Dish soap: where it can be used', 'CleanersView NeverMix', then(go('household'), sheet('canuse')))
  screen('canuse-acid', 'An acidic cleaner: not on marble', 'CleanersView', then(go('household'), sheet('canuse', () => ({}), { product: 'acid' })))
})

group('The home’s AI', () => {
  const as = (more, ...steps) => then((app, store) => { withKey(app, store); sampleBrain(store, { spare: true, ...more }) }, go('household', { name: 'homeai' }), ...steps), none = { paired: false, spare: false }
  screen('homeai', 'Claude answers from home', 'HomeAIView', as({}))
  screen('homeai-none', 'No computer yet', 'HomeAIView', (app, store) => go('household', { name: 'homeai' })(app, store))
  screen('homeai-looking', 'Looking for the computer', 'HomeAIView', as({ reach: null }))
  screen('homeai-asleep', 'The computer is asleep: OpenAI', 'HomeAIView', as({ reach: 'silent' }))
  screen('homeai-away', 'Not on the home’s Wi-Fi', 'HomeAIView', as({ reach: 'away' }))
  screen('homeai-alone', 'Neither: this iPhone alone', 'HomeAIView', as({ reach: 'silent', spare: false }))
  screen('homeai-no-key', 'The spare without a key', 'HomeAIView', as({ reach: 'silent', exampleKey: null }))
  screen('homeai-again', 'The computer has a new code', 'HomeAIView', as({ reach: 'refused' }))
  screen('homeai-chosen', 'This iPhone answers another way', 'HomeAIView', as({ home: false }))
  screen('homeai-unpair', 'Unpairing', 'HomeAIView', as({}, tapped('homeai.unpair')))
  screen('homeai-pair', 'Pairing: the code', 'PairSheet', as(none, sheet('pair')))
  screen('homeai-trying', 'Pairing: looking for the computer', 'PairSheet', as(none, sheet('pair', undefined, { trying: true })))
  screen('homeai-failed', 'Pairing: no answer', 'PairSheet', as(none, app => sheet('pair', undefined, { problem: L('Can’t reach the computer. Check that this iPhone is on the same Wi-Fi, and that Huushold may use the local network in iOS Settings.') })(app)))
  screen('homeai-found', 'Pairing: with the whole home', 'PairSheet', as(none, app => sheet('pair', undefined, { found: sampleBridge() })(app)))
  screen('homeai-allow', 'Asking before OpenAI', 'SpareSheet', as({ reach: 'silent', spare: false }, sheet('spare')))
  screen('homeai-answer', 'An answer says who gave it', 'ChatView', as({ reach: 'silent' }, (app, store) => talk(store, L('What’s on tomorrow?'), fi('Ellalla on kirjastopäivä klo 9.00. Pakkaa kirjaston kirjat jo illalla.', 'Ella has library day at 9:00. Pack the library books tonight.'), { via: homeAnswer({ paired: true, usesHome: true, reach: 'silent', spare: true }).via }), (app, store) => { store.path = []; store.tab = 'ask' }))
  screen('homeai-consent', 'Letting Claude manage the household', 'ChatView', as({}, (app, store) => { store.path = []; store.tab = 'ask'; store.draft('general').text = L('What’s on tomorrow?') }, tapped('chat.send')))
})

group('Messages together', () => {
  const as = (me, ...steps) => then((app, store) => { sampleMessagesFor(store); store.viewer = me }, ...steps), list = go('household', { name: 'messages' })
  const message = (n, more) => (app, store) => { const m = Object.assign(store.board.letters[n], more); store.tab = 'household'; store.path = [{ name: 'messages' }, { name: 'message', id: m.id }] }
  const write = (app, store) => { store.tab = 'household'; store.path = [{ name: 'messages' }]; app.run(() => startMessage(store, {})) }
  const written = { look: null, old: [{ id: uid(), text: fi('Hei!\n\nTiistai käy.', 'Hi!\n\nTuesday is fine.'), who: 'Mikko', at: minutesAgo(50) }] }
  screen('messages', 'Messages', 'LettersView', as('Mikko', list))
  screen('messages-empty', 'No messages yet', 'LettersView', as('Mikko', (app, store) => { store.board.letters = [] }, list))
  screen('message-new', 'A new message', 'LetterView LetterPage', as('Anna', write))
  screen('message-ideas', 'Gathering what to say', 'LetterView LetterPage', as('Mikko', message(1)))
  screen('message', 'The other one asks you to look', 'LetterView LetterPage', as('Mikko', message(0)))
  screen('message-edit', 'Editing the same text', 'LetterView LetterPage', as('Mikko', message(0, written)))
  screen('message-good', 'The other one says it’s good', 'LetterView LetterPage', as('Anna', message(0, { look: null, ok: 'Mikko' })))
  screen('message-consent', 'Asking before the AI writes', 'LetterView LetterPage', as('Mikko', withKey, (app, store) => { store.prefs.agreed = false }, message(1), tapped('message.write')))
  screen('message-writing', 'The AI is writing', 'LetterView LetterPage', as('Mikko', withKey, message(0, written), (app, store) => seed(app, 'message' + store.board.letters[0].id, { writing: true })))
  screen('message-failed', 'The AI couldn’t write', 'LetterView LetterPage', as('Mikko', withKey, message(1), (app, store) => seed(app, 'message' + store.board.letters[1].id, { problem: new ChatFailure('offline', AI.route(store)).message })))
  screen('message-send', 'Choosing where to send it', 'LetterView LetterPage', as('Mikko', message(0, written), tapped('message.send')))
  screen('message-asked', 'Back from sending', 'LetterView LetterPage', as('Mikko', message(0, written), tapped('message.send'), app => app.tap('menu.item')))
  screen('message-sent', 'Sent, waiting for a reply', 'LetterView LetterPage', as('Mikko', message(2)))
  screen('message-home', 'Home: the other one asks you to look', 'LetterAsks', as('Mikko', go('home')))
  screen('message-task', 'From a task', 'TaskLetterButton', (app, store) => { const task = store.board.tasks[0]; store.board.duties = [{ id: uid(), title: fi('Koulu ja päiväkoti', 'School and daycare'), icon: 'backpack', owner: 'Anna' }]; task.duty = store.board.duties[0].id; store.path = [{ name: 'task', id: task.id }] })
})

group('Laundry', () => {
  const as = (me, more, ...steps) => then((app, store) => { store.viewer = me; sampleLaundry(store, more) }, ...steps), page = go('household', { name: 'laundry' }), SWIFT = 'LaundryView LaundryPage LaundryStatus'
  const washed = { ready: minutesAgo(10) }, drying = { stage: 'drying', hung: minutesAgo(180) }, dry = { stage: 'drying', hung: minutesAgo(1500) }, take = (id, name) => app => takeStep(app.store, id, name)
  screen('laundry-first', 'Who looks after it?', 'LaundryView LaundryStart', as('Anna', {}, (app, store) => { store.board.laundry = null }, page))
  screen('laundry', 'For the one who helps', SWIFT, as('Mikko', {}, page))
  screen('laundry-owner', 'For the one who looks after it', SWIFT, as('Anna', {}, take('hang', 'Mikko'), page))
  screen('laundry-empty', 'Nothing in the machine', SWIFT, as('Anna', { stage: 'none', ready: null }, page))
  screen('laundry-washed', 'The machine is done', SWIFT + ' LaundryHung LaundryAway', as('Anna', washed, page))
  screen('laundry-drying', 'Drying', SWIFT, as('Anna', drying, page))
  screen('laundry-dry', 'Dry, for the one who helps', SWIFT, as('Mikko', dry, page))
  screen('laundry-home', 'On the helper’s Home', 'LaundryHome', as('Mikko', {}))
  screen('laundry-mine', 'On the helper’s Home, when it’s time to hang', 'LaundryHome LaundryHung', as('Mikko', washed, take('hang', 'Mikko')))
  screen('laundry-fold', 'On the helper’s Home, when it’s dry', 'LaundryHome', as('Mikko', dry))
  screen('laundry-taken', 'On the owner’s Home, when help is coming', 'LaundryHome', as('Anna', {}, take('hang', 'Mikko')))
  screen('laundry-notice', 'The reminder to help', '', as('Mikko', {}, app => { app.local.notice = { kind: 'laundry', did: '' }; app.special = SPECIAL.notice }))
})

group('The home’s display', () => {
  // The start of the week got done too, but not yet today.
  const week = (app, store) => { const [, photos] = store.board.tasks, [, , counters, vacuum] = store.board.routines; photos.completed = at(addDays(now(), -3), 19); counters.lastDone = at(addDays(now(), -1), 20); vacuum.lastDone = at(addDays(now(), -3), 18) }
  const as = (more, ...steps) => then((app, store) => { sampleHelp(store, 'Mikko'); sampleKitchen(store, more); week(app, store) }, ...steps)
  const on = (state, ...steps) => as({}, (app, store) => { store.isDisplay = true; openKitchen(app); app.draw(); Object.assign(app.local.display, state) }, ...steps)
  screen('display', 'In the kitchen, by day', 'DisplayView DisplayHouse', on({}))
  screen('display-who', 'Ticked: who did it?', 'DisplayView', on({ asking: true }))
  screen('display-done', 'Done, and today’s window lights', 'DisplayView DisplayHouse', on({}, (app, store) => kitchenTick(store, displayRoutine(store.board), 'Mikko')))
  screen('display-how', 'With what and how', 'DisplayView', on({ how: true }, (app, store) => { displayRoutine(store.board).guide = { take: [], kid: '', own: '', steps: [{ id: uid(), title: fi('Lakanat koneeseen', 'Sheets in the wash'), how: fi('60 astetta', '60 degrees'), quick: true }, { id: uid(), title: fi('Puhtaat tilalle', 'Clean ones on'), how: fi('Kaapin ylähyllyltä', 'From the top shelf'), quick: true }] } }))
  screen('display-evening', 'In the evening: ready for tomorrow', 'DisplayView', on({ at: at(now(), 19, 30) }))
  screen('display-night', 'At night', 'DisplayView', on({ at: at(now(), 23, 30) }))
  screen('display-offline', 'Without a connection', 'DisplayView', on({ old: at(now(), 8, 12) }))
  screen('display-empty', 'Nothing today', 'DisplayView', then(emptyHousehold, (app, store) => { store.isDisplay = true; store.demo = true; store.addedEvents = []; changeDisplay(store, { stage: 'on' }); openKitchen(app); app.draw(); app.local.display.at = at(addDays(now(), 1), 10) }))
  screen('display-calendar', 'No calendar chosen on it', 'DisplayView', on({}, (app, store) => { store.demo = false; store.addedEvents = [] }))
  screen('display-preview', 'Looking at it from your own phone', 'DisplayView FullScreenPage', as({}, app => openKitchen(app)))
  screen('display-phone', 'Behind a long press on the clock', 'DisplayPhoneView', on({}, sheet('displayphone')))
  screen('display-stop', 'Not the display any more', 'DisplayPhoneView', on({}, sheet('displayphone'), tapped('display.stop')))
  screen('display-removed', 'Removed on another phone', 'DisplayRemoved', on({}, (app, store) => changeDisplay(store, null)))
  screen('display-invitation', 'An invitation to a home with both adults', 'AppRoot', () => joinAlert(true))
  screen('display-join', 'On the old phone: the invitation', 'DisplayJoinView', as({ stage: 'invited' }, app => { app.special = SPECIAL.displayjoin }))
  screen('members', 'Who’s in this home', 'MembersView DisplayMark', as({}, go('household', { name: 'members' })))
  screen('members-none', 'No display yet', 'MembersView', as({ stage: 'none' }, go('household', { name: 'members' })))
  screen('members-invited', 'Display invited', 'MembersView', as({ stage: 'invited' }, go('household', { name: 'members' })))
  screen('display-add', 'Adding a display', 'DisplayAddView', as({ stage: 'none' }, (app, store) => { store.viewer = 'Anna' }, go('household', { name: 'members' }), sheet('displayadd')))
  screen('display-add-partner', 'Adding, on the partner’s phone', 'DisplayAddView', as({ stage: 'none' }, go('household', { name: 'members' }), sheet('displayadd')))
  screen('display-settings', 'What the display shows', 'DisplaySettingsView', as({}, go('household', { name: 'members' }, { name: 'display' })))
})

group('The week as a house', () => {
  const week = (...more) => then((app, store) => sampleRecap(store), ...more), few = (count, ...more) => then((app, store) => sampleRecap(store, count), ...more)
  const page = (n, more) => app => { openRecap(app); Object.assign(app.local.recap, { page: n }, more) }
  const other = L('Skating together after daycare')
  screen('recap-home', 'Home after a week', 'WeekHome WeekHouse WeekWindow WeekHouseWalls', week())
  screen('recap-home-one', 'Home after a week with one day', 'WeekHome', few(1))
  screen('recap-home-none', 'Home after a week with nothing done', '', few(0))
  screen('recap-house', 'The week’s windows', 'WeekView FullScreenPage WeekPages WeekHousePage WeekWords NightClose', week(page(0)))
  screen('recap-day', 'One day, tapped', 'WeekHousePage WeekDoers', week(page(0, { day: 0 })))
  screen('recap-free', 'A day off, tapped', 'WeekHousePage', week(page(0, { day: 4 })))
  screen('recap-one', 'A week with one day', 'WeekHousePage', few(1, page(0)))
  screen('recap-three', 'A week with three days', 'WeekHousePage', few(3, page(0)))
  screen('recap-dust', 'What cleaning did', 'WeekDustPage WeekBunny', week(page(1)))
  screen('recap-one-dust', 'What one cleaning did', 'WeekDustPage WeekBunny', few(1, page(1)))
  screen('recap-forget', 'Off your minds, with thanks', 'WeekGonePage', week(page(2), tapped('recap.thank')))
  screen('recap-moment', 'Choosing a moment', 'WeekMomentPage', week(page(3), tapped('recap.moment')))
  screen('recap-own', 'A moment in their own words', 'WeekMomentPage', week(page(3, { moment: other })))
  screen('recap-card', 'The week’s card', 'WeekCardPage WeekCard', week(page(4, { moment: fi('Leffailta kotona', 'A film night at home') })))
  screen('recap-kept', 'A week of which only the lights were kept', 'WeekView', then((app, store) => openRecap(app, addDays(mondayOf(now()), -21)), app => { app.local.recap.day = 2 }))
  screen('weeks', 'Earlier weeks', 'WeeksView WeekTile', week(go('household', { name: 'weeks' })))
  screen('weeks-empty', 'No weeks yet', 'WeeksView', then(emptyHousehold, go('household', { name: 'weeks' })))
})

group('The morning and evening briefing', () => {
  screen('brief-home', 'Home: both briefings', 'BriefingHome')
  screen('brief', 'The morning briefing', 'BriefingView BriefingRow', then((app, store) => sampleBriefs(store), app => openBrief(app, 'morning')))
  screen('brief-playing', 'The morning briefing, being read aloud', 'BriefingView BriefingRow', then((app, store) => sampleBriefs(store), app => { openBrief(app, 'morning'); Object.assign(app.local.brief, { playing: true, line: 1 }) }))
  screen('brief-evening', 'The evening briefing', 'BriefingView BriefingRow', then((app, store) => sampleBriefs(store), app => openBrief(app, 'evening')))
  screen('brief-off', 'A briefing that doesn’t come by itself yet', 'BriefingView', app => openBrief(app, 'evening'))
  screen('brief-calm', 'Nothing waiting', 'BriefingView', then(emptyHousehold, app => openBrief(app, 'morning')))
  screen('brief-settings', 'When the briefings come', 'BriefingSettings BriefingTime', then((app, store) => sampleBriefs(store), sheet('briefset')))
  screen('brief-settings-off', 'The briefings with reminders off', 'BriefingSettings BriefingTime', then((app, store) => { store.prefs.reminders = false }, sheet('settings'), app => app.push('briefset')))
})

// Not in the app yet. See views-draft.js.
group('Draft: everything in sight', () => {
  const as = (name, ...more) => then((app, store) => { sampleHelp(store, name); sampleRecap(store) }, ...more)
  draft('now-home', 'Home: what both are doing', as('Mikko'))
  draft('now-all', 'Everything open', as('Mikko', go('home', { name: 'open' })))
  draft('now-partner', 'Everything open, the other one’s', as('Mikko', go('home', { name: 'open' }), app => seed(app, 'open', { who: 'Anna' })))
  draft('now-task', 'A task in progress', as('Mikko', (app, store) => { store.path = [{ name: 'task', id: store.board.tasks.find(t => t.owner === 'Mikko' && t.doing).id }] }))
})

group('Draft: every idea, to choose from', () => {
  const as = (...steps) => then((app, store) => { sampleHelp(store, 'Mikko'); sampleBriefs(store); store.path = [{ name: 'ideas' }] }, ...steps)
  draft('ideas', 'Every idea', as())
  draft('ideas-some', 'Some chosen', as(app => { if (app.frame) app.local.ideas = { ids: ['open', 'photo'] } }))
  draft('ideas-chosen', 'The choices as text', as(sheet('chosen')))
})

/// What the Draft button opens: the list of every idea, with a way to each.
const DRAFT = 'draft-ideas'

/// Brings what is at the end of a page into view.
function toEnd(app) { app.draw(); app.drawnEnd = true }
function scrolled(app) { toEnd(app) }

/// SwiftUI views that are parts of others, and what draws them here.
const PARTS = {
  InitialDisc: 'avatar', Tick: 'tickMark', CapsuleActionStyle: 'primary', LittleButton: 'little', SectionLinkLabel: 'heading', LinkHeading: 'linkHeading', RowText: 'rowText',
}
/// Swift types that show nothing of their own.
const NOT_SCREENS = ['HuusholdWidgets', 'TodoWidget', 'PlannerWidget', 'NoteWidget', 'NoteWidgetIntent']

/// Puts an app into a screen.
function show(app, { set, watch }) {
  app.reset()
  app.el.classList.toggle('watch', !!watch)
  app.drawnEnd = false
  app.run(() => { app.draw(); set(app, app.store) })
  if (app.drawnEnd) { app.scrollEnd = false; for (const s of app.el.querySelectorAll('.scroll')) s.scrollTop = s.scrollHeight }
}
