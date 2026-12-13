/**
 * Parse a photographed business card / event badge with OpenAI vision.
 * Secret: OPENAI_BUSINESS_CARD_OCR_KEY
 */

const MAX_BYTES = 1.5 * 1024 * 1024
const OPENAI_MODEL = 'gpt-4o-mini'

function openaiKey(env) {
  return String(
    env.OPENAI_BUSINESS_CARD_OCR_KEY || env.openai_business_card_ocr_key || ''
  ).trim()
}

function errorText(err) {
  if (!err) return ''
  if (typeof err === 'string') return err
  return String(err.message || err.error || err.statusText || err)
}

function clip(value, max = 160) {
  return String(value || '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, max)
}

function splitName(name) {
  const parts = String(name || '')
    .trim()
    .split(/\s+/)
    .filter(Boolean)
  if (parts.length < 2) return { firstName: parts[0] || '', lastName: '' }
  return { firstName: parts[0], lastName: parts.slice(1).join(' ') }
}

export function normalizeCardFields(raw = {}) {
  const firstName = clip(raw.firstName || raw.first_name, 80)
  const lastName = clip(raw.lastName || raw.last_name, 80)
  let name = clip(raw.name, 120)
  if (!name) name = [firstName, lastName].filter(Boolean).join(' ')
  const parts = splitName(name)
  const email = clip(raw.email, 120).toLowerCase()
  let website = clip(raw.website || raw.url, 200)
  if (website && !/^https?:\/\//i.test(website) && /\./.test(website)) {
    website = `https://${website.replace(/^\/+/, '')}`
  }
  return {
    firstName: firstName || parts.firstName,
    lastName: lastName || parts.lastName,
    name,
    company: clip(raw.company || raw.organization || raw.org, 120),
    title: clip(raw.title || raw.role || raw.jobTitle, 120),
    phone: clip(raw.phone || raw.tel || raw.mobile, 40),
    email: /@/.test(email) ? email : '',
    website,
    location: clip(raw.location || raw.address, 160)
  }
}

export function fieldsAreUsable(fields) {
  if (!fields) return false
  return Boolean(
    fields.name || fields.company || fields.phone || fields.email || fields.title
  )
}

function parseJsonObject(text) {
  const raw = String(text || '')
    .trim()
    .replace(/```(?:json)?/gi, '')
    .replace(/```/g, '')
    .trim()
  if (!raw) return null
  const match = raw.match(/\{[\s\S]*\}/)
  if (!match) return null
  try {
    return JSON.parse(match[0])
  } catch {
    try {
      return JSON.parse(match[0].replace(/,\s*}/g, '}').replace(/,\s*]/g, ']'))
    } catch {
      return null
    }
  }
}

function fieldsFromProse(text) {
  const raw = String(text || '').replace(/\r/g, '')
  if (!raw.trim()) return {}
  const email = raw.match(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i)?.[0] || ''
  const website =
    raw.match(/https?:\/\/[^\s)]+/i)?.[0] ||
    raw.match(/\bwww\.[^\s)]+/i)?.[0] ||
    ''
  const phone = raw.match(/(\+?\d[\d\s().-]{7,}\d)/)?.[1] || ''
  const lines = raw
    .split('\n')
    .map((line) => line.replace(/^[-*#\d.)\s]+/, '').trim())
    .filter((line) => line && !/^json$/i.test(line) && !line.startsWith('{'))
  const labeled = (key) => {
    const re = new RegExp(`(?:^|\\n)\\s*${key}\\s*[:\\-]\\s*(.+)`, 'i')
    return clip(raw.match(re)?.[1] || '', 120)
  }
  const skip = /^(json|null|undefined|n\/a|none|unknown|not (visible|provided|found)|i (can'?t|cannot)|the (image|photo)|sure|here)/i
  const unnamed = lines.filter(
    (line) =>
      !skip.test(line) &&
      !/@/.test(line) &&
      !/^\+?\d/.test(line) &&
      !/^https?:/i.test(line) &&
      line.length < 80
  )
  return {
    name: labeled('name') || labeled('full name') || unnamed[0] || '',
    company:
      labeled('company') ||
      labeled('organisation') ||
      labeled('organization') ||
      unnamed[1] ||
      '',
    title: labeled('title') || labeled('role') || labeled('job'),
    phone: labeled('phone') || labeled('mobile') || labeled('tel') || phone,
    email: labeled('email') || email,
    website: labeled('website') || labeled('web') || website,
    location: labeled('address') || labeled('location')
  }
}

function stripDataUrl(input) {
  const raw = String(input || '').trim()
  const m = raw.match(/^data:image\/[a-zA-Z0-9.+-]+;base64,(.+)$/)
  return m ? m[1].replace(/\s+/g, '') : raw.replace(/\s+/g, '')
}

function dataUrl(base64, mimeType) {
  const mime = String(mimeType || 'image/jpeg').trim() || 'image/jpeg'
  const clean = stripDataUrl(base64)
  return `data:${mime};base64,${clean}`
}

function promptForKind(kind) {
  const badge = kind === 'event_badge'
  return `This image is a photograph of a ${badge ? 'event name badge' : 'business card'}.
Transcribe the printed text exactly as visible (including odd spacing or likely OCR-hard letters).
Then output JSON with the person's name and organisation.
{"firstName":"","lastName":"","name":"","company":"","title":"","phone":"","email":"","website":"","location":"","ambiguousNotes":""}
Put uncertain readings, alternate spellings, or hard-to-read tokens in ambiguousNotes (short).`
}

function fieldsFromModel(raw) {
  const parsed = parseJsonObject(raw)
  const fromJson = normalizeCardFields(parsed || {})
  const fromProse = normalizeCardFields(fieldsFromProse(raw))
  return normalizeCardFields({
    ...fromProse,
    ...Object.fromEntries(Object.entries(fromJson).filter(([, value]) => value))
  })
}

async function runOpenAiVision(env, prompt, image) {
  const key = openaiKey(env)
  if (!key) {
    const err = new Error(
      'OpenAI card scan key is not configured. Run wrangler secret put OPENAI_BUSINESS_CARD_OCR_KEY'
    )
    err.status = 503
    throw err
  }
  const res = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json'
    },
    body: JSON.stringify({
      model: OPENAI_MODEL,
      temperature: 0,
      max_tokens: 700,
      response_format: { type: 'json_object' },
      messages: [
        {
          role: 'system',
          content:
            'You extract contact details from photos of printed business cards and event badges. Copy visible text exactly. Reply with JSON only.'
        },
        {
          role: 'user',
          content: [
            { type: 'text', text: prompt },
            { type: 'image_url', image_url: { url: image, detail: 'high' } }
          ]
        }
      ]
    })
  })
  let payload = null
  try {
    payload = await res.json()
  } catch {
    payload = {}
  }
  if (!res.ok) {
    const err = new Error(
      payload?.error?.message || `OpenAI could not read this photo (HTTP ${res.status})`
    )
    err.status = res.status === 401 || res.status === 403 ? 503 : 502
    throw err
  }
  return String(payload?.choices?.[0]?.message?.content || '').trim()
}

export async function parseCardImage(env, { imageBase64, mimeType, kind }) {
  const clean = stripDataUrl(imageBase64)
  if (!clean) {
    const err = new Error('imageBase64 is required')
    err.status = 400
    throw err
  }
  const approxBytes = Math.floor((clean.length * 3) / 4)
  if (approxBytes > MAX_BYTES) {
    const err = new Error('Photo is too large. Use a closer shot of the card.')
    err.status = 413
    throw err
  }

  const image = dataUrl(clean, mimeType)
  const prompt = promptForKind(kind === 'event_badge' ? 'event_badge' : 'business_card')
  let raw = ''
  try {
    raw = await runOpenAiVision(env, prompt, image)
  } catch (err) {
    const wrapped = new Error(errorText(err) || 'Could not read this photo. Try again.')
    wrapped.status = err?.status || 502
    throw wrapped
  }

  const fields = fieldsFromModel(raw)
  const parsed = parseJsonObject(raw) || {}
  const ambiguousNotes = clip(parsed.ambiguousNotes || parsed.ambiguous_notes || '', 400)
  return {
    fields,
    raw,
    ambiguousNotes,
    warning: fieldsAreUsable(fields)
      ? ''
      : 'Could not auto-fill name and company. Type them from the photo.'
  }
}
