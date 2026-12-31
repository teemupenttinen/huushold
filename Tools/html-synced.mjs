#!/usr/bin/env node
// Remembers which version of each Swift file html/ was last brought in step with, in Tools/html-synced.json.
//
//     node Tools/html-synced.mjs           lists the Swift files changed since then, and how
//     node Tools/html-synced.mjs --json    the same for Tools/claude-bridge.py
//     node Tools/html-synced.mjs --done    html/ now has these changes, or doesn't need them
//
// The versions are git's own hashes, so an earlier one can be shown as long as it was committed.
import { execFileSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('..', import.meta.url)), store = join(root, 'Tools/html-synced.json')

/// Every Swift file of the app, its widgets and its share extension, with its version now.
function versions() {
  const files = {}
  for (const folder of ['Huushold', 'HuusholdShare', 'HuusholdWidget']) for (const name of readdirSync(join(root, folder), { recursive: true }).map(n => `${folder}/${n.replaceAll('\\', '/')}`).filter(n => n.endsWith('.swift')).sort()) {
    const data = readFileSync(join(root, name))
    files[name] = createHash('sha1').update(`blob ${data.length}\0`).update(data).digest('hex')
  }
  return files
}
const synced = () => existsSync(store) ? JSON.parse(readFileSync(store, 'utf8')) : {}
export function pending() {
  const is = versions(), was = synced()
  return [...new Set([...Object.keys(is), ...Object.keys(was)])].filter(name => is[name] !== was[name]).sort()
}
/// The change to one file, or null when its earlier version was never committed.
function change(name, was) {
  if (!was) return 'New file.'
  if (!existsSync(join(root, name))) return 'Deleted.'
  let before
  try { before = execFileSync('git', ['cat-file', 'blob', was], { cwd: root, stdio: ['ignore', 'pipe', 'ignore'] }) } catch { return null }
  const folder = mkdtempSync(join(tmpdir(), 'huushold-synced-')), old = join(folder, 'before.swift')
  try {
    writeFileSync(old, before)
    // git exits with 1 when the files differ, which they do.
    try { execFileSync('git', ['diff', '--no-index', '--no-color', old, join(root, name)], { stdio: ['ignore', 'pipe', 'ignore'] }); return '' } catch (error) { return String(error.stdout).split('\n').filter(l => !/^(?:diff --git|index|---|\+\+\+) /.test(l)).join('\n').trim() || null }
  } finally { rmSync(folder, { recursive: true, force: true }) }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [mode] = process.argv.slice(2)
  if (mode === '--done') {
    writeFileSync(store, JSON.stringify(versions(), null, 1) + '\n')
    console.log('html/ is marked as in step with the app.')
  } else {
    const was = synced(), files = pending().map(name => ({ name, change: change(name, was[name]) }))
    if (mode === '--json') console.log(JSON.stringify({ versions: versions(), files }))
    else console.log(files.length ? files.map(f => `== ${f.name}\n${f.change ?? 'Changed. The earlier version isn’t in git, so compare the file with html/.'}`).join('\n\n') : 'No Swift file has changed since html/ was last in step.')
  }
}
