import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, readdirSync } from 'node:fs'

const root = new URL('../', import.meta.url)
const tamil = JSON.parse(readFileSync(new URL('../kocourt_shared/assets/i18n/player_ta.json', root), 'utf8'))
const lines = Object.assign({}, ...Object.values(tamil.lines))
const places = (s) => (s.match(/\{\d\}/g) || []).sort().join()

test('every line the website shows through t() has Tamil', () => {
  const missing = []
  for (const file of readdirSync(new URL('src/', root), { recursive: true }).filter((f) => /\.(vue|js)$/.test(f))) {
    const code = readFileSync(new URL(`src/${file}`, root), 'utf8').replace(/^\s*(\/\/|\/?\*).*$/gm, '')
    const calls = [...code.matchAll(/\bt\((?:'((?:[^'\\]|\\.)*)'|"([^"]*)")/g)].map((m) => (m[1] ?? m[2]).replaceAll("\\'", "'"))
    if (file.endsWith('refundTerms.js')) calls.push(...[...code.matchAll(/add\('([^']*)'/g)].map((m) => m[1]))
    for (const text of calls) if (!lines[text]) missing.push(`${file}: ${text}`)
  }
  assert.deepEqual(missing, [])
})

test('values stay in their places and no line is listed twice', () => {
  for (const [en, ta] of Object.entries(lines)) {
    assert.equal(places(ta), places(en), en)
    assert.match(ta, /[\u0b80-\u0bff]/, en)
  }
  const all = Object.values(tamil.lines).flatMap((section) => Object.keys(section))
  assert.equal(new Set(all).size, all.length)
})
