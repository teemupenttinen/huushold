#!/usr/bin/env node
// Writes html/strings.js from the app's text catalog and html/prompts.js from the Swift sources,
// so the HTML says what the app says and asks the AI what the app asks.
//   node Tools/html-strings.mjs
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('..', import.meta.url))
const read = path => readFileSync(root + path, 'utf8')

export function buildStrings() {
  const catalog = JSON.parse(read('Huushold/Localizable.xcstrings')).strings
  const lines = Object.keys(catalog).sort().map(key => {
    const unit = language => catalog[key].localizations?.[language]?.stringUnit?.value
    const fi = unit('fi') ?? null, en = unit('en')
    // English only when it isn't the key itself.
    return `${JSON.stringify(key)}:${JSON.stringify(en && en !== key ? [fi, en] : fi)}`
  })
  return '// Made from Huushold/Localizable.xcstrings by Tools/html-strings.mjs. Don’t edit by hand.\n'
    + `window.STRINGS = {\n${lines.join(',\n')}\n}\n`
}

/// The first """ text """ after a marker. An \(expression) stays as {{expression}} for ai.js to fill in.
function text(source, marker) {
  const from = source.indexOf(marker)
  if (from < 0) throw new Error(`No “${marker}” in the Swift source. Update Tools/html-strings.mjs.`)
  const start = source.indexOf('"""', from) + 3, end = source.indexOf('"""', start)
  const raw = source.slice(source.indexOf('\n', start) + 1, end), indent = /[ \t]*$/.exec(raw)[0]
  return raw.slice(0, raw.length - indent.length - 1).split('\n').map(l => l.startsWith(indent) ? l.slice(indent.length) : l.trimStart()).join('\n')
    .replace(/\\\n/g, '').replace(/\\\(([^()]*(?:\([^()]*\)[^()]*)*)\)/g, '{{$1}}').replace(/\\"/g, '"')
}
/// The first "text" after a marker.
const line = (source, marker) => JSON.parse(/"(?:\\.|[^"\\])*"/.exec(source.slice(source.indexOf(marker) + marker.length))[0].replace(/\\\(([^()]*)\)/g, '{{$1}}'))

/// The tool definitions are Swift literals: [ "a": b ] is a dictionary and [ a, b ] an array.
function literal(source, names) {
  let at = 0
  const space = () => { while (/\s/.test(source[at] ?? '') || source.startsWith('//', at)) at = source.startsWith('//', at) ? source.indexOf('\n', at) : at + 1 }
  const take = token => { space(); if (!source.startsWith(token, at)) return false; at += token.length; return true }
  function value() {
    space()
    let found
    const rest = source.slice(at), string = /^"(?:\\.|[^"\\])*"/.exec(rest), number = /^\d+/.exec(rest), word = /^[A-Za-z][\w.]*(?:\(\\\.rawValue\))?/.exec(rest)
    if (take('[')) found = list()
    else if (string) { at += string[0].length; found = JSON.parse(string[0]) } else if (number) { at += number[0].length; found = +number[0] } else if (word) {
      at += word[0].length
      if (word[0] === 'tool') { take('('); const [name, description, properties, required] = list(')'); found = { type: 'function', name, description, parameters: { type: 'object', properties, required, additionalProperties: false } } }
      else if (word[0] in names) found = names[word[0]]
      else throw new Error(`Can’t read “${word[0]}” in the tools. Update Tools/html-strings.mjs.`)
    } else throw new Error('Can’t read the tools at: ' + rest.slice(0, 80))
    space()
    if (/^as \[/.test(source.slice(at))) at = source.indexOf(']', at) + 1
    return found
  }
  function list(close = ']') {
    if (take(':')) { take(close); return {} }
    const items = [], pairs = {}
    let keyed = false
    while (!take(close)) {
      const first = value()
      if (take(':')) { keyed = true; pairs[first] = value() } else items.push(first)
      take(',')
    }
    return keyed ? pairs : items
  }
  return value()
}

export function buildPrompts() {
  const client = read('Huushold/Ask/AgentClient.swift'), agent = read('Huushold/Ask/Agent.swift'), web = read('Huushold/Ask/WebSearch.swift')
  const cases = (path, name) => { const source = read(path); return /case (.+)/.exec(source.slice(source.indexOf(`enum ${name}:`)))[1].split(',').map(c => c.trim()) }
  const names = {
    true: true, false: false,
    'ListKind.allCases.map(\\.rawValue)': cases('Huushold/Core/Models.swift', 'ListKind'),
    'KeyDate.Kind.allCases.map(\\.rawValue)': cases('Huushold/Core/KeyDate.swift', 'Kind'),
    'EventDraft.Repeat.allCases.map(\\.rawValue)': cases('Huushold/Core/EventDraft.swift', 'Repeat'),
  }
  const tools = ['recordTools', 'homeTools'].flatMap(name => {
    const start = agent.indexOf(`static let ${name}: [[String: Any]] = {`), block = agent.slice(start, agent.indexOf('}()', start)), known = { ...names }
    for (const m of block.matchAll(/let (\w+): \[String: Any\] = /g)) known[m[1]] = literal(block.slice(m.index + m[0].length), known)
    return literal(block.slice(block.indexOf('return [') + 7), known)
  })
  const proposal = literal(agent.slice(agent.indexOf('static let proposalTool = ') + 26), { ...names, text: { type: 'string' } })
  const prompts = {
    agent: text(client, 'static let agentInstructions'), sorting: text(client, 'private static let sorting'), capture: line(client, 'case .capture:'), spoken: text(client, 'case .spoken:'),
    proposals: text(client, 'let proposals ='), search: text(web, '"instructions":'), ahead: text(read('Huushold/Ask/AheadWriter.swift'), 'static func instructions'), shared: text(read('Huushold/Ask/SharedSuggestions.swift'), '"instructions":'),
    affair: text(read('Huushold/Ask/AffairReader.swift'), '"instructions":'),
    letter: text(read('Huushold/Ask/LetterWriter.swift'), 'static let instructions'),
    dump: text(read('Huushold/Ask/DumpSorter.swift'), 'static func instructions'),
    model: line(read('Huushold/Identity/OpenAIKey.swift'), 'static let suggestedModel ='), proposal, tools,
  }
  return '// Made from Huushold/Ask/*.swift by Tools/html-strings.mjs. Don’t edit by hand.\n' + `window.PROMPTS = ${JSON.stringify(prompts, null, 1)}\n`
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  writeFileSync(root + 'html/strings.js', buildStrings())
  writeFileSync(root + 'html/prompts.js', buildPrompts())
  console.log('Wrote html/strings.js and html/prompts.js')
}
