import { useEffect, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import QRCode from 'qrcode'
import { supabase } from '../supabaseClient'
import { hostLink, playLink } from '../lib/links'
import { useI18n, useSessionLanguage } from '../lib/i18n.js'
import LanguageToggle from '../components/LanguageToggle.jsx'

function CopyField({ label, value }) {
  const { t } = useI18n()
  const [copied, setCopied] = useState(false)
  async function copy() {
    try {
      await navigator.clipboard.writeText(value)
      setCopied(true)
      setTimeout(() => setCopied(false), 2000)
    } catch {
      /* clipboard unavailable - user can select manually */
    }
  }
  return (
    <div className="copy-field">
      <span className="copy-label">{label}</span>
      <input readOnly value={value} dir="ltr" onFocus={(e) => e.target.select()} />
      <button className="btn" onClick={copy}>{copied ? t('הועתק ✓') : t('העתקה')}</button>
    </div>
  )
}

export default function RunSetup() {
  const { t } = useI18n()
  const { sessionId } = useParams()
  const navigate = useNavigate()
  const [session, setSession] = useState(null)
  const [quiz, setQuiz] = useState(null)
  const [qr, setQr] = useState('')
  const [error, setError] = useState('')
  const [langError, setLangError] = useState('')

  // this screen, like the projector and the phones, shows the session's language
  useSessionLanguage(session?.lang)

  useEffect(() => {
    let cancelled = false
    async function load() {
      const { data, error } = await supabase
        .from('game_sessions')
        // '*' rather than a column list: a database that predates a column
        // (game_sessions.lang) still answers
        .select('*, quizzes(title, subtitle)')
        .eq('id', sessionId)
        .single()
      if (cancelled) return
      if (error || !data) {
        setError(t('המפגש לא נמצא.'))
        return
      }
      setSession(data)
      setQuiz(data.quizzes)
      QRCode.toDataURL(playLink(data.pin), { width: 240, margin: 1 })
        .then((url) => { if (!cancelled) setQr(url) })
        .catch(() => {})
    }
    load()
    return () => { cancelled = true }
  }, [sessionId])

  // The language switch on this screen also sets the language the
  // participants see; their phones and the projector follow it at once.
  // Only the host who started the session may change it (RLS), and a
  // database without game_sessions.lang has nothing to change.
  async function changeSessionLang(next) {
    setLangError('')
    if (!session || !('lang' in session) || session.lang === next || session.status === 'finished') return
    const { data, error: updateError } = await supabase
      .from('game_sessions')
      .update({ lang: next })
      .eq('id', session.id)
      .select('*')
      .single()
    if (updateError) {
      setLangError(updateError.code
        ? t('רק מנהל המפגש יכול לשנות את שפת הממשק של המשתתפים.')
        : t('אין כרגע חיבור לשרת. בדקו את החיבור לאינטרנט ונסו שוב.'))
      return
    }
    setSession((prev) => ({ ...prev, ...data }))
  }

  if (error) return <div className="center-screen"><div className="error-box">{error}</div></div>
  if (!session) return <div className="center-screen"><div className="spinner" /></div>

  return (
    <div className="page narrow">
      <header className="topbar">
        <h1 className="brand">NGG Quiz</h1>
        <LanguageToggle onChange={changeSessionLang} />
        <button className="btn ghost" onClick={() => navigate('/')}>{t('חזרה לספרייה')}</button>
      </header>

      <div className="card">
        <h2>{quiz?.title}</h2>
        {quiz?.subtitle && <p className="muted">{quiz.subtitle}</p>}
        <div className="pin-banner">
          {t('קוד הצטרפות:')} <span className="pin">{session.pin}</span>
        </div>
        {session.lang && (
          <p className="muted small">
            {t('המשתתפים והמסך המוקרן יראו את הממשק ב{language}. לשינוי, בחרו שפה בבורר שבראש העמוד.', {
              language: session.lang === 'en' ? t('אנגלית') : t('עברית'),
            })}
          </p>
        )}
        {langError && <div className="error-box">{langError}</div>}

        <h3>{t('1. מסך מוקרן (מנחה)')}</h3>
        <p className="muted small">
          {t('פתחו קישור זה במחשב המחובר למקרן. ניהול החידון (התחלה, מעבר בין שאלות) מתבצע מהמסך הזה, ולכן יש להיות מחוברים לחשבון האדמין באותו דפדפן.')}
        </p>
        <CopyField label={t('מסך מוקרן')} value={hostLink(session.id)} />

        <h3>{t('2. קישור למשתתפים')}</h3>
        <p className="muted small">
          {t('שתפו את הקישור או את קוד ההצטרפות עם המשתתפים. אפשר גם לסרוק את קוד ה-QR שיוצג על המסך המוקרן.')}
        </p>
        <CopyField label={t('משתתפים')} value={playLink(session.pin)} />

        {qr && (
          <div className="qr-wrap">
            <img src={qr} alt={t('קוד QR להצטרפות')} />
          </div>
        )}

        <button className="btn primary wide" onClick={() => navigate(`/host/${session.id}`)}>
          {t('פתיחת המסך המוקרן כאן')}
        </button>
      </div>
    </div>
  )
}
