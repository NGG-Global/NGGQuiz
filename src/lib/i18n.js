// Lightweight interface-language layer (Hebrew ⇄ English).
//
// The original Hebrew string doubles as the translation key: t('שמירה')
// returns the English dictionary entry when the interface language is
// English, and falls back to the Hebrew text itself when no entry exists.
// Parameterized strings use {name}-style placeholders:
//   t('נשארו {count} שניות', { count: 10 })
//
// Which language is on screen - the person's saved choice, or the language
// of the session being run - is decided in language.js and applied to
// <html> lang/dir, so the whole app (admin and player screens alike)
// follows it.
import { useEffect, useSyncExternalStore } from 'react'
import { EN } from './i18n.en.js'
import { getLang, setLang, setSessionLang, subscribe, isLang } from './language.js'

export { getLang, setLang }

// Translates a Hebrew UI string, with optional {placeholder} substitution.
export function t(he, params) {
  let out = getLang() === 'en' ? (EN[he] ?? he) : he
  if (params) {
    for (const [key, value] of Object.entries(params)) {
      out = out.split(`{${key}}`).join(String(value))
    }
  }
  return out
}

// Subscribes the component to language changes; returns { lang, setLang, t }.
export function useI18n() {
  const lang = useSyncExternalStore(subscribe, getLang)
  return { lang, setLang, t }
}

// Shows a session screen in the session's language (game_sessions.lang)
// while the screen is open. The language is applied when it first becomes
// known and again whenever the host changes it; in between, a click on the
// language switch is respected. Leaving the screen restores this device's
// own preference. A missing language (a session created before the column
// existed) leaves the device's preference in place.
export function useSessionLanguage(lang) {
  useEffect(() => {
    if (isLang(lang)) setSessionLang(lang)
  }, [lang])
  useEffect(() => () => setSessionLang(null), [])
}
