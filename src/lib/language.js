// Which interface language is on screen (Hebrew or English), kept apart
// from React so the rules below can be tested in Node.
//
// Two settings decide it:
//   preferred - this person's own choice from the language switch, kept in
//               localStorage between visits;
//   session   - the language of the session on screen (game_sessions.lang),
//               set from the host's interface language when the quiz starts.
//               It holds only while a session screen (setup, projector,
//               player) is open, and it is never saved, so a participant's
//               phone or the host's library keep their own preference.
// The session language wins over the preference. A click on the switch
// while a session is on screen wins over the session language, until the
// session's language itself changes.

const STORAGE_KEY = 'ngg-lang'

export const isLang = (value) => value === 'he' || value === 'en'

function readStored() {
  try {
    const stored = globalThis.localStorage?.getItem(STORAGE_KEY)
    return isLang(stored) ? stored : null
  } catch {
    return null // storage unavailable: stay on the default
  }
}

let preferred = readStored() ?? 'he'
let sessionLang = null
const listeners = new Set()

export function getLang() {
  return sessionLang ?? preferred
}

function applyToDocument(lang) {
  const root = globalThis.document?.documentElement
  if (!root) return
  root.lang = lang
  root.dir = lang === 'he' ? 'rtl' : 'ltr'
}
applyToDocument(getLang())

function update(change) {
  const before = getLang()
  change()
  const after = getLang()
  if (after === before) return
  applyToDocument(after)
  listeners.forEach((fn) => fn())
}

// The person's own choice: saved, and it sets aside the session language.
export function setLang(lang) {
  if (!isLang(lang) || lang === getLang()) return
  update(() => {
    preferred = lang
    sessionLang = null
  })
  try { globalThis.localStorage?.setItem(STORAGE_KEY, lang) } catch { /* ignore */ }
}

// The session's language, or null when no session is on screen any more
// (the person's own preference returns). Never saved.
export function setSessionLang(lang) {
  update(() => {
    sessionLang = isLang(lang) ? lang : null
  })
}

export function subscribe(fn) {
  listeners.add(fn)
  return () => listeners.delete(fn)
}
