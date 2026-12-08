import { useI18n, setLang } from '../lib/i18n.js'

// The visible Hebrew/English switcher - a small segmented pill.
// onChange, when given, is called with the newly chosen language (the
// session setup screen uses it to set the participants' language as well).
export default function LanguageToggle({ onChange }) {
  const { lang } = useI18n()
  function choose(next) {
    if (next === lang) return
    setLang(next)
    onChange?.(next)
  }
  return (
    <div className="lang-toggle" role="group" aria-label="Interface language / שפת ממשק">
      <button
        type="button"
        lang="he"
        className={lang === 'he' ? 'active' : ''}
        aria-pressed={lang === 'he'}
        onClick={() => choose('he')}
      >
        עברית
      </button>
      <button
        type="button"
        lang="en"
        className={lang === 'en' ? 'active' : ''}
        aria-pressed={lang === 'en'}
        onClick={() => choose('en')}
      >
        English
      </button>
    </div>
  )
}
