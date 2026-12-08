// Which interface language a screen shows: the person's own choice, or the
// language of the session on screen.
import { test, beforeEach } from 'node:test'
import assert from 'node:assert/strict'

// a stand-in for the browser's storage and <html> element, installed before
// the module reads them
const store = new Map()
globalThis.localStorage = {
  getItem: (key) => (store.has(key) ? store.get(key) : null),
  setItem: (key, value) => store.set(key, String(value)),
}
const root = { lang: '', dir: '' }
globalThis.document = { documentElement: root }

const { getLang, setLang, setSessionLang, subscribe } = await import('../src/lib/language.js')

beforeEach(() => {
  setSessionLang(null)
  setLang('he')
})

test('the default is Hebrew, right to left', () => {
  assert.equal(getLang(), 'he')
  assert.equal(root.lang, 'he')
  assert.equal(root.dir, 'rtl')
})

test('a session in English shows English on a Hebrew device', () => {
  setSessionLang('en')
  assert.equal(getLang(), 'en')
  assert.equal(root.dir, 'ltr')
})

test('a session in Hebrew shows Hebrew on an English device', () => {
  setLang('en')
  setSessionLang('he')
  assert.equal(getLang(), 'he')
  assert.equal(root.dir, 'rtl')
})

test("the session language is never saved as the device's own choice", () => {
  setSessionLang('en')
  assert.equal(store.get('ngg-lang'), 'he')
})

test("leaving the session brings back the device's own choice", () => {
  setSessionLang('en')
  setSessionLang(null)
  assert.equal(getLang(), 'he')
  assert.equal(root.dir, 'rtl')
})

test('a click on the switch overrides the session language and is saved', () => {
  setSessionLang('en')
  setLang('he')
  assert.equal(getLang(), 'he')
  assert.equal(store.get('ngg-lang'), 'he')
  // the host then changes the session's language: it applies again
  setSessionLang('en')
  assert.equal(getLang(), 'en')
})

test('a click on the language already shown changes nothing', () => {
  setSessionLang('en')
  setLang('en')
  assert.equal(store.get('ngg-lang'), 'he')
  setSessionLang(null)
  assert.equal(getLang(), 'he')
})

test('an unknown session language leaves the device language in place', () => {
  setLang('en')
  setSessionLang(undefined)
  assert.equal(getLang(), 'en')
  setSessionLang('fr')
  assert.equal(getLang(), 'en')
})

test('screens re-render only when the shown language changes', () => {
  let calls = 0
  const stop = subscribe(() => { calls++ })
  setSessionLang('he') // already Hebrew on screen
  assert.equal(calls, 0)
  setSessionLang('en')
  assert.equal(calls, 1)
  setSessionLang('en')
  assert.equal(calls, 1)
  stop()
})
