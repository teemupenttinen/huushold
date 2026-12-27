#!/usr/bin/env node
// Gathers html/ and the app's fonts into one folder that can be published as an artifact:
//
//     node Tools/html-artifact.mjs            writes .build/html-artifact
//
// The published copy answers with the mock AI, since it can't reach the bridge or OpenAI.
import { cpSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = join(dirname(fileURLToPath(import.meta.url)), '..'), out = join(root, '.build/html-artifact')
const change = (name, from, to) => { const path = join(out, name), text = readFileSync(path, 'utf8'); if (!text.includes(from)) throw new Error(`${name} no longer has ${from}`); writeFileSync(path, text.replaceAll(from, to)) }

rmSync(out, { recursive: true, force: true })
mkdirSync(out, { recursive: true })
cpSync(join(root, 'html'), out, { recursive: true })
for (const weight of [400, 500, 600, 700]) cpSync(join(root, `Huushold/Resources/DMSans${weight}.ttf`), join(out, `fonts/DMSans${weight}.ttf`))
cpSync(join(root, 'Huushold/Resources/dm-sans-LICENSE.txt'), join(out, 'fonts/dm-sans-LICENSE.txt'))
change('app.css', '../Huushold/Resources/', 'fonts/')
change('index.html', '<html lang="en">', '<html lang="en" data-published>')
console.log([...readdirSync(out), ...readdirSync(join(out, 'fonts')).map(f => 'fonts/' + f)].filter(f => f !== 'fonts').map(f => join(out, f)).join('\n'))
