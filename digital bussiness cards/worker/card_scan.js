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
  const raw = String(text || '').trim()
  if (!raw) return null
  const match = raw.match(/\{[\s\S]*\}/)
  if (!match) return null
  try {
    return JSON.parse(match[0])
  } catch {
    return null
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
  return `Read the ${badge ? 'event badge / name tag' : 'business card'} in the photo.
Extract only text that is clearly visible. Never invent values. Use empty strings when a field is missing.
Reply with JSON only:
{"firstName":"","lastName":"","name":"","company":"","title":"","phone":"","email":"","website":"","location":""}
name is the person's full name. company is the organisation. title is job title or role.`
}

function modelText(out) {
  if (!out) return ''
  if (typeof out === 'string') return out
  return String(
    out.response ||
      out.result?.response ||
      out.description ||
      out.text ||
      ''
  )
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
  const payload = {
    messages: [
      {
        role: 'system',
        content:
          'You extract contact details from photos of cards and badges. Reply with JSON only. Never invent facts.'
      },
      {
        role: 'user',
        content: [
          { type: 'text', text: prompt },
          { type: 'image_url', image_url: { url: image } }
        ]
      }
    ],
    max_tokens: 400,
    temperature: 0.1
  }

  await ensureLlamaVisionLicense(env)

  let out
  try {
    out = await env.AI.run(VISION_MODEL, payload)
  } catch (err) {
    if (!isLicenseError(err)) {
      const wrapped = new Error(
        errorText(err) || 'Could not read this photo. Try again.'
      )
      wrapped.status = 502
      throw wrapped
    }
    llamaVisionReady = false
    await ensureLlamaVisionLicense(env)
    out = await env.AI.run(VISION_MODEL, payload)
  }

  const raw = modelText(out)
  const parsed = parseJsonObject(raw)
  const fields = normalizeCardFields(parsed || {})
  if (!fieldsAreUsable(fields)) {
    const err = new Error('Could not read name or company from this photo. Try a closer, brighter shot.')
    err.status = 422
    throw err
  }
  return { fields, raw }
}
