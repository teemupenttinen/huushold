// A made-up AI for trying the app without a connection. It takes the place of the server, so its replies go through
// the same tools, cards, undo and errors as a real one. It recognises the questions in Mock.examples and a few more.
'use strict'

const Mock = {
  pause: 700,
  /// Questions to try, shown beside the phone. Each shows a different kind of answer.
  examples: () => LANG === 'fi' ? [
    ['Muutoksia ja Kumoa', 'Lisää maitoa ja leipää ruokaostoksiin'], ['Tehtävä ja muistutus', 'Muistuta minua huomenna klo 9.00 soittamaan hammaslääkärille'],
    ['Vastaus linkeillä', 'Mitä tänään on?'], ['Uusi muistio', 'Tee pakkauslista Osloon'], ['Taulukko', 'Jaa siivousvuorot'], ['Verkkohaku', 'Etsi Ellalle talvikengät, koko 27'],
    ['Kalenteri', 'Lisää kalenteriin vanhempainilta maanantaina klo 18.00'], ['Merkitse tehdyksi', 'Merkitse vasukeskustelu tehdyksi'], ['Poisto', 'Poista muistio Mummolareissu'],
    ['Muistutus toiselle', 'Muistuta Mikkoa huomenna klo 7.00 ottamaan lelu päiväkotiin'], ['Viikonpäivä', 'Imurointi lauantaisin kello kymmenen'], ['Pyykit', 'Mikon vuoro on viikata pyykit'],
    ['Vastuu', 'Mikko huolehtii hammaslääkäriajoista'], ['Raskas viikko', 'Tämä viikko on raskas, synttärit painaa'], ['Viesti yhdessä', 'Kirjoitetaan päiväkodille viesti torstaista'],
    ['Uusi vakuutus', 'Lisää kotivakuutus, joka päättyy 1.3.2027'], ['Vakuutukset', 'Mitä vakuutuksia meillä on ja milloin ne päättyvät?'], ['Ihmisen tiedot', 'Ellan kengänkoko on nyt 29'],
    ['Kodin muisti', 'Muista että Ella ei syö kalaa'], ['Pitkä vastaus', 'Anna ohje riisipuuroon'], ['Hidas, kokeile pysäyttää', 'Hidas vastaus'], ['Virhe', 'Näytä virhe'], ['Virhe kesken muutosten', 'Näytä virhe kesken muutosten'],
  ] : [
    ['Changes and Undo', 'Add milk and bread to groceries'], ['Task with a reminder', 'Remind me to call the dentist tomorrow at 9:00'],
    ['Answer with links', 'What’s on today?'], ['New note', 'Make a packing list for Oslo'], ['Table', 'Split the cleaning'], ['Web search', 'Find winter shoes for Ella, size 27'],
    ['Calendar', 'Add a parents’ evening to the calendar on Monday at 18:00'], ['Mark done', 'Mark the daycare meeting done'], ['Delete', 'Delete the note Weekend at Grandma’s'],
    ['Reminder for the other one', 'Remind Mikko tomorrow at 7:00 to take the toy to daycare'], ['Weekday', 'Vacuum every Saturday at ten'], ['Laundry', 'It’s Mikko’s turn to fold the laundry'],
    ['Responsibility', 'Mikko looks after the dentist appointments'], ['A heavy week', 'This week is heavy, the birthday weighs on me'], ['A message together', 'Let’s write the daycare a message about Thursday'],
    ['New insurance', 'Add home insurance that ends 2027-03-01'], ['Insurance', 'What insurance do we have and when does it end?'], ['About a person', 'Ella’s shoe size is now 29'],
    ['Household memory', 'Remember that Ella doesn’t eat fish'], ['Long answer', 'Give me a rice porridge recipe'], ['Slow, try Stop', 'Slow answer'], ['Error', 'Show an error'], ['Error halfway', 'Show an error halfway'],
  ],

  async respond(body, route, signal) {
    const wait = ms => new Promise((done, stop) => {
      if (signal?.aborted) { stop(new DOMException('Stopped', 'AbortError')); return }
      const timer = setTimeout(done, ms)
      signal?.addEventListener('abort', () => { clearTimeout(timer); stop(new DOMException('Stopped', 'AbortError')) }, { once: true })
    })
    await wait(this.pause)
    const { store } = route, message = text => ({ output: [{ type: 'message', role: 'assistant', content: [{ type: 'output_text', text }] }] })
    const form = body.text?.format.name
    if (form === 'emptied_head') return message(JSON.stringify(mockDump(body.input, store)))
    if (form) return message(JSON.stringify(form === 'suggestions' ? this.shared(body.input[0].content[0].text, store) : form === 'looking_ahead' ? this.ahead(body.input) : form === 'message' ? this.letter(body.input[0].content[0].text, store) : form === 'affair' ? this.affair(body.input[0].content[0].text, store) : this.finds()))

    const [{ text }, ...images] = body.input[0].content, [notes, question] = text.replace(/^Household notes:\n/, '').split(/\n\nRequest:\n(?=[^]*$)/)
    const results = body.input.filter(i => i.type === 'function_call_output').map(i => i.output), sorts = !body.instructions.includes(PROMPTS.agent) || [PROMPTS.capture, PROMPTS.spoken].some(p => body.instructions.includes(p.slice(0, 60)))
    if (/hidas|slow/i.test(question)) await wait(12000)
    const answer = this.answer({ q: question.toLowerCase(), question, notes, store, images, sorts, proposes: body.tools.some(t => t.name === 'propose_task_change'), done: results.length > 0, results })
    if (answer instanceof Error) throw answer
    if (typeof answer === 'string') return message(answer)
    return { output: answer.map(([name, args]) => ({ type: 'function_call', call_id: uid(), name, arguments: JSON.stringify(args) })) }
  },

  /// “soittamaan” said to the reminder is “Soita” in the task.
  task: text => upper(text.trim().replace(/^(soitta|osta|varaa|maksa|tilaa|hake)maan\b/i, (all, verb) => ({ soitta: 'soita', hake: 'hae' })[verb.toLowerCase()] ?? verb)),

  /// The reply in text, or the tools to use first as [name, arguments].
  answer({ q, question, notes, store, images, sorts, proposes, done, results }) {
    const fi = (finnish, english) => LANG === 'fi' ? finnish : english
    const records = [...notes.split('\n\nEarlier in this chat:')[0].matchAll(/^([tlrdoqa]\d+) “(.+?)”/gm)].map(([, ref, title]) => ({ ref, title })), of = letter => records.filter(r => r.ref[0] === letter)
    const words = text => text.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(w => w.length > 3).map(w => w.slice(0, 6))
    const asked = new Set(words(question)), named = letters => records.filter(r => letters.includes(r.ref[0]) && words(r.title).some(w => asked.has(w)))[0]
    const about = /opened this chat from (?:task|note) (\w+)/.exec(notes)?.[1], groceries = /^(l\d+) “.+?” groceries/m.exec(notes)?.[1]
    const failed = results.find(r => r.startsWith('Error')), finished = text => failed ? fi('Tämä ei onnistunut: ', 'That didn’t work: ') + failed.replace(/^Error: /, '') : text
    const when = findDate(question), due = when && (when.timed ? stamp(when.start) : dayText(when.start))

    // Failures
    if (/virhe|error/.test(q)) return /kesken|half/.test(q) && !done ? [['create_task', { title: fi('Osta kynttilöitä', 'Buy candles') }]] : new ChatFailure('unavailable')
    if (/raja|limit/.test(q)) return new ChatFailure('limit')
    if (/hidas|slow/.test(q)) return fi('Tämä vastaus kesti tarkoituksella.', 'This answer was slow on purpose.')

    const home = images.length ? null : this.home({ q, question, notes, store, done, of, finished, fi, when })
    if (home) return home

    // Quick capture and what was said are sorted into tasks, notes, events and memories.
    if (sorts || images.length) {
      if (done) return finished(fi('Lisäsin nämä.', 'I added these.'))
      const calls = [], drafts = question === 'Handle what the photos ask for.' ? [] : spokenDrafts(question, store)
      for (const d of drafts) {
        const day = d.date && (d.timed ? stamp(d.date) : dayText(d.date))
        if (d.kind === 'memory') calls.push(['remember', { text: d.title }]); else if (d.kind !== 'task' && groceries) { const last = calls.find(c => c[0] === 'add_items'); last ? last[1].items.push({ title: d.title }) : calls.push(['add_items', { list: groceries, items: [{ title: d.title }] }]) } else calls.push(['create_task', { title: this.task(d.title), ...(day ? { due: day } : {}) }])
      }
      if (images.length) calls.push(['create_task', { title: fi('Palauta kuvan lomake', 'Return the form in the photo'), due: dayText(addDays(now(), 6)) }])
      return calls.length ? calls : fi('Kerro, mitä lisään.', 'Tell me what to add.')
    }

    // A task’s discussion offers a card to approve.
    if (proposes && about && /step|vaihe|break|deadline|\bdue\b|määrä|siirrä|move/.test(q)) return done ? finished(fi('Tässä ehdotus. Mitään ei muutu ennen kuin hyväksyt sen.', 'Here’s a draft. Nothing changes until you accept it.')) : [['propose_task_change', { task: about, ...(/step|vaihe|break/.test(q) ? { steps: fi(['Ehdota kahta aikaa', 'Lisää tapaaminen kalenteriin'], ['Suggest two times', 'Add the meeting to the calendar']) } : { due: due ?? stamp(at(addDays(now(), 2), 9)) }) }]]
    if (/email|sähköposti|luonnos|draft/.test(q)) return fi('Hei,\n\nSopisiko tapaaminen ensi viikon tiistaina klo 15 tai keskiviikkona klo 9?\n\nTerveisin\n', 'Hi,\n\nWould Tuesday at 15:00 or Wednesday at 9:00 next week suit you?\n\nThanks,\n') + store.me

    if (/etsi|\bfind\b|search|verkosta/.test(q)) {
      if (!done) return [['search_web', { request: question, marketplace_words: fi('talvikengät 27', 'winter shoes 27') }]]
      return [fi('Uutena edullisin on Kuoma. Käytettynä pääset selvästi halvemmalla.', 'Kuoma is the cheapest new. Used ones cost clearly less.'), ...[...results.join('\n').matchAll(/^(w\d+) /gm)].map(m => `- [[${m[1]}]]`)].join('\n')
    }
    if (/\bsave\b|tallenna/.test(q)) {
      const pages = [...new Set([...(notes.split('\n\nEarlier in this chat:')[1] ?? '').matchAll(/^\s+(w\d+) /gm)].map(m => m[1]))], to = named('tl')?.ref ?? about ?? of('t')[0]?.ref
      if (pages.length && to) return done ? finished(fi(`Tallensin linkit: [[${to}]]`, `Saved the links: [[${to}]]`)) : [['save_links', { to, pages }]]
    }
    if (/muista,? että|remember that/.test(q)) return done ? finished(fi('Muistan tämän jatkossa.', 'I’ll keep that in mind.')) : [['remember', { text: upper(question.replace(/^.*?(?:muista,? että|remember that)\s+/i, '')) }]]
    if (/merkitse|\bmark\b|\bfinish|valmis/.test(q)) {
      const it = named('tr') ?? records.find(r => r.ref === about && r.ref[0] === 't')
      if (!it) return fi('Minkä merkitsen tehdyksi?', 'Which one should I mark done?')
      return done ? finished(fi('Merkitsin tehdyksi. Hyvin hoidettu!', 'Marked as done. Nice work!')) : [it.ref[0] === 't' ? ['complete_task', { task: it.ref, done: true }] : ['finish_routine', { routine: it.ref }]]
    }
    if (/^\s*(?:poista|delete|remove)/.test(q)) {
      if (done) return finished(fi('Poistin sen. Voit vielä kumota.', 'Deleted. You can still undo it.'))
      const it = named('tlrd')
      return it ? [[{ t: 'delete_task', l: 'delete_list', r: 'delete_routine', d: 'delete_date' }[it.ref[0]], { [{ t: 'task', l: 'list', r: 'routine', d: 'date' }[it.ref[0]]]: it.ref }]] : fi('Minkä poistan?', 'Which one should I delete?')
    }
    if (/kalenteriin|to (?:the|my) calendar/.test(q)) {
      if (done) return finished(fi('Lisäsin sen kalenteriin.', 'It’s in the calendar.'))
      if (!when?.timed) return fi('Mihin aikaan?', 'What time?')
      return [['create_event', { title: upper(when.rest.replace(/lisää|kalenteriin|^add (?:an? )?|to (?:the|my) calendar|\s+(?:on|at)\s*$/gi, ' ').replace(/\s+/g, ' ').replace(/ on$/i, '').trim()), start: stamp(when.start), ...(when.end ? { end: stamp(when.end) } : {}) }]]
    }
    if (/pakkauslista|packing list/.test(q)) {
      const place = /(?:for|to)\s+(?!me\b)([\p{L} ]+?)[.!?]?$/iu.exec(question)?.[1] ?? /pakkauslista\s+(\p{L}+)/iu.exec(question)?.[1], title = place ? fi(`Pakkauslista ${place}`, `Packing for ${place}`) : fi('Pakkauslista', 'Packing list')
      if (done) return finished(fi('Tein pakkauslistan. Muistin myös autolaturin.', 'I made the packing list, and remembered the car charger.'))
      return [['create_list', { title, kind: 'packing', items: fi([['Passit', 'Tärkeimmät'], ['Laturit', 'Tärkeimmät'], ['Autolaturi', 'Auto'], ['Ellan peitto', 'Ella'], ['Villasukat', 'Ella']], [['Passports', 'Essentials'], ['Chargers', 'Essentials'], ['Car charger', 'Car'], ['Ella’s blanket', 'Ella'], ['Wool socks', 'Ella']]).map(([name, section]) => ({ title: name, section })) }]]
    }
    if (/siivous|cleaning|\bvuorot/.test(q)) {
      const half = store.board.routines.map((r, i) => `| ${r.title} | ${i % 2 ? store.partner : store.me} | ${r.minutes} min |`)
      return fi('Näin työ jakautuu suunnilleen tasan:', 'This splits the work about evenly:') + `\n\n| ${fi('Rutiini', 'Routine')} | ${fi('Kuka', 'Who')} | ${fi('Kesto', 'Time')} |\n|---|---|---|\n${half.join('\n')}`
    }
    if (/ohje|resepti|recipe|how to/.test(q)) return fi(
      '## Riisipuuro\nNeljälle, noin 50 minuuttia.\n\n1. Keitä 2 dl vettä ja ripaus suolaa.\n2. Lisää 2 dl puuroriisiä. Keitä, kunnes vesi on imeytynyt.\n3. Kaada joukkoon 1 litra maitoa vähän kerrallaan.\n4. Hauduta kannen alla **40 minuuttia**. Sekoita välillä.\n\n## Tarjoiluun\n- kanelia ja sokeria\n- voisilmä\n- yksi manteli onnekkaalle\n\nLisäänkö ainekset ruokaostoksiin?',
      '## Rice porridge\nServes four, about 50 minutes.\n\n1. Boil 2 dl of water with a pinch of salt.\n2. Add 2 dl of porridge rice and cook until the water is gone.\n3. Pour in 1 litre of milk, a little at a time.\n4. Simmer under a lid for **40 minutes**, stirring now and then.\n\n## To serve\n- cinnamon and sugar\n- a knob of butter\n- one almond for the lucky one\n\nShould I add the ingredients to groceries?')
    if (/muistuta|remind|luo tehtävä|create (?:a )?task/.test(q)) {
      if (done) return finished(due ? fi('Lisäsin tehtävän. iPhone muistuttaa ajallaan.', 'Added the task. Your iPhone will remind you.') : fi('Lisäsin tehtävän.', 'Added the task.'))
      return [['create_task', { title: this.task((when?.rest || question).replace(/^(?:muistuta minua|remind me to|luo tehtävä|create (?:a )?task)\s*:?\s*/i, '').replace(/\s+(?:at|on|klo)$/i, '').trim()), ...(due ? { due } : {}) }]]
    }
    const add = /^(?:osta|lisää|buy|add)\s+(.+?)[.!]?$/i.exec(question.trim())
    if (add) {
      const list = named('l')?.ref ?? (about?.[0] === 'l' ? about : groceries)
      const items = add[1].replace(/\s+(?:to|on)\s+(?:the\s+)?[^,]*$/i, '').replace(/\s+\S*(?:listaan|ostoksiin|muistioon|listalle|ostoslistalle)$/i, '').split(/,|\s+(?:ja|and)\s+/).map(t => t.trim()).filter(Boolean)
      if (list && items.length) return done ? finished(fi(`Lisäsin: [[${list}]]`, `Added to [[${list}]]`)) : [['add_items', { list, items: items.map(t => ({ title: upper(t) })) }]]
    }

    // What’s going on, from what the household really has now.
    if (about?.[0] === 'l' && /left|jäljellä|puuttu|pakkaa|missing|schedule|aikatau/.test(q)) {
      const open = [...notes.matchAll(new RegExp(`^  ${about}\\.\\d+ \\[ \\] (.+?)(?: · .*)?$`, 'gm'))].map(m => '- ' + m[1])
      return open.length ? fi('Vielä jäljellä:', 'Still left:') + '\n' + open.slice(0, 15).join('\n') : fi('Kaikki on valmista.', 'Everything is done.')
    }
    if (/tänään|päiv|today|jäljellä|left|schedule|aikatau/.test(q)) {
      const today = [...notes.matchAll(/^(e\d+) \w+, (\w+ \d+) (\S+) /gm)].filter(m => m[2] === english(now(), { month: 'short', day: 'numeric' })).map(m => `- ${m[3]} [[${m[1]}]]`), open = [...(notes.split('\nOpen tasks:')[1] ?? '').split('\n\n')[0].matchAll(/^(t\d+) /gm)].map(m => `- [[${m[1]}]]`), rows = [...notes.matchAll(/^(r\d+) .* · due now$/gm)].map(m => `- [[${m[1]}]]`)
      return [[fi('**Kalenterissa**', '**In the calendar**'), today], [fi('**Tehtävät**', '**Tasks**'), open], [fi('**Siivous**', '**Cleaning**'), rows]].filter(p => p[1].length).map(([title, list]) => [title, ...list].join('\n')).join('\n\n') || fi('Tänään ei ole mitään.', 'Nothing today.')
    }
    if (done) return finished(L('Done.'))
    return fi('Olen esimerkkitekoäly, enkä osaa vastata tähän. Kokeile näitä:\n', 'I’m a mock AI and can’t answer that. Try one of these:\n') + this.examples().slice(0, 6).map(([, text]) => '- ' + text).join('\n')
  },

  /// Responsibilities, messages, laundry, the week, insurance and people.
  home({ q, question, notes, store, done, of, finished, fi, when }) {
    const two = [store.me, store.partner], whose = two.find(n => q.split(/[^\p{L}]+/u).some(w => w.startsWith(n.toLowerCase().slice(0, 3)))), to = /^(?:muistuta|remind)\s+(\p{L}+)/iu.exec(question)?.[1], other = to && two.find(n => to.toLowerCase().startsWith(n.toLowerCase()))
    if (other && when) {
      const title = when.rest.replace(/^(?:muistuta|remind)\s+\p{L}+\s*/iu, '').replace(/^(?:at|to)\s+/i, '').replace(/^ottamaan\b/i, 'ota').replace(/\s+(?:at|klo)$/i, '').trim()
      return done ? finished(fi(`Lisäsin tehtävän. ${other} saa muistutuksen ajallaan.`, `Added it. ${other} gets the reminder in time.`)) : [['create_task', { title: upper(title), owner: other, due: when.timed ? stamp(when.start) : dayText(when.start) }]]
    }
    const chore = spokenRoutine(question)
    if (chore) return done ? finished(fi('Lisäsin rutiinin.', 'Added the routine.')) : [['create_routine', { title: chore.title, room: L('Whole home'), weekdays: chore.days.map(d => WEEKDAY_KEYS[d]), ...(chore.remind != null && { remind: aiClock(chore.remind) }) }]]
    if (/pyyk|laundry/.test(q) && whose) {
      if (done) return finished(fi('Selvä, merkitsin sen.', 'Done, I noted it.'))
      const part = /viik|fold/.test(q) ? 'fold' : /ripust|hang/.test(q) ? 'hang' : /kaap|away/.test(q) ? 'away' : 'wash'
      return [/^Laundry: /m.test(notes) ? ['update_laundry', { parts: [part], by: whose }] : ['create_task', { title: { fold: fi('Viikkaa pyykit', 'Fold the laundry'), hang: fi('Ripusta pyykit', 'Hang up the laundry'), away: fi('Vie pyykit kaappeihin', 'Put the laundry away'), wash: fi('Pese pyykit', 'Do the laundry') }[part], owner: whose }]]
    }
    if (/raskas|heavy/.test(q)) {
      const party = /synt|juhl|birthday|party/.test(q) && of('o').find(r => /juhl|synt|part|birthday/i.test(r.title))?.ref
      return done ? finished(fi('Kirjasin sen tälle viikolle. Siirretäänkö jotain ensi viikkoon?', 'I noted it for this week. Shall we move something to next week?')) : [['say_week', { words: question.replace(/[.!]+$/, ''), ...(party && { heavy: [party] }) }]]
    }
    if (/viesti\b|\bmessage\b/.test(q) && /kirjoit|write/.test(q)) {
      if (done) return finished(fi('Aloitin viestin. Lisätkää siihen kumpikin omat asianne. Lähetätte sen itse.', 'I started the message. You can both add to it, and then send it yourselves.'))
      const duty = of('o').find(r => /päiväko|daycare/i.test(r.title))?.ref
      return [['save_message', { to: fi('Päiväkoti', 'Daycare'), about: fi('Torstai', 'Thursday'), ...(duty && { responsibility: duty }), text: fi('Hei,\n\ntorstaina Ella haetaan jo kello 14.\n\nTerveisin\n', 'Hi,\n\nOn Thursday we’ll pick Ella up already at 14:00.\n\nBest regards,\n') + two.join(fi(' ja ', ' and ')) }]]
    }
    if (/vakuutu|insurance/.test(q)) {
      if (/^(?:lisää|add)/.test(q)) return done ? finished(fi('Tallensin sen kodin tietoihin. Muistutan kuukautta ennen.', 'It’s in the home’s details. I’ll bring it up a month before.')) : [['save_affair', { group: 'insurance', title: fi('Kotivakuutus', 'Home insurance'), ...(when && { due: dayText(when.start) }) }]]
      const rows = [...notes.matchAll(/^(a\d+) “.+?”(?: · ends or renews (\S+))?/gm)].map(([, ref, due]) => `- [[${ref}]]${due ? ', ' + fmt(dayDate(due), 'shortYear') : ''}`)
      return rows.length ? [fi('Nämä löytyvät kodin tiedoista:', 'These are in the home’s details:'), ...rows].join('\n') : fi('Kodin tiedoissa ei ole vielä vakuutuksia.', 'There’s no insurance in the home’s details yet.')
    }
    const size = /^(\p{L}+?)(?:n|’s|'s)\s+(kengänkoko|shoe size)\s+(?:on|is)\s+(?:nyt\s+|now\s+)?(\d+)/iu.exec(question)
    if (size) return done ? finished(fi('Tallensin uuden koon.', 'I saved the new size.')) : [/^Facts about people:/m.test(notes) ? ['save_person_fact', { person: size[1], name: upper(size[2]), value: size[3] }] : ['remember', { text: question.replace(/[.!]+$/, ''), topic: fi('Lapset', 'Kids') }]]
    const keeps = /^(\p{L}+)\s+(?:huolehtii|looks after)\s+(?:the\s+)?(.+?)[.!]?$/iu.exec(question), keeper = keeps && two.find(n => same(n, keeps[1]))
    if (keeper) return done ? finished(fi('Lisäsin vastuun.', 'Added the responsibility.')) : [['save_responsibility', { title: upper(keeps[2].replace(/ajoista$/, 'ajat')), owner: keeper }]]
    return null
  },

  finds: () => ({ answer: LANG === 'fi' ? 'Kaksi sopivaa löytyi.' : 'Two good ones.', finds: sampleLinks().map(l => ({ title: l.title, url: l.id, price: l.price, details: l.detail, note: l.note, checked: true })) }),
  letter(text, store) {
    const [, work] = /^Do: (.*)/.exec(text), ideas = [...text.matchAll(/^- (.+?): (.*)/gm)].map(([, who, text]) => ({ who, text }))
    return { text: letterWork(work, { ideas, text: text.split('\nText:\n')[1] ?? '' }, namesOf(store)) }
  },
  shared(text, store) {
    const [, title = '', body] = /Shared with Huushold:\n(?:Title: (.*)\n)?([^]*)/.exec(text)
    return { suggestions: sharedDrafts({ title, text: body }, store.me).map(d => ({ kind: d.kind, title: d.title.replace(/ is$/, ''), start: d.date ? d.timed ? stamp(d.date) : dayText(d.date) : '', end: d.end ? stamp(d.end) : '', location: '', owner: store.me, notes: d.notes })) }
  },
  affair(text, store) {
    const found = findAffair(text.split('Text on the paper:\n')[1], store.me)
    return { kind: found?.group ?? 'bill', title: found?.title ?? '', company: found?.company ?? '', price: found?.price ? String(found.price) : '', per: found?.yearly ? 'year' : 'month', end: found?.due ?? '', automatic: !!found?.auto, notes: (found?.notes ?? '').replace('\n', '. ') }
  },
  ahead(text) {
    const fi = (finnish, english) => LANG === 'fi' ? finnish : english, ref = pattern => new RegExp(`^(\\w+) .*${pattern}`, 'm').exec(text)?.[1]
    const entry = (ref, message, more) => ({ ref, date: '', message, task: '', by: '', owner: '', steps: [], options: [], ...more }), change = (change, ref, more) => ({ change, ref, title: '', owner: '', due: '', items: [], days: 0, ...more })
    const list = ref(' groceries'), birthday = /^(x\d+) .* · birthday/m.exec(text)?.[1], car = /^(x\d+) .* · inspection/m.exec(text)?.[1], task = /\nOpen tasks:\n(t\d+) /.exec(text)?.[1], partner = /Partner: (.+?)\.$/m.exec(text)?.[1] ?? '', soon = dayText(addDays(now(), 1))
    return { covered: [], suggestions: [
      list && entry(list, fi('Aattona on riisipuuroa, mutta ostoslistalla ei ole puuroriisiä.', 'There’s rice porridge on Christmas Eve, but no porridge rice on the shopping list.'), { options: [{ changes: [change('add_items', list, { items: fi(['Puuroriisiä', 'Kanelia'], ['Porridge rice', 'Cinnamon']) })] }] }),
      task && entry(task, fi('Vasukeskustelu on yhä varaamatta, ja tämä päivä on täynnä.', 'The daycare meeting still isn’t booked, and today is full.'), { options: [{ changes: [change('move_task', task, { due: soon })] }, { changes: [change('give_task', task, { owner: partner })] }] }),
      birthday && entry(birthday, fi('Ella täyttää 8 kolmen viikon päästä. Lahja puuttuu vielä.', 'Ella turns 8 in three weeks, and there’s no gift yet.'), { task: fi('Osta Ellan lahja', 'Buy Ella’s gift'), steps: fi(['Kysy mummolta ideoita', 'Tilaa lahja'], ['Ask Grandma for ideas', 'Order the gift']) }),
      car && entry(car, fi('Auton katsastus lähestyy, eikä aikaa ole varattu.', 'The car inspection is coming up and isn’t booked.'), { task: fi('Varaa auton katsastus', 'Book the car inspection') }),
    ].filter(Boolean) }
  },
}
