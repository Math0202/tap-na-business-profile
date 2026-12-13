/**
 * Parse a photographed business card / event badge with Workers AI vision.
 */

const MAX_BYTES = 1.5 * 1024 * 1024
const VISION_MODEL = '@cf/meta/llama-3.2-11b-vision-instruct'

let llamaVisionReady = false

function errorText(err) {
  if (!err) return ''
  if (typeof err === 'string') return err
  return String(err.message || err.error || err.statusText || err)
}

function isLicenseError(err) {
  return /license|acceptable use|terms of (use|service)|must agree|please agree/i.test(
    errorText(err)
  )
}

async function ensureLlamaVisionLicense(env) {
  if (llamaVisionReady) return
  try {
    await env.AI.run(VISION_MODEL, { prompt: 'agree' })
    llamaVisionReady = true
  } catch (err) {
    if (isLicenseError(err)) {
      try {
        await env.AI.run(VISION_MODEL, { prompt: 'agree' })
        llamaVisionReady = true
      } catch (retryErr) {
        const wrapped = new Error(
          'Cloudflare still needs the Meta Llama vision license accepted. Open Workers AI in the dashboard, run this model once with prompt "agree", then scan again.'
        )
        wrapped.status = 403
        throw wrapped
      }
    }
  }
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

const CARD_SCHEMA = {
  type: 'json_schema',
  json_schema: {
    name: 'business_card',
    strict: true,
    schema: {
      type: 'object',
      additionalProperties: false,
      required: [
        'firstName',
        'lastName',
        'name',
        'company',
        'title',
        'phone',
        'email',
        'website',
        'location'
      ],
      properties: {
        firstName: { type: 'string' },
        lastName: { type: 'string' },
        name: { type: 'string' },
        company: { type: 'string' },
        title: { type: 'string' },
        phone: { type: 'string' },
        email: { type: 'string' },
        website: { type: 'string' },
        location: { type: 'string' }
      }
    }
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
Transcribe the printed text. Then output JSON with the person's name and organisation.
{"firstName":"","lastName":"","name":"","company":"","title":"","phone":"","email":"","website":"","location":""}`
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

async function runVision(env, prompt, image) {
  const payloads = [
    { prompt, image, max_tokens: 600, temperature: 0 },
    {
      messages: [
        { role: 'system', content: 'Read printed text from the attached photo. Reply with JSON only.' },
        { role: 'user', content: prompt }
      ],
      image,
      max_tokens: 600,
      temperature: 0
    },
    {
      messages: [
        {
          role: 'user',
          content: [
            { type: 'text', text: prompt },
            { type: 'image_url', image_url: { url: image } }
          ]
        }
      ],
      max_tokens: 600,
      temperature: 0,
      response_format: CARD_SCHEMA
    }
  ]
  let lastErr = null
  for (const payload of payloads) {
    try {
      const out = await env.AI.run(VISION_MODEL, payload)
      const raw = modelText(out)
      if (raw) return raw
    } catch (err) {
      lastErr = err
      if (isLicenseError(err)) throw err
    }
  }
  if (lastErr) throw lastErr
  return ''
}

function modelText(out) {
  if (!out) return ''
  if (typeof out === 'string') return out
  const choice = out.choices?.[0] || out.result?.choices?.[0]
  const content = choice?.message?.content
  const fromContent = Array.isArray(content)
    ? content.map((part) => (typeof part === 'string' ? part : part?.text || '')).join('\n')
    : content
  const result = out.result
  return String(
    out.response ||
      (typeof result === 'string' ? result : '') ||
      result?.response ||
      fromContent ||
      choice?.text ||
      out.description ||
      out.text ||
      ''
  ).trim()
}

export async function parseCardImage(env, { imageBase64, mimeType, kind }) {
  if (!env.AI?.run) {
    const err = new Error('Card scanning is not configured')
    err.status = 503
    throw err
  }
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

  await ensureLlamaVisionLicense(env)

  let raw = ''
  try {
    raw = await runVision(env, prompt, image)
  } catch (err) {
    if (isLicenseError(err)) {
      llamaVisionReady = false
      await ensureLlamaVisionLicense(env)
      raw = await runVision(env, prompt, image)
    } else {
      const wrapped = new Error(
        errorText(err) || 'Could not read this photo. Try again.'
      )
      wrapped.status = 502
      throw wrapped
    }
  }

  const fields = fieldsFromModel(raw)
  return {
    fields,
    raw,
    warning: fieldsAreUsable(fields)
      ? ''
      : 'Could not auto-fill name and company. Type them from the photo.'
  }
}
