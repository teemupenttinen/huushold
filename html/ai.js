// The connected AI: Ask/AgentClient, Agent, AskRunner, WebSearch, AheadWriter, LocalClaude, HomeClaude and Identity/OpenAIKey.
// Instructions and tools come from prompts.js, which Tools/html-strings.mjs makes from the Swift sources.
'use strict'

const pad2 = n => String(n).padStart(2, '0')
const stamp = date => `${dayText(date)} ${pad2(date.getHours())}:${pad2(date.getMinutes())}`
const english = (date, options) => date.toLocaleDateString('en-US', options)
const fill = (text, values = {}) => text.replace(/\{\{(.+?)\}\}/g, (all, name) => { if (!(name in values)) throw new Error('No value for ' + name); return values[name] })
const LANGUAGE = () => LANG === 'fi' ? 'Finnish' : 'English'

/// A failure in the app's own words.
class ChatFailure extends Error {
  constructor(kind, route) {
    const key = { unauthorised: 'OpenAI didn’t accept your API key. Check it in household settings.', noModel: 'Your key can’t use this model. Pick another in household settings.', restricted: 'Your API key isn’t allowed to make this request. Check its permissions.', limit: 'Your OpenAI credit, budget or rate limit was reached. You can still ask on this iPhone.' }
    const plan = { incomplete: 'The reply was interrupted. No changes were made.', invalidResponse: 'ChatGPT couldn’t answer this request.', tooLong: 'This request is too long for ChatGPT. Try a shorter question or less context.', unavailable: 'ChatGPT is having trouble right now. Try again in a moment.', offline: 'No connection to ChatGPT. Check your connection and try again.' }
    super(route?.local ? kind === 'offline' ? L('Can’t reach Claude at %@. Start the bridge on your Mac with python3 Tools/claude-bridge.py.', route.base) : ['unavailable', 'invalidResponse'].includes(kind) ? L('Claude on your Mac couldn’t answer. The bridge’s Terminal window shows why.') : L(plan[kind] ?? plan.unavailable).replaceAll('ChatGPT', 'Claude') : key[kind] ? L(key[kind]) : L(plan[kind]).replaceAll('ChatGPT', 'OpenAI'))
  }
}

const OPENAI = 'https://api.openai.com/v1'
const AI = {
  suggested: PROMPTS.model,
  bridge: null,
  /// Typed in the page. It stays in this tab and goes only to api.openai.com.
  key: (() => { let saved = {}; try { saved = JSON.parse(sessionStorage.getItem('huushold.key') ?? '{}') } catch { /* not allowed */ } return { value: '', models: [], model: PROMPTS.model, busy: false, message: null, ...saved } })(),
  keep() { const { value, models, model } = this.key; try { value ? sessionStorage.setItem('huushold.key', JSON.stringify({ value, models, model })) : sessionStorage.removeItem('huushold.key') } catch { /* not allowed */ } },
  /// Stills on the canvas never show the real key. Some screens show an example of one, which can't be used.
  keyOf(store) { const { app, prefs } = store; return (app.frame || !this.key.value) && prefs.exampleKey ? prefs.exampleKey : app.frame ? { value: '', models: [], model: this.suggested, busy: false, message: null } : this.key },
  get address() { return (location.protocol.startsWith('http') ? location.origin : 'http://127.0.0.1:8787') + '/v1' },

  /// Whether questions go to the computer paired with the home first. The page can't reach a real one, so the bridge or the mock AI answers for it.
  atHome(store) { const { source, claude, home } = store.prefs; return !!store.board.setup?.bridge && home && !(source === 'claude' && claude) },
  /// 'home', 'spare', 'mock', 'key', 'claude' or null, as chosen under Answers from.
  remote(store) { if (this.atHome(store)) return store.reach === 'awake' ? 'home' : store.prefs.spare && this.keyOf(store).value ? 'spare' : null; const { source, claude } = store.prefs; return source === 'mock' ? 'mock' : source === 'claude' && claude ? 'claude' : source === 'key' && this.keyOf(store).value ? 'key' : null },
  /// For the rest of the app a key counts even when questions are answered on this iPhone.
  route(store) {
    const key = this.keyOf(store), now = this.remote(store)
    if (now === 'home') return { ...(this.bridge ? { local: true, model: 'claude', base: this.address, token: 'local' } : { mock: true, store, model: 'mock' }), atHome: true, via: L('Claude at home'), suggested: L('Suggested by Claude at home') }
    if (now === 'spare') return { via: homeAnswer({ paired: true, usesHome: true, reach: store.reach, spare: true }).via, suggested: L('Suggested by OpenAI'), model: key.model, base: OPENAI, token: key.value, example: key === store.prefs.exampleKey }
    if (this.atHome(store)) return null
    if (this.remote(store) === 'mock') return { mock: true, store, via: LANG === 'fi' ? 'Esimerkkitekoäly' : 'Mock AI', model: 'mock' }
    if (this.remote(store) === 'claude') return { local: true, via: L('Via Claude on your Mac'), model: 'claude', base: this.address, token: 'local' }
    return key.value ? { via: L('Via your OpenAI key · %@', key.model), model: key.model, base: OPENAI, token: key.value, example: key === store.prefs.exampleKey } : null
  },
  service(store) { return this.atHome(store) || this.route(store)?.local ? 'Claude' : 'OpenAI' },
  /// Claude at home and OpenAI are each allowed by themselves.
  agreed(store) { return this.atHome(store) ? store.prefs.homeAgreed : store.prefs.agreed },
  agree(store) { store.prefs[this.atHome(store) ? 'homeAgreed' : 'agreed'] = true },
  /// The same for daily suggestions. Null at home when not asked yet.
  tailored(store) { return !!(this.atHome(store) ? store.prefs.homeAhead : store.prefs.tailored) },
  tailor(store, on) { store.prefs[this.atHome(store) ? 'homeAhead' : 'tailored'] = on },

  async checkBridge(app) {
    if (PUBLISHED) { this.bridge = false; return false }
    this.bridge = null
    app?.update()
    try { this.bridge = location.protocol.startsWith('http') && (await (await fetch(this.address + '/models', { signal: AbortSignal.timeout(3000) })).json()).object === 'list' } catch { this.bridge = false }
    app?.update()
    return this.bridge
  },
  async saveKey(app, typed) {
    const { key } = this, value = typed.trim()
    if (PUBLISHED) { key.message = 'This published copy can’t connect to OpenAI. Don’t type a real key here.'; app.update(); return }
    if (!value.startsWith('sk-') || value.length <= 20 || /\s/.test(value)) { key.message = L('That doesn’t look like an OpenAI API key. It starts with “sk-”.'); app.update(); return }
    Object.assign(key, { busy: true, message: null })
    app.update()
    try {
      const response = await fetch(OPENAI + '/models', { headers: { Authorization: 'Bearer ' + value }, signal: AbortSignal.timeout(20000) }).catch(() => { throw new ChatFailure('offline') })
      if (!response.ok) throw new ChatFailure(response.status === 401 ? 'unauthorised' : response.status === 403 ? 'restricted' : 'unavailable')
      const excluded = /audio|realtime|tts|transcribe|whisper|image|dall-e|embedding|moderation|search|instruct|codex|computer-use|deep-research|sora|babbage|davinci|^gpt-3/, dated = id => /-\d{4}-\d\d-\d\d$/.test(id)
      key.models = [...new Set((await response.json()).data.map(m => m.id))].filter(id => /^(?:gpt-|chatgpt-|o\d)/.test(id) && !excluded.test(id)).sort((a, b) => dated(a) - dated(b) || b.localeCompare(a, 'en', { numeric: true }))
      if (key.models.length && !key.models.includes(key.model)) key.model = key.models.includes(this.suggested) ? this.suggested : key.models.find(m => m.includes('mini') && !dated(m)) ?? key.models[0]
      key.value = value
      app.store.prefs.source = 'key'
    } catch (error) { key.message = error.message }
    key.busy = false
    this.keep()
    app.update()
  },
  removeKey(app) { Object.assign(this.key, { value: '', models: [], message: null }); if (app.store.prefs.source === 'key') app.store.prefs.source = 'local'; this.keep() },
  setModel(model) { this.key.model = model; this.keep() },

  /// One Responses API call.
  async respond(body, route, signal, seconds = 90) {
    if (route.example) throw new Error('This screen shows an example key. Connect an AI in the side panel to try it.')
    if (route.mock) return Mock.respond(body, route, signal)
    const limit = AbortSignal.timeout(seconds * 1000)
    let response
    try {
      response = await fetch(route.base + '/responses', { method: 'POST', headers: { 'Content-Type': 'application/json', ...(route.local ? {} : { Authorization: 'Bearer ' + route.token }) }, body: JSON.stringify({ ...body, model: route.model, ...(route.model.startsWith(this.suggested) ? { reasoning: { effort: 'low' } } : {}) }), signal: signal ? AbortSignal.any([signal, limit]) : limit })
    } catch (error) { if (signal?.aborted) throw new DOMException('Stopped', 'AbortError'); throw new ChatFailure('offline', route) }
    if (!response.ok) {
      const text = await response.text()
      if (response.status === 400 && body.include && text.includes('reasoning')) throw Object.assign(new Error('reasoning'), { reasoning: true })
      throw new ChatFailure({ 401: 'unauthorised', 403: 'restricted', 404: 'noModel', 413: 'tooLong', 429: 'limit' }[response.status] ?? (response.status >= 500 ? 'unavailable' : 'invalidResponse'), route)
    }
    const json = await response.json()
    if (!Array.isArray(json.output)) throw new ChatFailure('invalidResponse', route)
    return json
  },
  textOf: json => json.output.filter(i => i.type === 'message').flatMap(i => i.content ?? []).filter(p => p.type === 'output_text').map(p => p.text ?? '').join(''),
  async structured(body, name, schema, route, seconds) {
    const text = this.textOf(await this.respond({ store: false, ...body, text: { format: { type: 'json_schema', name, strict: true, schema } } }, route, null, seconds))
    try { return JSON.parse(text) } catch { throw new ChatFailure('invalidResponse', route) }
  },

  /// Works on the board with tools until the model answers in text (ChatGPTClient.act).
  async act(question, { images = [], intake = 'chat', run, context: notes, route, signal, progress = () => {} }) {
    const sorting = { sorting: PROMPTS.sorting }, offers = intake === 'chat' && run.canPropose
    const instructions = [PROMPTS.agent, intake === 'chat' ? '' : fill(PROMPTS[intake], sorting), offers ? PROMPTS.proposals : '', `Write to the user in ${LANGUAGE()}, unless they write in another language.`].filter(Boolean).join('\n\n')
    const tools = [...PROMPTS.tools.filter(t => intake !== 'capture' || t.name !== 'search_web'), ...(offers ? [PROMPTS.proposal] : [])]
    const input = [{ role: 'user', content: [{ type: 'input_text', text: `Household notes:\n${notes}\n\nRequest:\n${question}` }, ...images.map(image_url => ({ type: 'input_image', detail: 'high', image_url }))] }]
    let reasoning = true
    for (let round = 0; round < 10;) {
      let json
      try { json = await this.respond({ store: false, instructions, input, tools, parallel_tool_calls: true, ...(reasoning ? { include: ['reasoning.encrypted_content'] } : {}) }, route, signal, images.length ? 150 : 120) } catch (error) { if (!error.reasoning || round) throw error; reasoning = false; continue }
      let calls = 0, text = ''
      for (const item of json.output) {
        if (!reasoning && item.type !== 'reasoning') delete item.id
        if (item.type === 'reasoning') { if (reasoning && item.encrypted_content) input.push(item) } else if (item.type === 'function_call') {
          calls++
          input.push(item)
          const output = item.name === 'search_web' ? await run.search(item.arguments, () => progress(), route) : run.perform(item.name, item.arguments)
          input.push({ type: 'function_call_output', call_id: item.call_id, output })
          progress()
        } else if (item.type === 'message') { text += (item.content ?? []).filter(p => p.type === 'output_text').map(p => p.text ?? '').join(''); input.push(item) }
      }
      if (signal?.aborted) throw new DOMException('Stopped', 'AbortError')
      if (!calls) {
        if (text.trim()) return text.trim()
        if (run.proposal) return L('Review this draft.')
        if (!run.lines.length) throw new ChatFailure('incomplete', route)
        return L('Done.')
      }
      round++
    }
    return L('I stopped after %lld rounds of changes. Here’s what I did so far.', 10)
  },

  /// AskRunner.run: the question, then the reply with its changes. Returns { line }, or { error } when nothing came of it.
  async ask(app, text, { images = [], intake = 'chat', extra = {}, signal, progress = () => {} } = {}) {
    const { store } = app, session = store.drafts, route = this.route(store)
    const run = new AgentRun(store), notes = run.context(text, extra)
    let shown = (intake === 'capture' ? L('Quick capture: ') : '') + text.trim()
    if (images.length) shown += (shown ? '\n' : '') + (images.length === 1 ? L('📷 1 photo') : L('📷 %lld photos', images.length))
    const question = newLine(store.me, shown, extra)
    store.board.messages.push(question)
    app.update()
    let reply, failure
    try { reply = run.linked(await this.act(text.trim() || 'Handle what the photos ask for.', { images, intake, run, context: notes, route, signal, progress: () => progress([...run.lines, ...(run.searching ? [L('Searching the web: %@', run.searching)] : [])]) })) || L('Done.') } catch (error) { failure = error }
    if (session !== store.drafts) return { error: null }
    const actions = run.log(), stopped = signal?.aborted
    if (!actions && reply === undefined) { store.board.messages = store.board.messages.filter(m => m !== question); if (failure && !(failure instanceof ChatFailure) && !stopped) console.error(failure); return { error: stopped ? null : failure.message } }
    const line = newLine('Huushold', reply ?? (stopped ? L('Stopped.') : `${L('I couldn’t finish.')} ${failure.message}`), { assistant: true, via: route.via, suggestion: run.proposal, actions, replyTo: question.id, ...extra })
    store.board.messages.push(line)
    return { line }
  },
  async capture(app, text, images, progress, signal) {
    let told = 0
    const { line, error } = await this.ask(app, text, { images, intake: app.sheets.at(-1)?.props.said ? 'spoken' : 'capture', signal, progress: lines => { for (; told < lines.length; told++) progress(lines[told]) } })
    if (line) return line
    if (error === null) throw new DOMException('Stopped', 'AbortError')
    throw new Error(error)
  },

  /// A message from the ideas, or in another tone (LetterWriter).
  async letter(app, work, letter, names) {
    const lines = ['Do: ' + work, 'From: ' + names.join(' and ')]
    if (letter.to.trim()) lines.push('To: ' + letter.to)
    if (letter.about.trim()) lines.push('About: ' + letter.about)
    if (work === 'write') lines.push('\nIdeas:', ...letter.ideas.map(i => `- ${i.who}: ${i.text}`)); else lines.push('\nText:\n' + letter.text)
    const route = this.route(app.store), { text } = await this.structured({
      instructions: fill(PROMPTS.letter), input: [{ role: 'user', content: [{ type: 'input_text', text: lines.join('\n') }] }],
    }, 'message', { type: 'object', additionalProperties: false, required: ['text'], properties: { text: { type: 'string' } } }, route, 60)
    if (!text?.trim()) throw new ChatFailure('invalidResponse', route)
    return text.trim()
  },

  /// Tasks and dates in what was shared (SharedReader).
  async shared(app, item) {
    const { store } = app, text = { type: 'string' }, properties = { kind: { type: 'string', enum: ['task', 'event'] }, title: text, start: text, end: text, location: text, owner: text, notes: text }, limit = 12
    const parts = [item.title && 'Title: ' + item.title, item.link && 'Address: ' + item.link, item.text].filter(Boolean).join('\n')
    const { suggestions } = await this.structured({
      instructions: fill(PROMPTS.shared, { limit }), input: [{ role: 'user', content: [{ type: 'input_text', text: `Now: ${dayText(now())} ${english(now(), { weekday: 'long' })}\nPeople: ${store.me} (shared this), ${store.partner}\n\nShared with Huushold:\n${parts}` }] }],
    }, 'suggestions', { type: 'object', additionalProperties: false, required: ['suggestions'], properties: { suggestions: { type: 'array', items: { type: 'object', additionalProperties: false, required: Object.keys(properties).sort(), properties } } } }, this.route(store), 120)
    return suggestions.filter(s => s.title.trim()).slice(0, limit).map(s => {
      let start = moment(s.start)
      if (start && start.date < startOf(now())) start = null
      return newDraft(s.title.trim().slice(0, 200), person(store, s.owner) ?? store.me, { kind: s.kind === 'event' && start ? 'event' : 'task', date: start?.date ?? null, timed: !!start?.timed, end: start ? moment(s.end)?.date ?? null : null, location: s.location.trim(), notes: s.notes.trim() })
    })
  },

  /// The details of a bill, a policy or a contract (AffairReader). Null when the AI saw nothing to fill in.
  async affair(app, text) {
    const { store } = app, string = { type: 'string' }
    const properties = { kind: { type: 'string', enum: ['insurance', 'bill', 'contract'] }, title: string, company: string, price: string, per: { type: 'string', enum: ['month', 'year'] }, end: string, automatic: { type: 'boolean' }, notes: string }
    const raw = await this.structured({
      instructions: PROMPTS.affair, input: [{ role: 'user', content: [{ type: 'input_text', text: `Today: ${dayText(now())}\n\nText on the paper:\n${text}` }] }],
    }, 'affair', { type: 'object', additionalProperties: false, required: Object.keys(properties).sort(), properties }, this.route(store), 60)
    const clean = (words, limit) => dropPrivate(words).trim().slice(0, limit), price = readEuros(raw.price) || null, end = dayDate(raw.end.trim())
    const found = newAffair(raw.kind, clean(raw.title, 80), store.me, { company: clean(raw.company, 80), price, yearly: raw.per === 'year' && price !== null, due: end && end >= startOf(now()) ? dayText(end) : null, auto: raw.automatic, notes: clean(raw.notes, 500) })
    return found.title || found.company || found.price !== null || found.due ? found : null
  },

  /// The daily look for what's coming, missing or stuck (AheadWriter). "Worth noticing" is left out: it needs a history the mock household doesn't have.
  async lookAhead(app) {
    const { store } = app, { ahead } = store, route = this.route(store)
    if (!route || ahead.writing) return
    // Nobody asked for this just now, so OpenAI never stands in for the computer at home.
    if (this.remote(store) === 'spare') { ahead.problem = L('Can’t reach the computer at home. Check that it’s on and awake, and that you’re on the home’s Wi-Fi.'); app.update(); return }
    Object.assign(ahead, { writing: true, problem: null })
    app.update()
    try {
      const run = new AgentRun(store), known = Object.fromEntries(comingDates(store).filter(i => addDays(i.date, -i.lead) <= now() && !store.isMine(i)).map((item, i) => ['x' + (i + 1), item]))
      const coming = Object.entries(known).map(([ref, i]) => `${ref} ${i.title} · ${i.kind} · ${dayText(i.date)}, ${distance(between(now(), i.date))}${i.turns != null ? ' · turns ' + i.turns : ''}${i.notes && (store.board.setup?.detailsToAI || !store.board.affairs.some(a => a.id === i.source.date)) ? ' · notes: ' + i.notes : ''}`)
      const later = store.events.filter(e => e.start >= addDays(startOf(now()), 7)).map(e => `${run.ref('event', e.id)} ${dayText(e.start)} ${e.title}`)
      const text = { type: 'string' }, texts = { type: 'array', items: text }, object = properties => ({ type: 'object', additionalProperties: false, required: Object.keys(properties).sort(), properties })
      const change = object({ change: { type: 'string', enum: ['add_items', 'new_note', 'move_task', 'give_task', 'add_steps', 'delete_task', 'set_routine'] }, ref: text, title: text, owner: text, due: text, items: texts, days: { type: 'integer' } })
      const found = await this.structured({
        instructions: fill(PROMPTS.ahead, { 'store.me': store.me, 'store.partner': store.partner, 'Horizon.days': 120, 'Signs.lead': 60, limit: 6, 'AppLanguage.own': `Write in ${LANGUAGE()}, also when the notes or the examples here are in another language, but keep names as they are.` }),
        input: ['Coming up:', ...(coming.length ? coming : ['(nothing)']), '\nHousehold notes:\n' + run.context('', {}), ...(later.length ? ['\nLater in the calendar:', ...later] : [])].join('\n'),
      }, 'looking_ahead', object({ suggestions: { type: 'array', items: object({ ref: text, date: text, message: text, task: text, by: text, owner: text, steps: texts, options: { type: 'array', items: object({ changes: { type: 'array', items: change } }) } }) }, covered: texts }), route, 120)
      ahead.ideas = found.suggestions.map(entry => readIdea(entry, store, run, known)).filter(Boolean)
      store.lookAgain()
    } catch (error) { ahead.problem = error.message }
    ahead.writing = false
    app.update()
  },
}

const person = (store, name) => [store.me, store.partner].find(n => n.toLowerCase() === (name ?? '').trim().toLowerCase())
/// "2027-01-14" or "2027-01-14 17:00", and whether it had a time.
function moment(text) {
  const m = /^(\d{4}-\d\d-\d\d)(?:[ T](\d\d?):(\d\d))?/.exec((text ?? '').trim()), day = m && dayDate(m[1])
  return day ? { date: m[2] ? at(day, +m[2], +m[3]) : day, timed: !!m[2] } : null
}
const andList = names => new Intl.ListFormat(LANG).format(names)
const shortDay = date => fmt(date, 'taskDay')

/// One of the AI's suggestions, checked against the household. Null when it doesn't hold.
function readIdea(entry, store, run, known) {
  const plain = ref => ref.trim().replace(/^\[+|\]+$/g, ''), ref = plain(entry.ref), item = known[ref]
  const options = entry.options.slice(0, 2).map(o => o.changes.map(c => ideaChange(c, run.link(plain(c.ref)), store))).filter(o => o.length && o.length <= 3 && o.every(Boolean))
  const task = entry.task.trim().slice(0, 120), message = entry.message.replace(/\s*[(\[]*\b[tlredxoqa]\d+(?:\.\d+)?\b[)\]]*/g, all => run.link(all.replace(/[^\w.]/g, '')) || known[all.replace(/[^\w.]/g, '')] ? '' : all).trim().slice(0, 260)
  if (!message || !(task || options.length)) return null
  let base
  if (item) base = aheadFrom(item); else {
    const link = run.link(ref) ?? options[0]?.[0].link, given = moment(entry.date)?.date, event = link?.kind === 'event' && store.find('event', link.id), day = event ? startOf(event.start) : given && startOf(given)
    if (!link || (day && (day < startOf(now()) || between(now(), day) > 120))) return null
    const source = store.find(link.kind, link.id), title = source?.title ?? source?.text ?? ''
    const date = day ?? addDays(startOf(now()), 14), kind = Object.keys(KINDS).find(k => KINDS[k].words?.test(message)) ?? 'other'
    base = { id: `ai|${link.id}|${day ? dayText(day) : 'any'}|${task ? 'task' : options[0][0].kind}`, kind, title: title.slice(0, 80), date, by: new Date(Math.min(addDays(startOf(now()), 3), date)), steps: [], notes: '', anyDay: !day, origin: event ? L('From your calendar') : `From “${title.slice(0, 40)}”`, link }
  }
  const by = moment(entry.by)
  return { ...base, message, task, steps: task ? entry.steps.map(t => t.trim()).filter(Boolean).slice(0, 4) : [], options: task ? null : options, owner: person(store, entry.owner) ?? base.owner, ...(by && by.date >= (by.timed ? now() : startOf(now())) ? { by: by.date, timed: by.timed } : {}) }
}
/// IdeaChange: one ready change, and what its button and its card say.
function ideaChange(c, link, store) {
  const kind = c.change, record = link && store.find(link.kind, link.id), wants = { add_items: 'list', set_routine: 'routine', new_note: null }[kind] ?? (kind === 'new_note' ? null : 'task')
  if (wants && (link?.kind !== wants || !record || record.completed || record.archived)) return null
  const title = kind === 'new_note' ? c.title.trim() : record.title, items = [...new Set(c.items.map(i => i.trim()).filter(Boolean))], things = andList(items), due = moment(c.due), owner = person(store, c.owner)
  if ((['add_items', 'new_note', 'add_steps'].includes(kind) && !items.length) || (kind === 'move_task' && !due) || (kind === 'give_task' && (!owner || owner === record.owner)) || (kind === 'set_routine' && !(c.days >= 1 && c.days <= 365)) || !title) return null
  const when = due && (due.timed ? L('%@ at %@', shortDay(due.date), fmt(due.date, 'time')) : shortDay(due.date))
  const every = c.days === 1 ? L('“%@” comes round every day', title) : L('“%@” comes round every %lld days', title, c.days)
  const [label, summary, result, ic, tool, args] = {
    add_items: () => [L('Add to %@', title), L('Adds %@ to “%@”', things, title), L('Added %@ to “%@”', things, title), 'basket', 'add_items', r => ({ list: r, items: items.map(t => ({ title: t })) })],
    new_note: () => [L('Make the note'), L('Makes a note “%@” with %@', title, things), L('Made a note “%@” with %@', title, things), 'checklist', 'create_list', () => ({ title, items: items.map(t => ({ title: t })) })],
    move_task: () => [L('Move it'), L('Moves “%@” to %@', title, when), L('Moved “%@” to %@', title, when), 'checkmark.circle', 'update_task', r => ({ task: r, due: due.timed ? stamp(due.date) : dayText(due.date) })],
    give_task: () => [L('Give it to %@', owner), L('Gives “%@” to %@', title, owner), L('Gave “%@” to %@', title, owner), 'checkmark.circle', 'update_task', r => ({ task: r, owner })],
    add_steps: () => [L('Split it up'), L('Adds steps to “%@”: %@', title, things), L('Added steps to “%@”: %@', title, things), 'checkmark.circle', 'edit_steps', r => ({ task: r, add: items })],
    delete_task: () => [L('Delete it'), L('Deletes the task “%@”', title), L('Deleted the task “%@”', title), 'checkmark.circle', 'delete_task', r => ({ task: r })],
    set_routine: () => [L('Change it'), every, every, 'arrow.clockwise', 'update_routine', r => ({ routine: r, interval_days: c.days })],
  }[kind]()
  return { kind, label, summary, result, icon: ic, link: kind === 'new_note' ? null : link, make: target => { const run = new AgentRun(target); run.perform(tool, JSON.stringify(args(link && run.ref(link.kind, link.id)))) } }
}

// MARK: One turn that works on the board through tools (AgentRun)

const LETTERS = { task: 't', list: 'l', routine: 'r', memory: 'm', event: 'e', date: 'd', page: 'w', duty: 'o', letter: 'q', affair: 'a' }
const WEEKDAY_KEYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']
const dayKeys = days => [...new Set(days)].sort().map(d => WEEKDAY_KEYS[d]).join(', ')
/// "every 7 days" or "on mon, thu, reminder 18:00", for the model.
const aiRhythm = r => (r.days?.length ? 'on ' + dayKeys(r.days) : `every ${r.interval} days`) + (r.remind != null ? `, reminder ${aiClock(r.remind)}` : '')
const aiClock = minutes => `${pad(Math.floor(minutes / 60))}:${pad(minutes % 60)}`
const aiHeavy = r => !!r.heavy && now() - r.heavy < 7 * DAY
const aiMonday = date => addDays(startOf(date), -((date.getDay() + 6) % 7))
/// "lauantai ja sunnuntai", for a line in the chat.
const spokenDays = days => andList(days.map(d => fmt(new Date(2026, 0, 5 + d), 'weekday')))
const spokenTime = minutes => fmt(at(now(), Math.floor(minutes / 60), minutes % 60), 'time')
const nameOfLetter = l => l.about.trim() || l.to.trim() || L('New message')
const AI_PARTS = { wash: () => L('washing'), hang: () => L('hanging up'), fold: () => L('folding'), away: () => L('putting away') }
const AI_ICONS = ['person', 'house', 'tshirt', 'backpack', 'bag', 'gift', 'heart', 'car']
/// What a record is called in a reply.
const recordTitle = (kind, x) => kind === 'letter' ? nameOfLetter(x) : kind === 'laundry' ? L('Laundry') : x.title ?? x.text ?? x.name ?? x.words

class AgentRun {
  constructor(store) { Object.assign(this, { store, session: store.drafts, lines: [], links: [], refs: new Map(), counter: 0, touched: new Map(), events: [], unwanted: [], searches: 0, searching: null, target: null, proposal: null }) }
  get canPropose() { return !!this.target && !this.proposal }

  // References: t1, l2, l2.3, t1.2, m1, r4, e6, d7, w3
  ref(kind, id, value = null) {
    for (const [key, r] of this.refs) if (r.kind === kind && r.id === id) return key
    const key = LETTERS[kind] + ++this.counter
    this.refs.set(key, { kind, id, value })
    return key
  }
  part(kind, parent, id) {
    const base = this.ref(kind, parent)
    for (const [key, r] of this.refs) if (r.part === id) return key
    const count = [...this.refs.keys()].filter(k => k.startsWith(base + '.')).length, key = `${base}.${count + 1}`
    this.refs.set(key, { kind, id: parent, part: id })
    return key
  }
  link(ref) { const r = this.refs.get(ref); return r && r.kind !== 'page' ? { kind: r.kind, id: r.id } : null }
  page(link) { return `${this.ref('page', link.id, link)} ${[link.title, link.price, link.detail, link.note, siteOf(link)].filter(Boolean).join(' | ')}` }

  task(task, comments = true) {
    let line = `${this.ref('task', task.id)} “${task.title}” owner ${task.owner}`
    if (task.due) line += ` · due ${stamp(task.due)}`
    if (task.completed) line += ` · done ${stamp(task.completed)}${task.completedBy ? ' by ' + task.completedBy : ''}`
    if (task.repeatMonths) line += ` · repeats every ${task.repeatMonths} months`; else if (task.repeatDays) line += ` · repeats every ${task.repeatDays} days`
    const { board } = this.store
    if (board.duties.some(d => d.id === task.duty)) line += ` · responsibility ${this.ref('duty', task.duty)}`
    if (!task.completed) {
      if (task.helping) line += ` · taken from ${task.helping}`
      if (task.help && task.help !== 'show') line += ` · help ${task.help}`
      if (task.waiting) line += ` · waiting for a reply since ${dayText(new Date(task.waiting))}`
      if (task.doing) line += ' · in progress'
      if (task.why) line += ` · why: ${task.why.slice(0, 200)}`
    }
    if (task.notes) line += ` · notes: ${task.notes.slice(0, 300)}`
    for (const s of task.steps) line += `\n  ${this.part('task', task.id, s.id)} [${s.done ? 'x' : ' '}] ${s.title} (${s.owner})`
    for (const link of task.links) line += `\n  saved page ${this.page(link)}`
    if (comments) for (const c of task.comments.slice(-5)) line += '\n  ' + this.comment(c)
    return line
  }
  /// Whether the home lets the AI read prices, companies and people's facts.
  get detailsAllowed() { return this.store.board.setup?.detailsToAI === true }
  duty(d) {
    let line = `${this.ref('duty', d.id)} “${d.title}” owner ${d.owner}`
    if (d.heavy) line += ' · heavy now'
    if (d.own) line += ' · needs no help'
    if (d.about) line += ` · includes: ${d.about.slice(0, 200)}`
    if (d.pieces.length) line += ` · would help: ${d.pieces.join('; ').slice(0, 300)}`
    if (this.detailsAllowed && d.know) line += ` · good to know: ${d.know.slice(0, 300)}`
    return line
  }
  letter(l) {
    let line = `${this.ref('letter', l.id)} “${nameOfLetter(l)}”${l.to ? ` to ${l.to}` : ''}`
    if (this.store.board.duties.some(d => d.id === l.duty)) line += ` · responsibility ${this.ref('duty', l.duty)}`
    if (l.sent) return `${line} · sent ${dayText(l.sent)}${l.sentBy ? ` by ${l.sentBy}` : ''}, waiting for a reply`
    line += ' · not sent'
    if (l.look) line += ` · ${l.look} is asked to read it`
    if (l.ok) line += ` · ${l.ok} says it’s fine`
    if (l.ideas.length) line += ' · ideas: ' + l.ideas.map(i => `${i.who}: ${i.text}`).join('; ').slice(0, 600)
    return l.text ? `${line}\n  text: ${l.text.slice(0, 1500)}` : line
  }
  laundry(l) {
    const stage = { none: 'nothing in the machine', washing: 'machine on' + (l.ready ? `, done ${stamp(l.ready)}` : ''), drying: 'drying' + (l.hung ? ` since ${stamp(l.hung)}` : '') }[l.stage]
    return [`looked after by ${l.owner}`, l.days.length && `days ${dayKeys(l.days)}`, stage, l.steps.map(s => `${s.id} ${s.by ? `by ${s.by}` : s.welcome ? 'help welcome' : `${l.owner} does it`}`).join(', ')].filter(Boolean).join(' · ')
  }
  affair(a) {
    let line = `${this.ref('affair', a.id)} “${a.title}”${a.due ? ` · ends or renews ${a.due}` : ''}`
    if (!this.detailsAllowed) return line
    line += ` · ${a.group} · looked after by ${a.owner}`
    if (a.company) line += ` · ${a.company}`
    if (a.price != null && a.price !== '') line += ` · ${a.price} € a ${a.yearly ? 'year' : 'month'}`
    if (a.auto) line += ' · paid automatically'
    return a.notes ? `${line} · notes: ${a.notes.slice(0, 300)}` : line
  }
  comment(c) { return `comment by ${c.author} ${stamp(c.created)}: ${c.text.slice(0, 300)}` }
  steps(task) { return task.steps.length ? ' Steps: ' + task.steps.map(s => `${this.part('task', task.id, s.id)} ${s.title}`).join('; ') + '.' : '' }

  context(question, { listID, taskID, topic } = {}) {
    const { store } = this, { board } = store, open = board.tasks.filter(t => !t.completed), about = taskID && store.find('task', taskID)
    this.target = about && !about.completed ? about : null
    const out = [`Now: ${stamp(now())} (${english(now(), { weekday: 'long' })}).`, `You act for ${store.me}. Partner: ${store.partner}.`, 'Both household members see this chat and any changes you make.']
    if (taskID) out.push(`The user opened this chat from task ${this.ref('task', taskID)}.`)
    if (listID) out.push(`The user opened this chat from note ${this.ref('list', listID)}.`)
    const section = (title, rows, none = '(none)') => out.push('\n' + title, ...(rows.length ? rows : [none]))
    const said = [store.me, store.partner].map(name => board.weekNotes.filter(n => n.by === name).sort((a, b) => b.at - a.at)[0]).filter(n => n && n.at >= aiMonday(now()) && n.words.trim())
    if (said.length) section('This week in their own words:', said.map(n => `${n.by}: ${n.words.slice(0, 400)}`))
    if (board.duties.length) section('Responsibilities, each kept in mind by one of the two:', board.duties.slice(0, 60).map(d => this.duty(d)))
    section('Open tasks:', open.slice(0, 150).map(t => this.task(t, t !== about)))
    const recent = board.tasks.filter(t => t.completed && t.completed > addDays(now(), -14))
    if (recent.length) section('Recently completed:', recent.slice(0, 30).map(t => this.task(t, t !== about)))
    section('Notes (the tools call them lists):', board.lists.filter(l => !l.archived || l.id === listID).map(l => [`${this.ref('list', l.id)} “${l.title}” ${l.kind}${l.pinned ? ' pinned' : ''}${l.archived ? ' archived' : ''}, ${remaining(l)} open of ${checksOf(l).length}`, ...(l.sections.length ? [`  sections in order: ${l.sections.join(', ')}`] : []), ...l.items.map(i => {
      const ref = this.part('list', l.id, i.id)
      return '  ' + (i.table ? `${ref} table${i.table.map(r => `\n    | ${r.join(' | ')} |`).join('')}` : i.style === 'text' ? `${ref} text: ${i.title.slice(0, 2000)}` : i.link ? `${ref} saved page ${this.page(i.link)}` : `${ref} [${i.checked ? 'x' : ' '}] ${i.title}`) + (i.section ? ` · section: ${i.section}` : '') + (i.detail && !i.link ? ` · detail: ${i.detail}` : '')
    })].join('\n')))
    section('Cleaning routines:', board.routines.map(r => `${this.ref('routine', r.id)} “${r.title}” room ${r.room} · ${aiRhythm(r)} · ${r.minutes} min · next turn ${r.owner}${r.alternating ? ' · alternates' : ''}${r.lastDone ? ` · last done ${stamp(r.lastDone)}` : ' · never done'}${r.helping ? ` · taken this once from ${r.helping}` : ''}${r.refill ? ' · runs out and is refilled' : ''}${aiHeavy(r) ? ' · heavy this week' : ''}${r.guide ? ' · has a guide' : ''}${r.paused ? ' · paused' : isDue(r) ? ' · due now' : ''}`))
    if (board.laundry) out.push('\nLaundry: ' + this.laundry(board.laundry))
    const letters = board.letters.filter(l => !l.sent || l.waiting)
    if (letters.length) section('Messages to people outside the home, written together:', letters.slice(0, 20).map(l => this.letter(l)))
    if (board.affairs.length) section(`Insurance, bills and contracts${this.detailsAllowed ? '' : '. Companies, prices and notes aren’t shared with you'}:`, board.affairs.slice(0, 100).map(a => this.affair(a)))
    const factsOf = p => p.facts.filter(f => f.value)
    if (this.detailsAllowed) section('Facts about people:', board.people.filter(p => factsOf(p).length).slice(0, 20).map(p => `${p.name}: ${factsOf(p).map(f => `${f.name} ${f.value}`).join('; ').slice(0, 600)}`))
    if (store.calendarReady) {
      const today = startOf(now()), week = store.events.filter(e => e.end > today && e.start < addDays(today, 7)).sort((a, b) => a.start - b.start)
      section("Calendar for the next 7 days (create_event adds new ones; you can't change or delete these):", week.map(e => `${this.ref('event', e.id)} ${english(e.start, { weekday: 'short', day: 'numeric', month: 'short' })} ${eventTimes(e)} ${e.title}${e.location ? ' · at ' + e.location : ''}${e.guests.length ? ' · with ' + e.guests.join(', ') : ''}`), '(no events)')
      out.push('Calendars create_event can add to, the usual one first: Huushold.')
    }
    // The end day of insurance or a contract is listed with it.
    const dates = board.dates.filter(d => !board.affairs.some(a => a.id === d.id))
    if (dates.length) section('Dates to remember (Huushold brings each up in time):', dates.map(d => { const next = occurrence(d), age = next && turns(d, next); return `${this.ref('date', d.id)} “${d.title}” ${d.kind} · ${next ? 'next ' + dayText(next) : 'passed ' + d.day}${age != null ? ` · turns ${age}` : ''}${d.years ? ` · every ${d.years} years` : ' · once'} · brought up ${d.lead} days before${d.notes ? ` · notes: ${d.notes.slice(0, 300)}` : ''}` }))
    if (board.memories.length) section('Household memory:', board.memories.map(m => `${this.ref('memory', m.id)} ${m.topic ? `[${m.topic}] ` : ''}${m.text}`))
    const past = board.useSuggestions ? store.archivedLists.filter(l => l.useForSuggestions && l.id !== listID) : []
    if (past.length) section('Archived notes, put away but kept as history. Learn from them what was used and what was left undone:', past.map(l => { const names = items => items.slice(0, 60).map(i => i.title).join(', '), done = checksOf(l).filter(i => i.checked), left = checksOf(l).filter(i => !i.checked); return `${this.ref('list', l.id)} “${l.title}” ${l.kind} · started ${dayText(l.created)} · archived ${dayText(l.archived)}${done.length ? ' · ticked: ' + names(done) : ''}${left.length ? ` · ${done.length ? 'left undone' : 'had'}: ${names(left)}` : ''}` }))
    const thread = listID ? { list: listID } : taskID ? { task: taskID } : topic ? { topic } : {}, chat = question ? store.messages(thread).slice(-8) : [], comments = about?.comments.slice(-5) ?? []
    let text = out.join('\n').slice(0, 60000)
    if (chat.length || comments.length) {
      const said = chat.map((line, i) => {
        const gone = new Set((line.hidden ?? []).map(l => l.id)), cards = []
        this.unwanted.push(...line.hidden ?? [])
        const words = plainReply(line.text.split('\n').filter(row => { const link = line.assistant && linkOf(row.trim()); if (link && !gone.has(link.id)) cards.push('  ' + this.page(link)); return !link }).join('\n')), room = chat.length - i <= 4 ? 15000 : 400
        return [line.created, [`${line.author}: ${words.slice(0, room)}${words.length > room ? '… (shortened)' : ''}`, ...cards].join('\n')]
      })
      text += '\n\nEarlier in this chat:\n' + [...said, ...comments.map(c => [c.created, this.comment(c)])].sort((a, b) => a[0] - b[0]).map(r => r[1]).join('\n')
      if (this.unwanted.length) text += "\nPages turned down, don't suggest again: " + this.unwanted.map(l => `${l.title} (${siteOf(l)})`).join('; ')
    }
    return text
  }

  /// Turns the refs in a reply, like [[t3]], into links that last.
  linked(reply) {
    const title = r => { const x = this.store.find(r.kind, r.id); return x && recordTitle(r.kind, x) }
    return reply.split('\n').map(line => { const m = /^\s*(?:[-*•]|\d{1,3}[.)])?\s*\[\[\s*(w\d+)\s*\]\][.,;:]?\s*$/.exec(line); return m ? (this.refs.has(m[1]) ? linkMarkdown(this.refs.get(m[1]).value) : '') : line }).join('\n').replace(/\[\[\s*([a-z]\d+(?:\.\d+)?)\s*\]\]/g, (all, key) => {
      const r = this.refs.get(key)
      if (!r) return ''
      if (r.kind === 'page') return `[${r.value.title}](${r.id})`
      const name = title(r)
      if (!name) return ''
      const home = this.store.find(r.kind, r.id), part = r.part && (home.items ?? home.steps).find(i => i.id === r.part), link = recordMarkdown(name, r.kind, r.id)
      return part ? `${part.style ? itemLabel(part) : part.title} (${link})` : link
    }).trim()
  }

  // Undo
  collection(kind) { const { board } = this.store; return board[{ task: 'tasks', list: 'lists', routine: 'routines', memory: 'memories', date: 'dates', duty: 'duties', letter: 'letters', affair: 'affairs', person: 'people', week: 'weekNotes' }[kind]] }
  kept(kind, id) { const x = this.store.find(kind, id); return x ? JSON.stringify(x) : null }
  touch(kind, id) {
    this.subject ??= { kind, id }
    if (this.touched.has(kind + id)) return
    const index = kind === 'laundry' ? 0 : this.collection(kind).findIndex(x => x.id === id)
    this.touched.set(kind + id, { kind, id, index: Math.max(0, index), before: this.kept(kind, id) })
  }
  log() {
    const changes = [...this.touched.values()].map(c => ({ ...c, after: this.kept(c.kind, c.id) })).filter(c => c.after !== c.before)
    return changes.length || this.events.length ? { lines: this.lines, links: this.links, changes, events: this.events, undone: false } : null
  }
  /// Puts back everything not edited again since.
  static undo(store, line) {
    const run = new AgentRun(store), log = line.actions
    for (const c of [...log.changes].reverse()) {
      if (c.kind === 'laundry') { if (run.kept('laundry', c.id) === c.after) store.board.laundry = c.before && revive(JSON.parse(c.before)); continue }
      const all = run.collection(c.kind), index = all.findIndex(x => x.id === c.id)
      if ((index < 0 ? null : JSON.stringify(all[index])) !== c.after) continue
      if (!c.before) all.splice(index, 1); else if (index < 0) all.splice(Math.min(c.index, all.length), 0, revive(JSON.parse(c.before))); else all[index] = revive(JSON.parse(c.before))
    }
    store.addedEvents = store.addedEvents.filter(e => !log.events.includes(e.id))
    log.undone = true
  }
  say(text) { this.lines.push(text); this.links.push(this.subject) }

  perform(name, json) {
    const { store } = this
    if (this.session !== store.drafts) return 'Error: the household changed.'
    let args
    try { args = JSON.parse(json) } catch { return 'Error: the arguments weren’t valid JSON.' }
    store.record()
    this.subject = null
    try { return this.run(name, args) } catch (error) { return 'Error: ' + error.message } finally { store.record(L('Huushold AI for %@', store.me)) }
  }

  async search(json, started, route) {
    const args = JSON.parse(json), out = []
    if (!args.request) return 'Error: request is required.'
    if (++this.searches > 3) return 'Error: that was enough searching. Answer with what you have.'
    this.searching = args.request
    started()
    const text = { type: 'string' }, country = LANG === 'fi' ? 'Finland' : 'Finland'
    try {
      const found = await AI.structured({
        instructions: PROMPTS.search, tools: [{ type: 'web_search', user_location: { type: 'approximate', country: 'FI' } }],
        input: `Today: ${stamp(now())}\nCountry: ${country}\n\nLooking for:\n${args.request.slice(0, 1000)}${this.unwanted.length ? '\n\nAlready turned down, leave out:\n' + this.unwanted.slice(-30).map(l => '- ' + l.title).join('\n') : ''}`,
      }, 'finds', { type: 'object', additionalProperties: false, required: ['answer', 'finds'], properties: { answer: text, finds: { type: 'array', items: { type: 'object', additionalProperties: false, required: ['title', 'url', 'price', 'details', 'note', 'checked'], properties: { title: text, url: text, price: text, details: text, note: text, checked: { type: 'boolean' } } } } } }, route, 200)
      out.push(found.answer)
      for (const f of found.finds.slice(0, 6)) { const link = webLink(f.url, { title: f.title, price: f.price, detail: [f.details, !f.checked && f.price && 'price not checked'].filter(Boolean).join(' · '), note: f.note }); if (link && !this.unwanted.some(l => l.id === link.id)) out.push(this.page(link)) }
      if (out.length === 1) out.push('No pages to show.')
    } catch (error) { out.push('The search failed: ' + error.message) }
    this.searching = null
    if (args.marketplace_words) {
      out.push("Second-hand marketplaces the search can't see into. Show these after the finds; they open the marketplace's own current results:")
      for (const [name, address, key] of [['Tori', 'https://www.tori.fi/recommerce/forsale/search', 'q'], ['Vinted', 'https://www.vinted.fi/catalog', 'search_text']]) out.push(this.page(webLink(`${address}?${key}=${encodeURIComponent(args.marketplace_words.slice(0, 80))}`, { title: `${name}: ${args.marketplace_words}`, detail: L('Second-hand, current listings') })))
    }
    return out.join('\n')
  }

  run(name, args) {
    const { store } = this, { board, me } = store
    const text = key => args[key] == null ? undefined : String(args[key]).trim(), texts = key => (args[key] ?? []).map(t => String(t).trim()), fail = message => { throw new Error(message) }
    const need = key => text(key) || fail(`${key} is required.`)
    const find = (kind, key, label) => { const ref = need(key), r = this.refs.get(ref), x = r?.kind === kind && !r.part && store.find(kind, r.id); return x || fail(`No ${label} ${ref}. It may have been deleted.`) }
    const owner = key => { const name = text(key); if (!name) return null; return person(store, name) ?? (/^(?:me|i|myself)$/i.test(name) ? me : fail(`${name} isn’t in this household. Use ${me} or ${store.partner}.`)) }
    const date = key => { const t = text(key); if (t === undefined) return undefined; if (!t) return null; const m = moment(t) ?? fail('Use YYYY-MM-DD for dates.'); return m.timed ? m.date : at(m.date, 9) }
    const clamp = (value, low, high) => value == null ? undefined : Math.min(high, Math.max(low, Math.trunc(value)))
    const repeat = () => args.repeat_months > 0 ? { repeatDays: 0, repeatMonths: clamp(args.repeat_months, 1, 120) } : args.repeat_days > 0 ? { repeatDays: clamp(args.repeat_days, 1, 3650), repeatMonths: 0 } : args.repeat_days == null && args.repeat_months == null ? null : { repeatDays: 0, repeatMonths: 0 }
    // Monday 0 to Sunday 6, and minutes from midnight. Undefined when they weren't given.
    const weekdays = key => args[key] == null ? undefined : [...new Set(texts(key).map(t => { const d = WEEKDAY_KEYS.indexOf(t.toLowerCase().slice(0, 3)); return d < 0 ? fail(`Unknown weekday ${t}.`) : d }))].sort()
    const clock = key => { const t = text(key); if (t === undefined) return undefined; if (!t) return null; const m = /^(\d{1,2})[:.](\d{1,2})$/.exec(t); return m && +m[1] < 24 && +m[2] < 60 ? +m[1] * 60 + +m[2] : fail('Use HH:MM for a time of day.') }
    const dutyID = () => { const ref = text('responsibility'); if (ref === undefined) return undefined; if (!ref) return null; const r = this.refs.get(ref); return r?.kind === 'duty' && store.find('duty', r.id) ? r.id : fail(`No responsibility ${ref}. It may have been deleted.`) }
    const helpWish = () => { const wish = text('help'); return !wish ? undefined : ['show', 'ask', 'own'].includes(wish) ? wish : fail(`Unknown help ${wish}.`) }
    const guide = old => {
      const given = args.guide
      if (!given) return old ?? null
      const g = { take: [], steps: [], kid: '', own: '', ...old }
      if (given.take) g.take = given.take.map(t => t.trim()).filter(Boolean)
      if (given.steps) g.steps = given.steps.filter(s => s.title?.trim()).map(s => ({ id: uid(), how: '', quick: false, ...old?.steps.find(o => same(o.title, s.title)), title: s.title.trim(), ...(s.how != null && { how: s.how.trim() }), ...(s.quick != null && { quick: s.quick }) }))
      if (given.kid != null) g.kid = given.kid.trim()
      return g.take.length || g.steps.length || g.kid || g.own ? g : null
    }
    const item = a => a.table?.length ? newItem('', a.section ?? '', '', { style: 'table', table: a.table.map(r => r.map(String)) }) : !a.title?.trim() ? null : a.style === 'text' ? newItem(a.title.trim(), a.section ?? '', '', { style: 'text' }) : newItem(a.title.trim().slice(0, 500), a.section ?? '', a.detail ?? '')
    const called = i => i.table ? L('a table') : i.style === 'text' ? L('text') : i.title, names = list => list.length > 4 ? L('%lld items', list.length) : andList(list), pages = list => list.length > 2 ? L('%lld links', list.length) : names(list.map(l => l.title))
    const partOf = (key, kind) => { const r = this.refs.get(key), home = r?.part && r.kind === kind && store.find(kind, r.id), part = home && (home.items ?? home.steps).find(i => i.id === r.part); return part ? [home, part] : null }
    const topic = value => { const t = value?.trim(); return t ? board.memories.find(m => m.topic?.toLowerCase() === t.toLowerCase())?.topic ?? upper(t) : null }

    switch (name) {
      case 'propose_task_change': {
        const task = find('task', 'task', 'task'), steps = texts('steps').filter(Boolean), due = text('due') ?? ''
        if (!this.canPropose || task !== this.target) fail('Only one proposal for the task open in this discussion is allowed.')
        if (!steps.length === !due) fail('Provide either steps or a due date.')
        if (steps.length) { const fresh = steps.filter(t => !task.steps.some(s => same(s.title, t))); if (!fresh.length) fail('Offer only new, short steps for the same owner.'); this.proposal = { kind: 'steps', title: task.title, lines: fresh, target: task.id, applied: null } } else { const when = date('due'); if (when <= now() || +when === +task.due) fail('Offer a new future date for an unchanged task.'); this.proposal = { kind: 'due', title: task.title, lines: [], due: when, target: task.id, applied: null } }
        return 'Ready for review. Nothing has been applied. Do not apply this proposal yourself.'
      }
      case 'create_task': {
        const who = owner('owner') ?? me, task = newTask(need('title'), who, { due: date('due') ?? null, notes: text('notes') ?? '', steps: texts('steps').filter(Boolean).map(t => step(t, who)), ...repeat(), duty: dutyID() ?? null, help: helpWish() ?? null, waiting: args.waiting ? now() : null, doing: args.doing ? true : null, why: text('why') || null })
        this.touch('task', task.id); board.tasks.unshift(task)
        this.say((who === me ? L('Added task “%@”', task.title) : L('Added task “%@” for %@', task.title, who)) + (task.due ? L(', due %@', shortDay(task.due)) : ''))
        return `Created ${this.ref('task', task.id)}.${this.steps(task)}`
      }
      case 'update_task': {
        const task = find('task', 'task', 'task'), next = {}, told = [], who = owner('owner'), due = date('due'), rhythm = repeat()
        if (text('title') && text('title') !== task.title) { next.title = text('title'); told.push(L('renamed')) }
        if (who && who !== task.owner) { Object.assign(next, { owner: who, helping: null, doing: null }); told.push(L('gave it to %@', who)) }
        if (due !== undefined && +(due ?? 0) !== +(task.due ?? 0)) { next.due = due; told.push(due ? L('due %@', shortDay(due)) : L('removed the date')) }
        if (text('notes') !== undefined && text('notes') !== task.notes) { next.notes = text('notes'); told.push(L('notes')) }
        if (rhythm && (rhythm.repeatDays !== task.repeatDays || rhythm.repeatMonths !== task.repeatMonths)) { Object.assign(next, rhythm); told.push(rhythm.repeatMonths === 1 ? L('repeats every month') : rhythm.repeatMonths ? L('repeats every %lld months', rhythm.repeatMonths) : rhythm.repeatDays ? L('repeats every %lld days', rhythm.repeatDays) : L('no repeat')) }
        const duty = dutyID(), wish = helpWish(), why = text('why')
        if (duty !== undefined && duty !== (task.duty ?? null)) { next.duty = duty; told.push(duty ? L('responsibility %@', store.find('duty', duty).title) : L('no responsibility')) }
        if (wish && wish !== (task.help ?? 'show')) { next.help = wish; told.push({ show: L('no help needed'), ask: L('help is welcome'), own: L('%@ does it alone', next.owner ?? task.owner) }[wish]) }
        if (args.waiting != null && args.waiting !== !!task.waiting) { next.waiting = args.waiting ? now() : null; told.push(args.waiting ? L('waiting for a reply') : L('not waiting any more')) }
        if (args.doing != null && args.doing !== !!('doing' in next ? next.doing : task.doing)) { next.doing = args.doing || null; told.push(args.doing ? L('in progress') : L('not in progress')) }
        if (why !== undefined && why !== (task.why ?? '')) { next.why = why || null; told.push(L('why it matters')) }
        if (!told.length) return 'Nothing to change.'
        this.touch('task', task.id); Object.assign(task, next); this.say(L('Changed “%@”: %@', task.title, told.join(', ')))
        return 'Updated.'
      }
      case 'complete_task': {
        const task = find('task', 'task', 'task'), done = args.done ?? true, by = owner('by') ?? me
        if (!!task.completed === done) return done ? 'Already done.' : 'Already open.'
        this.touch('task', task.id)
        const before = new Set(board.tasks.map(t => t.id))
        if (!done) { store.reopen(task.id); this.say(L('Reopened “%@”', task.title)); return 'Done.' }
        store.complete(task, by, true)
        this.say(by === me ? L('Completed “%@”', task.title) : L('Completed “%@”, done by %@', task.title, by))
        const next = board.tasks.find(t => !before.has(t.id))
        if (!next) return 'Done.'
        this.touched.set('task' + next.id, { kind: 'task', id: next.id, index: 0, before: null })
        return `Done. It repeats, so the next one is ${this.ref('task', next.id)} due ${shortDay(next.due)}.`
      }
      case 'delete_task': { const task = find('task', 'task', 'task'); this.touch('task', task.id); board.tasks = board.tasks.filter(t => t !== task); this.say(L('Deleted task “%@”', task.title)); return 'Deleted.' }
      case 'edit_steps': {
        const task = find('task', 'task', 'task'), who = owner('add_owner') ?? task.owner, get = key => { const found = partOf(key, 'task'); return found?.[0] === task ? found[1] : fail(`No step ${key} in this task.`) }
        const [ticked, open, gone] = ['tick', 'untick', 'remove'].map(k => texts(k).map(get)), added = texts('add').filter(Boolean), told = []
        if (added.length) told.push(added.length === 1 ? L('added 1 step') : L('added %lld steps', added.length))
        if (ticked.length) told.push(L('ticked %lld', ticked.length)); if (open.length) told.push(L('unticked %lld', open.length)); if (gone.length) told.push(L('removed %lld', gone.length))
        if (!told.length) return 'Nothing to change.'
        this.touch('task', task.id)
        for (const s of ticked) Object.assign(s, { done: true, doneBy: me }); for (const s of open) Object.assign(s, { done: false, doneBy: null })
        task.steps = [...task.steps.filter(s => !gone.includes(s)), ...added.map(t => step(t, who))]
        this.say(L('Steps of “%@”: %@', task.title, told.join(', ')))
        return 'Updated.' + this.steps(task)
      }
      case 'create_list': {
        const title = need('title'), items = (args.items ?? []).map(item).filter(Boolean), list = newList(title, args.kind in LIST_KINDS ? args.kind : /pack/i.test(title) ? 'packing' : 'checklist', { pinned: !!args.pinned, items }), count = checksOf(list).length
        this.touch('list', list.id); board.lists.unshift(list)
        this.say(!count ? L('Created note “%@”', title) : count === 1 ? L('Created note “%@” with 1 item', title) : L('Created note “%@” with %lld items', title, count))
        return `Created ${this.ref('list', list.id)}.`
      }
      case 'update_list': {
        const list = find('list', 'list', 'note'), title = text('title') || list.title, pinned = args.pinned ?? list.pinned, archived = args.archived ?? !!list.archived
        if (title === list.title && pinned === list.pinned && archived === !!list.archived) return 'Nothing to change.'
        this.touch('list', list.id)
        if (title !== list.title) { const old = list.title; list.title = title; this.say(L('Renamed “%@” to “%@”', old, title)) }
        if (pinned !== list.pinned) { list.pinned = pinned; this.say(pinned ? L('Pinned “%@”', title) : L('Unpinned “%@”', title)) }
        if (archived !== !!list.archived) { list.archived = archived ? now() : null; this.say(archived ? L('Archived “%@”', title) : L('Moved “%@” back to Notes', title)) }
        return 'Updated.'
      }
      case 'delete_list': { const list = find('list', 'list', 'note'); this.touch('list', list.id); board.lists = board.lists.filter(l => l !== list); this.say(L('Deleted note “%@”', list.title)); return 'Deleted.' }
      case 'add_items': {
        const list = find('list', 'list', 'note'), items = (args.items ?? []).map(item).filter(Boolean)
        if (list.archived) fail(`“${list.title}” is archived. Make a new note, or move it back first with update_list and archived false.`)
        if (!items.length) fail('Give at least one item.')
        this.touch('list', list.id); list.items.push(...items); this.say(L('Added %@ to “%@”', names(items.map(called)), list.title))
        return `Added ${items.map(i => this.part('list', list.id, i.id)).join(', ')}.`
      }
      case 'update_items': {
        const told = []
        for (const c of args.changes ?? []) {
          const [list, i] = partOf(c.item, 'list') ?? fail(`No item ${c.item}. It may have been removed.`), was = JSON.stringify(i), checked = i.checked
          this.touch('list', list.id)
          if (c.title?.trim()) i.title = c.title.trim(); if (isCheck(i) && c.checked != null) i.checked = c.checked; if (i.table && c.table) i.table = c.table.map(r => r.map(String)); if (c.section != null) i.section = c.section.trim(); if (c.detail != null) i.detail = c.detail.trim()
          if (JSON.stringify(i) !== was) told.push(i.checked === checked ? L('edited %@ in “%@”', called(i), list.title) : i.checked ? L('checked %@ in “%@”', i.title, list.title) : L('unchecked %@ in “%@”', i.title, list.title))
        }
        if (!told.length) return 'Nothing to change.'
        this.say(upper(told.length > 4 ? L('%lld note items changed', told.length) : andList(told)))
        return `Updated ${told.length}.`
      }
      case 'remove_items': {
        const removed = new Map()
        for (const key of texts('items')) { const [list, i] = partOf(key, 'list') ?? fail(`No item ${key}. It may have been removed already.`); this.touch('list', list.id); list.items = list.items.filter(x => x !== i); removed.set(list.title, [...removed.get(list.title) ?? [], called(i)]) }
        for (const [title, gone] of removed) this.say(L('Removed %@ from “%@”', names(gone), title))
        return removed.size ? 'Removed.' : 'Nothing to remove.'
      }
      case 'create_routine': {
        const r = newRoutine(need('title'), need('room'), owner('owner') ?? me, { interval: clamp(args.interval_days, 1, 365) ?? 7, minutes: clamp(args.minutes, 5, 240) ?? 10, alternating: !!args.alternating, started: now(), days: weekdays('weekdays') ?? [], remind: clock('remind') ?? null, refill: !!args.refill, guide: guide(null) })
        this.touch('routine', r.id); board.routines.push(r); this.say(r.days.length ? L('Added routine “%@”: %@', r.title, spokenDays(r.days)) + (r.remind != null ? L(' at %@', spokenTime(r.remind)) : '') : r.interval === 1 ? L('Added routine “%@” every day', r.title) : L('Added routine “%@” every %lld days', r.title, r.interval))
        return `Created ${this.ref('routine', r.id)}.`
      }
      case 'update_routine': {
        const r = find('routine', 'routine', 'routine'), next = { title: text('title') || r.title, room: text('room') || r.room, owner: owner('owner') ?? r.owner, interval: clamp(args.interval_days, 1, 365) ?? r.interval, minutes: clamp(args.minutes, 5, 240) ?? r.minutes, alternating: args.alternating ?? r.alternating, days: r.days ?? [], remind: clock('remind'), refill: args.refill ?? !!r.refill, guide: guide(r.guide) }, paused = args.paused ?? r.paused, told = []
        const given = weekdays('weekdays')
        if (args.interval_days != null && !given?.length) next.days = []; else if (given) next.days = given
        if (next.remind === undefined) next.remind = r.remind ?? null
        if (next.owner !== r.owner) next.helping = null
        if (args.heavy != null && args.heavy !== aiHeavy(r)) next.heavy = args.heavy ? now() : null
        if (next.title !== r.title) told.push(L('renamed')); if (next.room !== r.room) told.push(L('room %@', next.room)); if (next.owner !== r.owner) told.push(L('%@’s turn next', next.owner)); if (next.days.length) { if (String(next.days) !== String(r.days ?? [])) told.push(spokenDays(next.days)) } else if (next.interval !== r.interval || r.days?.length) told.push(L('every %lld days', next.interval)); if (next.remind !== (r.remind ?? null)) told.push(next.remind != null ? L('reminder at %@', spokenTime(next.remind)) : L('no reminder')); if (next.refill !== !!r.refill) told.push(next.refill ? L('something that runs out') : L('an ordinary routine')); if ('heavy' in next) told.push(next.heavy ? L('heavy this week') : L('not heavy any more')); if (JSON.stringify(next.guide) !== JSON.stringify(r.guide ?? null)) told.push(L('how it’s done')); if (next.minutes !== r.minutes) told.push(L('%lld min', next.minutes)); if (next.alternating !== r.alternating) told.push(next.alternating ? L('alternates') : L('no alternating')); if (paused !== r.paused) told.push(paused ? L('paused') : L('resumed'))
        if (!told.length) return 'Nothing to change.'
        this.touch('routine', r.id); Object.assign(r, next); if (paused !== r.paused) pauseRoutine(r, paused); this.say(L('Changed routine “%@”: %@', r.title, told.join(', ')))
        return 'Updated.'
      }
      case 'finish_routine': { const r = find('routine', 'routine', 'routine'); this.touch('routine', r.id); store.finishRoutine(r); this.say(r.alternating ? L('Marked “%@” done, %@’s turn next', r.title, r.owner) : L('Marked “%@” done', r.title)); return 'Done.' }
      case 'delete_routine': { const r = find('routine', 'routine', 'routine'); this.touch('routine', r.id); board.routines = board.routines.filter(x => x !== r); this.say(L('Deleted routine “%@”', r.title)); return 'Deleted.' }
      case 'remember': { const m = newMemory(need('text'), `Ask Huushold · ${me}`, { topic: topic(args.topic), added: now() }); this.touch('memory', m.id); board.memories.push(m); this.say(L('Remembered: %@', m.text)); return `Saved as ${this.ref('memory', m.id)}.` }
      case 'update_memory': {
        const m = find('memory', 'memory', 'memory'), words = text('text') || m.text, about = topic(args.topic) ?? m.topic
        if (words === m.text && about === m.topic) return 'Nothing to change.'
        this.touch('memory', m.id); const changed = words !== m.text; Object.assign(m, { text: words, topic: about }); this.say(changed ? L('Updated memory: %@', m.text) : L('Filed “%@” under %@', m.text, about ?? ''))
        return 'Updated.'
      }
      case 'forget': { const m = find('memory', 'memory', 'memory'); this.touch('memory', m.id); board.memories = board.memories.filter(x => x !== m); this.say(L('Forgot: %@', m.text)); return 'Removed.' }
      case 'save_date': {
        const known = text('date') ? find('date', 'date', 'date') : null, d = known ? { ...known } : newDate('', 'other', '')
        if (args.kind in KINDS && (!known || args.kind !== d.kind)) Object.assign(d, { kind: args.kind, lead: KINDS[args.kind].lead, years: KINDS[args.kind].years })
        if (text('title')) d.title = text('title'); if (text('day')) { if (!dayDate(text('day'))) fail('Use YYYY-MM-DD for the day.'); d.day = text('day') }
        d.years = clamp(args.every_years, 0, 20) ?? d.years; d.lead = clamp(args.days_before, 1, 365) ?? d.lead; d.notes = text('notes') ?? d.notes
        if (!d.title || !d.day) fail('Give a title and a day.')
        this.touch('date', d.id); known ? Object.assign(known, d) : board.dates.push(d); this.say(known ? L('Changed the date “%@”', d.title) : L('Saved the date “%@”', d.title))
        return `Saved as ${this.ref('date', d.id)}.`
      }
      case 'delete_date': { const d = find('date', 'date', 'date'); this.touch('date', d.id); board.dates = board.dates.filter(x => x !== d); this.say(L('Deleted the date “%@”', d.title)); return 'Removed.' }
      case 'save_links': {
        const r = this.refs.get(need('to')), home = r && !r.part && ['task', 'list'].includes(r.kind) && store.find(r.kind, r.id) || fail(`No note ${args.to}. It may have been deleted.`), found = texts('pages').map(key => this.refs.get(key)?.value ?? webLink(key) ?? fail(`No page ${key}.`))
        if (!found.length) fail('Give at least one page.')
        this.touch(r.kind, r.id); for (const link of found) store.saveLink(link, r.kind, r.id); this.say(L('Saved %@ to “%@”', pages(found), home.title))
        return 'Saved.'
      }
      case 'remove_links': {
        const task = find('task', 'task', 'task'), gone = texts('pages').map(k => this.refs.get(k)?.value).filter(l => l && task.links.some(x => x.id === l.id))
        if (!gone.length) fail(`None of those are saved on ${task.title}.`)
        this.touch('task', task.id); for (const l of gone) store.removeLink(l.id, 'task', task.id); this.say(L('Removed %@ from “%@”', pages(gone), task.title))
        return 'Removed.'
      }
      case 'create_event': {
        const allDay = !!args.all_day, title = need('title'), start = moment(need('start')) ?? fail('Use YYYY-MM-DD for dates.'), last = moment(args.end)
        if (!allDay && !start.timed) fail('start needs a time, or set all_day. Ask the user what time it is if they didn’t say.')
        const from = allDay ? startOf(start.date) : start.date, end = allDay ? addDays(startOf(last?.date ?? from), 1) : last?.date ?? new Date(+from + 3600000)
        if (end <= from) fail('The event must end after it starts.')
        const id = uid(), event = { id, eventID: id, title, start: from, end, allDay, location: text('location') ?? '', guests: [], members: [me], calendar: 'Huushold', alert: args.alert_minutes ?? null, notes: text('notes') ?? '' }
        store.addedEvents.push(event); this.events.push(id); this.subject = { kind: 'event', id }
        const summary = `${fmt(from, 'full')}, ${eventTimes(event)}`
        this.say(L('Added “%@” to the calendar %@: %@', title, event.calendar, summary))
        return `Added ${this.ref('event', id)} to the calendar “${event.calendar}”: ${summary}.`
      }
      case 'save_responsibility': {
        const id = dutyID(), known = id && store.find('duty', id)
        if (!known) need('title')
        const d = { id: uid(), title: '', icon: 'person', owner: me, about: '', pieces: [], know: '', heavy: false, own: false, created: now(), ...known }
        d.title = text('title') || d.title; d.owner = owner('owner') ?? d.owner; if (AI_ICONS.includes(args.icon)) d.icon = args.icon
        d.about = text('about') ?? d.about; if (args.pieces) d.pieces = texts('pieces').filter(Boolean); d.know = text('know') ?? d.know; d.heavy = args.heavy ?? d.heavy; d.own = args.own ?? d.own
        if (known && JSON.stringify(known) === JSON.stringify(d)) return 'Nothing to change.'
        this.touch('duty', d.id); known ? Object.assign(known, d) : board.duties.push(d)
        this.say(known ? L('Changed the responsibility “%@”', d.title) : d.owner === me ? L('Added the responsibility “%@”', d.title) : L('Added the responsibility “%@” for %@', d.title, d.owner))
        return `Saved as ${this.ref('duty', d.id)}.`
      }
      case 'save_message': {
        const known = text('message') ? find('letter', 'message', 'message') : null
        if (known?.sent) fail('That message has been sent. Start a new one.')
        const l = { id: uid(), to: '', about: '', duty: null, by: me, text: '', editedBy: null, editedAt: null, look: null, ok: null, sent: null, sentBy: null, waiting: false, created: now(), ideas: [], old: [], ...known }, words = text('text')
        l.to = text('to') ?? l.to; l.about = text('about') ?? l.about; const duty = dutyID(); if (duty !== undefined) l.duty = duty
        const fresh = texts('ideas').filter(t => t && !l.ideas.some(i => same(i.text, t)))
        l.ideas = [...l.ideas, ...fresh.map(t => ({ id: uid(), who: me, text: t }))]
        if (words !== undefined && words !== l.text) {
          if (l.text) l.old = [...l.old, { id: uid(), text: l.text, who: l.editedBy ?? l.by, at: l.editedAt ?? l.created }]
          Object.assign(l, { text: words, editedBy: me, editedAt: now(), ok: null })
        }
        if (!known && !l.to && !l.about && !l.text && !l.ideas.length) fail('Tell who it’s for or what it says.')
        if (known && JSON.stringify(known) === JSON.stringify(l)) return 'Nothing to change.'
        this.touch('letter', l.id); known ? Object.assign(known, l) : board.letters.unshift(l)
        this.say(known ? L('Edited the message “%@”', nameOfLetter(l)) : L('Started the message “%@”', nameOfLetter(l)))
        return `Saved as ${this.ref('letter', l.id)}. It hasn’t been sent.`
      }
      case 'update_laundry': {
        const who = owner('owner'), known = board.laundry, told = []
        if (!known && !who) fail('The home’s laundry isn’t set up. Use a task for one turn, or give the owner who looks after the laundry from now on.')
        const l = known ? revive(known) : { owner: who, days: [], stage: 'none', ready: null, minutes: 120, hung: null, dries: 24, steps: Object.keys(AI_PARTS).map(id => ({ id, welcome: id !== 'wash', by: null })) }
        if (who && (!known || who !== l.owner)) { l.owner = who; told.push(L('%@ looks after it', who)) }
        const days = weekdays('days'), ready = clock('ready') ?? null
        if (days && String(days) !== String(l.days)) { l.days = days; told.push(days.length ? spokenDays(days) : L('no set days')) }
        const stage = text('stage') || (ready != null ? 'washing' : null)
        if (stage && !['none', 'washing', 'drying'].includes(stage)) fail(`Unknown stage ${stage}.`)
        if (stage && (stage !== l.stage || ready != null)) {
          l.stage = stage
          if (stage === 'washing') { let end = ready != null ? at(now(), Math.floor(ready / 60), ready % 60) : new Date(+now() + l.minutes * 60000); if (end <= now()) end = addDays(end, 1); Object.assign(l, { ready: end, hung: null }); told.push(L('machine done at %@', fmt(end, 'time'))) }
          if (stage === 'drying') { Object.assign(l, { ready: null, hung: now() }); told.push(L('drying')) }
          if (stage === 'none') { Object.assign(l, { ready: null, hung: null }); for (const s of l.steps) s.by = null; told.push(L('all put away')) }
        }
        const parts = texts('parts'), by = owner('by')
        if (!parts.length && (args.by != null || args.help != null)) fail('Give the parts it’s about.')
        for (const part of parts) {
          if (!AI_PARTS[part]) fail(`Unknown part ${part}.`)
          const s = l.steps.find(x => x.id === part)
          if (!s) continue
          if (args.by != null && (s.by ?? null) !== by) { s.by = by; told.push(`${AI_PARTS[part]()}: ${by ?? L('nobody yet')}`) }
          if (args.help != null && s.welcome !== args.help) { s.welcome = args.help; told.push(args.help ? L('help welcome: %@', AI_PARTS[part]()) : L('without help: %@', AI_PARTS[part]())) }
        }
        if (!told.length) return 'Nothing to change.'
        this.touch('laundry', 'laundry'); board.laundry = l; this.say(L('Laundry: %@', told.join(', ')))
        return 'Updated. Laundry: ' + this.laundry(l)
      }
      case 'say_week': {
        const found = key => texts(key).map(ref => { const r = this.refs.get(ref), x = ['duty', 'routine'].includes(r?.kind) && !r.part && store.find(r.kind, r.id); return x ? [r.kind, x] : fail(`${ref} isn’t a responsibility or a routine.`) })
        const marks = [...found('heavy').map(f => [...f, true]), ...found('lighter').map(f => [...f, false])], words = text('words'), old = board.weekNotes.filter(n => n.by === me).sort((a, b) => b.at - a.at)[0]
        let changed = false
        if (words === '' && old) { this.touch('week', old.id); board.weekNotes = board.weekNotes.filter(n => n !== old); this.say(L('Removed what you said about this week')); changed = true }
        if (words && (words !== old?.words || old.at < aiMonday(now()))) {
          const note = old ?? { id: uid(), by: me, words: '', at: now() }
          this.touch('week', note.id); Object.assign(note, { words, at: now() }); if (!old) board.weekNotes.push(note)
          this.say(L('This week for %@: %@', me, words)); changed = true
        }
        for (const [kind, x, on] of marks) {
          this.subject = null
          if (on === (kind === 'duty' ? x.heavy : aiHeavy(x))) continue
          this.touch(kind, x.id); x.heavy = kind === 'duty' ? on : on ? now() : null
          this.say(on ? L('“%@” is heavy this week', x.title) : L('“%@” isn’t heavy any more', x.title)); changed = true
        }
        return changed ? 'Saved.' : 'Nothing to change.'
      }
      case 'save_affair': {
        const known = text('affair') ? find('affair', 'affair', 'insurance, bill or contract') : null, group = ['insurance', 'bill', 'contract'].includes(args.group) ? args.group : known?.group
        if (!group) fail('Give the group: insurance, bill or contract.')
        const a = { id: uid(), title: '', company: '', price: null, yearly: false, due: null, owner: me, auto: false, notes: '', added: now(), ...known, group }
        a.title = text('title') || a.title; if (!a.title) fail('title is required.')
        a.owner = owner('owner') ?? a.owner; a.company = text('company') ?? a.company; if (args.price != null) a.price = args.price > 0 ? args.price : null; a.yearly = args.yearly ?? a.yearly
        const due = text('due'); if (due !== undefined) { if (due && !dayDate(due)) fail('Use YYYY-MM-DD for the day.'); a.due = due || null }
        a.auto = args.auto ?? a.auto; a.notes = text('notes') ?? a.notes
        if (known && Object.keys(a).every(k => a[k] === known[k])) return 'Nothing to change.'
        this.touch('affair', a.id); this.touch('date', a.id); saveAffair(store, a, known)
        this.say(known ? L('Changed the details of “%@”', a.title) : L('Saved the details of “%@”', a.title))
        return `Saved as ${this.ref('affair', a.id)}.`
      }
      case 'save_person_fact': {
        if (!this.detailsAllowed) fail(`The home hasn’t allowed the AI to use people’s facts. Save it with remember instead, and tell the user it can be allowed in Household › ${L('The home’s details')} with “${L('The AI may use these')}”.`)
        const name = need('person'), fact = need('name'), value = text('value') ?? fail('value is required.'), known = board.people.find(p => same(p.name, name)), old = known?.facts.find(f => same(f.name, fact))
        if (value ? old?.value === value : !old) return 'Nothing to change.'
        const p = known ?? { id: uid(), name, facts: [], added: now() }
        this.touch('person', p.id); if (!known) board.people.push(p)
        if (!value) p.facts = p.facts.filter(f => f !== old); else if (old) old.value = value; else p.facts.push({ id: uid(), name: fact, value })
        this.say(value ? L('Saved for %@: %@ %@', p.name, old?.name ?? fact, value) : L('Removed from %@’s details: %@', p.name, old.name))
        return 'Saved.'
      }
      case 'delete_record': {
        const ref = need('ref'), r = this.refs.get(ref), x = ['duty', 'letter', 'affair'].includes(r?.kind) && store.find(r.kind, r.id) || fail(`No ${ref} that can be deleted with this.`)
        this.touch(r.kind, x.id); const all = this.collection(r.kind); all.splice(all.indexOf(x), 1)
        if (r.kind === 'affair') { this.touch('date', x.id); board.dates = board.dates.filter(d => d.id !== x.id) }
        this.say(r.kind === 'duty' ? L('Deleted the responsibility “%@”', x.title) : r.kind === 'letter' ? L('Deleted the message “%@”', nameOfLetter(x)) : L('Deleted the details of “%@”', x.title))
        return 'Deleted.'
      }
      default: return fail(`Unknown tool ${name}.`)
    }
  }
}
