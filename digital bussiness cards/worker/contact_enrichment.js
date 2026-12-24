/**
 * Contact enrichment: OpenAI research brain (plan → CF websearch → Brave fallback → judge) → Logo.dev.
 * Feeds OCR raw + seeds into OpenAI for typo correction and query invention.
 * Cloudflare AI websearch is primary (better profile photos); Brave is fallback.
 * Logos: companies table CDN URL (display) / optional Logo API self-host — never scrape img.logo.dev.
 * No LinkedIn HTML scraping. No brand/OG banner fetch — banner_url mirrors logo only.
 */

import {
  resolveCompany,
  displayLogoUrl,
  normalizeDomain,
  logoCdnUrl,
  faviconUrl
} from './companies.js'

function candidate(value, confidence, source, extra = {}) {
  return {
    value: value || '',
    confidence: Number(confidence) || 0,
    source: source || '',
    accepted: false,
    ...extra
  }
}

function quote(value) {
  const text = String(value || '').trim()
  if (!text) return ''
  return `"${text.replace(/"/g, '')}"`
}

function countryLabelOf(country) {
  return country === 'NA' || !country ? 'Namibia' : String(country).trim()
}

export function linkedinQuery(name, company, country) {
  return `${quote(name)} ${quote(company)} ${countryLabelOf(country)} LinkedIn`.replace(/\s+/g, ' ').trim()
}

export function professionalQuery(name, company) {
  return `${quote(name)} ${quote(company)} management`.replace(/\s+/g, ' ').trim()
}

export function titleQuery(name, company, title = '') {
  if (title) {
    return `${quote(name)} ${quote(company)} ${title}`.replace(/\s+/g, ' ').trim()
  }
  return `${quote(name)} ${quote(company)} director`.replace(/\s+/g, ' ').trim()
}

export function photoQuery(name, company) {
  return `${quote(name)} ${quote(company)} photo`.replace(/\s+/g, ' ').trim()
}

/** Profile photo search: "{domain} {person name}" e.g. "ol.na Theresa Weitz". */
export function personPhotoQuery(domain, name) {
  const host = String(domain || '')
    .trim()
    .replace(/^https?:\/\//i, '')
    .replace(/^www\./i, '')
    .split('/')[0]
  const person = String(name || '').trim()
  if (!host || !person) return ''
  return `${host} ${person}`.replace(/\s+/g, ' ').trim()
}

export function aboutPersonQuery(name, company) {
  return `${quote(name)} ${quote(company)} about`.replace(/\s+/g, ' ').trim()
}

export function websiteQuery(company, country) {
  return `${company} ${countryLabelOf(country)} official website`.replace(/\s+/g, ' ').trim()
}

export function companyLinkedinQuery(company, country) {
  return `${company} ${countryLabelOf(country)} LinkedIn company`.replace(/\s+/g, ' ').trim()
}

export function logoQuery(company, country) {
  return `${company} ${countryLabelOf(country)} company logo`.replace(/\s+/g, ' ').trim()
}

export function aboutCompanyQuery(company, country) {
  return `${company} ${countryLabelOf(country)} about us`.replace(/\s+/g, ' ').trim()
}

export function staffQuery(domain, name) {
  return personPhotoQuery(domain, name)
}

export function bannerQuery(company, country) {
  return `${company} ${countryLabelOf(country)} brand banner`.replace(/\s+/g, ' ').trim()
}

export function companyAddressQuery(company, country, domain = '') {
  const place = countryLabelOf(country)
  const host = String(domain || '')
    .trim()
    .replace(/^https?:\/\//i, '')
    .replace(/^www\./i, '')
    .split('/')[0]
  if (host) {
    return `${quote(company)} ${place} (address OR "physical address" OR "head office" OR "contact us") site:${host}`
      .replace(/\s+/g, ' ')
      .trim()
  }
  return `${quote(company)} ${place} company address head office`
    .replace(/\s+/g, ' ')
    .trim()
}

function brandAddress(brand) {
  if (!brand || typeof brand !== 'object') return ''
  const nested = brand.address && typeof brand.address === 'object' ? brand.address : null
  const parts = [
    brand.address && typeof brand.address === 'string' ? brand.address : '',
    nested?.street || nested?.line1 || nested?.address_line1 || '',
    nested?.city || '',
    nested?.region || nested?.state || '',
    nested?.postal_code || nested?.zip || '',
    nested?.country || '',
    brand.location,
    brand.headquarters,
    brand.hq,
    brand.indexed_at_location
  ]
    .map((p) => String(p || '').trim())
    .filter(Boolean)
  return [...new Set(parts)].join(', ').replace(/\s+,/g, ',').trim()
}

const WEB_SEARCH_PROVIDERS = ['ceramic', 'exa', 'linkup']

function normalizeSearchItems(payload) {
  const rows =
    payload?.items ||
    payload?.result?.items ||
    payload?.results ||
    (Array.isArray(payload?.result) ? payload.result : []) ||
    []
  return (Array.isArray(rows) ? rows : [])
    .map((item) => ({
      title: String(item.title || item.name || '').trim(),
      url: String(item.url || item.link || '').trim(),
      description: String(item.description || item.snippet || item.content || '').trim(),
      imageUrl: String(
        item.imageUrl || item.image_url || item.thumbnail || item.image || ''
      ).trim()
    }))
    .filter((item) => item.url)
}

function isLinkedinIntent(query) {
  return /linkedin/i.test(String(query || ''))
}

function hasLinkedinProfile(items) {
  return (items || []).some(
    (item) =>
      /linkedin\.com\/in\//i.test(item.url || '') ||
      /linkedin\.com\/in\//i.test(`${item.title || ''} ${item.description || ''}`)
  )
}

function providersForQuery(query) {
  return isLinkedinIntent(query)
    ? ['exa', 'linkup', 'ceramic']
    : WEB_SEARCH_PROVIDERS
}

/** Session-gated diagnostics from `/api/app/contacts/websearch-test`. */
export async function probeWebSearch(env, query, limit = 5) {
  const q = String(query || '').trim().slice(0, 1024)
  const hasBinding = !!(env.AI && typeof env.AI.websearch === 'function')
  if (!hasBinding) {
    return { ok: false, query: q, error: 'env.AI.websearch binding missing', attempts: [] }
  }
  if (!q) {
    return { ok: false, error: 'query required', attempts: [] }
  }
  const cap = Math.min(10, Math.max(1, limit))
  const attempts = []
  let leftover = []
  for (const provider of providersForQuery(q)) {
    try {
      const response = await env.AI.websearch({
        gatewayId: 'default',
        query: q,
        provider,
        limit: cap
      })
      const status = response.status
      let payload = null
      try {
        payload = await response.json()
      } catch {
        payload = { raw: await response.text() }
      }
      const items = normalizeSearchItems(payload)
      const attempt = { provider, status, itemCount: items.length }
      if (!response.ok) {
        attempt.error =
          payload?.errors?.[0]?.message ||
          payload?.error ||
          payload?.message ||
          `HTTP ${status}`
      }
      attempts.push(attempt)
      if (!response.ok || !items.length) continue
      if (isLinkedinIntent(q) && !hasLinkedinProfile(items)) {
        leftover = leftover.concat(items)
        continue
      }
      return { ok: true, query: q, provider, status, items, attempts }
    } catch (err) {
      attempts.push({ provider, error: err?.message || String(err) })
    }
  }
  if (leftover.length) {
    return {
      ok: true,
      query: q,
      provider: leftover.length ? 'mixed' : '',
      status: 200,
      items: leftover,
      attempts
    }
  }
  const all402 =
    attempts.length > 0 && attempts.every((a) => a.status === 402)
  return {
    ok: false,
    query: q,
    error: all402
      ? 'AI Gateway web search returned 402 (credits or provider API keys required)'
      : 'no_results',
    attempts,
    items: []
  }
}

function emailDomain(email) {
  const m = String(email || '')
    .trim()
    .toLowerCase()
    .match(/@([a-z0-9.-]+\.[a-z]{2,})$/i)
  if (!m) return ''
  const host = m[1]
  if (/(gmail|yahoo|outlook|hotmail|icloud|proton|live)\./i.test(host)) return ''
  return host
}

function domainFromUrl(url) {
  try {
    const u = new URL(url)
    return u.hostname.replace(/^www\./, '')
  } catch {
    return ''
  }
}

function clipAbout(text, max = 160) {
  const clean = String(text || '').replace(/\s+/g, ' ').trim()
  if (clean.length <= max) return clean
  return `${clean.slice(0, max - 1).trimRight()}…`
}

async function webSearch(env, query, limit = 5) {
  const probe = await probeWebSearch(env, query, limit)
  return probe.ok ? probe.items : []
}

function collectLinkedinHits(hits) {
  const out = []
  const seen = new Set()
  const inUrl =
    /(?:https?:\/\/)?(?:[a-z]{2,3}\.)?linkedin\.com\/in\/[a-zA-Z0-9_%./-]+/gi
  const push = (title, url, description, imageUrl = '') => {
    let link = String(url || '').trim()
    if (!/linkedin\.com\/in\//i.test(link)) {
      const m = `${title} ${description}`.match(inUrl)
      link = m?.[0] || ''
    }
    if (!/linkedin\.com\/in\//i.test(link)) return
    if (!/^https?:\/\//i.test(link)) link = `https://${link}`
    try {
      const u = new URL(link.split('?')[0])
      const key = u.toString().toLowerCase()
      if (seen.has(key)) return
      seen.add(key)
      out.push({
        title: String(title || 'LinkedIn').trim(),
        url: u.toString(),
        description: String(description || '').trim(),
        imageUrl: String(imageUrl || '').trim()
      })
    } catch {
      /* skip */
    }
  }
  for (const h of hits || []) {
    push(h.title, h.url, h.description, h.imageUrl)
    const hay = `${h.title} ${h.description} ${h.url}`
    for (const m of hay.matchAll(inUrl)) {
      push(h.title, m[0], h.description, h.imageUrl)
    }
  }
  return out
}

function pickBestLinkedin(name, hits) {
  const parts = namePartsOf(name)
  let best = null
  for (const hit of hits || []) {
    const hay = `${hit.title} ${hit.url} ${hit.description}`.toLowerCase()
    let score = nameHitScore(hay, parts)
    if (/linkedin\.com\/in\//i.test(hit.url)) score += 1
    if (hit.imageUrl) score += 0.4
    if (!best || score > best.score) best = { hit, score }
  }
  return best && best.score >= 1 ? best : null
}

function factsFromPersonHit(hit) {
  const description = String(hit?.description || '')
  const lines = description
    .split(/\n+/)
    .map((line) => line.replace(/^#+\s*/, '').replace(/\s+/g, ' ').trim())
    .filter(Boolean)
  const locMatch = description.match(
    /([A-Za-z][A-Za-z .'-]*,\s*[A-Za-z .'-]*,\s*Namibia)(?:\s*\([A-Z]{2}\))?/i
  )
  const location = locMatch ? locMatch[1].trim() : ''
  let about = ''
  const aboutIdx = lines.findIndex((line) => /^about$/i.test(line))
  if (aboutIdx >= 0 && lines[aboutIdx + 1]) about = clipAbout(lines[aboutIdx + 1])
  let title = ''
  for (const line of lines.slice(0, 8)) {
    if (/^(about|experience|education|linkedin)$/i.test(line)) continue
    if (location && line.includes(location.split(',')[0])) continue
    if (
      line.length < 90 &&
      /director|founder|manager|engineer|developer|officer|consultant|lead|ceo|cto|owner|specialist|analyst|partner/i.test(
        line
      )
    ) {
      title = line.split(/[•·]/)[0].trim()
      break
    }
  }
  return { title, about, location }
}

function headshotFromHits(hits, name) {
  const parts = namePartsOf(name)
  for (const hit of hits || []) {
    const img = String(hit.imageUrl || '').trim()
    if (!img || isJunkImageUrl(img) || isSvgSource(img)) continue
    const hay = `${hit.title} ${hit.url} ${hit.description}`.toLowerCase()
    const named = nameHitScore(hay, parts) >= 2
    // Real LinkedIn faces live on media.licdn.com / profile-displayphoto — not aero static sprites.
    const linkedinFace =
      /(?:media\.licdn\.com|profile-displayphoto)/i.test(img) &&
      !/static\.licdn\.com|aero-v1/i.test(img) &&
      /linkedin\.com\/in\//i.test(hit.url || '')
    if (named || linkedinFace) {
      return candidate(img, linkedinFace ? 0.86 : 0.72, 'web_search.image', {
        pageUrl: hit.url
      })
    }
  }
  return null
}

async function rankWithAi(env, task, items) {
  if (!env.AI || !items.length) return { pick: null, confidence: 0, reason: '' }
  try {
    const prompt = `${task}

Candidates:
${items
  .slice(0, 8)
  .map((item, i) => `${i + 1}. ${item.title}\n${item.url}\n${item.description}`)
  .join('\n\n')}

Reply with JSON only: {"index":1-based-or-0,"confidence":0-1,"reason":"...","domain":"optional","canonicalCompany":"optional","title":"optional-job-title","about":"optional-short-bio","location":"optional"}`
    const out = await env.AI.run('@cf/meta/llama-4-scout-17b-16e-instruct', {
      messages: [
        {
          role: 'system',
          content:
            'You rank web search hits for CRM enrichment. Prefer official company sites, staff/our-people pages, and linkedin.com/in profiles. Never invent URLs or facts.'
        },
        { role: 'user', content: prompt }
      ],
      max_tokens: 260
    })
    const text = String(
      out?.response || out?.result?.response || out?.choices?.[0]?.message?.content || ''
    ).trim()
    const match = text.match(/\{[\s\S]*\}/)
    if (!match) return { pick: null, confidence: 0, reason: '' }
    const parsed = JSON.parse(match[0])
    const index = Number(parsed.index) || 0
    if (index < 1 || index > items.length) {
      return {
        pick: null,
        confidence: Number(parsed.confidence) || 0,
        reason: parsed.reason || '',
        title: String(parsed.title || '').trim(),
        about: String(parsed.about || '').trim(),
        location: String(parsed.location || '').trim()
      }
    }
    return {
      pick: items[index - 1],
      confidence: Math.max(0, Math.min(1, Number(parsed.confidence) || 0)),
      reason: String(parsed.reason || ''),
      domain: String(parsed.domain || domainFromUrl(items[index - 1].url) || ''),
      canonicalCompany: String(parsed.canonicalCompany || '').trim(),
      title: String(parsed.title || '').trim(),
      about: String(parsed.about || '').trim(),
      location: String(parsed.location || '').trim()
    }
  } catch {
    return { pick: items[0] || null, confidence: 0.35, reason: 'fallback' }
  }
}

async function extractWithAi(env, task, evidence) {
  if (!env.AI || !evidence) return { value: '', confidence: 0 }
  try {
    const out = await env.AI.run('@cf/meta/llama-4-scout-17b-16e-instruct', {
      messages: [
        {
          role: 'system',
          content: 'Extract only facts present in the evidence. Never invent. Reply JSON only.'
        },
        { role: 'user', content: `${task}\n\nEvidence:\n${evidence}\n\nJSON: {"value":"...","confidence":0-1}` }
      ],
      max_tokens: 160
    })
    const text = String(
      out?.response || out?.result?.response || out?.choices?.[0]?.message?.content || ''
    ).trim()
    const match = text.match(/\{[\s\S]*\}/)
    if (!match) return { value: '', confidence: 0 }
    const parsed = JSON.parse(match[0])
    return {
      value: String(parsed.value || '').trim(),
      confidence: Math.max(0, Math.min(1, Number(parsed.confidence) || 0))
    }
  } catch {
    return { value: '', confidence: 0 }
  }
}

async function fetchBrand(env, domain) {
  const token = String(env.LOGO_DEV_TOKEN || env.LOGO_DEV_SECRET_KEY || '').trim()
  if (!token || !domain) return null
  try {
    const res = await fetch(`https://api.logo.dev/v2/brands?domain=${encodeURIComponent(domain)}`, {
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' }
    })
    if (res.status === 202 || res.status === 404 || !res.ok) return null
    const payload = await res.json()
    return payload?.data || null
  } catch {
    return null
  }
}

async function putMedia(env, key, bytes, contentType) {
  if (env.CONTACT_MEDIA?.put) {
    await env.CONTACT_MEDIA.put(key, bytes, {
      httpMetadata: { contentType: contentType || 'application/octet-stream' }
    })
    return { kind: 'r2', key }
  }
  const serviceKey = String(env.SUPABASE_SERVICE_ROLE_KEY || '')
    .trim()
    .replace(/^["']|["']$/g, '')
  if (!serviceKey.startsWith('eyJ')) return null
  const res = await fetch(`${env.SUPABASE_URL}/storage/v1/object/contact-media/${key}`, {
    method: 'POST',
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      'Content-Type': contentType || 'application/octet-stream',
      'x-upsert': 'true'
    },
    body: bytes
  })
  if (!res.ok) return null
  return {
    kind: 'supabase',
    key,
    url: `${env.SUPABASE_URL}/storage/v1/object/public/contact-media/${key}`
  }
}

function isSvgSource(sourceUrl, contentType = '') {
  const url = String(sourceUrl || '').toLowerCase()
  const type = String(contentType || '').toLowerCase()
  return (
    type.includes('svg') ||
    url.includes('image/svg') ||
    /\.svg(\?|#|$)/i.test(url)
  )
}

const FETCH_HEADERS = {
  'User-Agent':
    'Mozilla/5.0 (compatible; TapNaContactEnrichment/1.1; +https://tapnam.com)',
  Accept: 'text/html,application/xhtml+xml,image/*,*/*;q=0.8'
}

export async function downloadToMedia(env, profileId, contactId, kind, sourceUrl) {
  if (!sourceUrl) return ''
  const resolved = unwrapBraveImageUrl(sourceUrl)
  if (isSvgSource(resolved)) return ''
  try {
    const url = new URL(resolved)
    // Never scrape Logo.dev CDN for self-host (fair use). Use companies.cacheCompanyLogoFromApi instead.
    if (url.hostname.includes('img.logo.dev') || url.hostname === 'logo.dev') return ''
    const res = await fetch(url.toString(), {
      headers: FETCH_HEADERS,
      redirect: 'follow',
      signal: AbortSignal.timeout(12000)
    })
    if (!res.ok) return ''
    const type = res.headers.get('content-type') || 'image/png'
    if (!type.startsWith('image/') || isSvgSource(resolved, type)) return ''
    const bytes = new Uint8Array(await res.arrayBuffer())
    if (bytes.byteLength < 200 || bytes.byteLength > 8 * 1024 * 1024) return ''
    const head = String.fromCharCode(...bytes.slice(0, 256)).toLowerCase()
    if (head.includes('<svg') || head.includes('image/svg')) return ''
    const ext = type.includes('png') ? 'png' : type.includes('webp') ? 'webp' : 'jpg'
    const key = `${profileId}/${contactId}/${kind}.${ext}`
    const stored = await putMedia(env, key, bytes, type.startsWith('image/') ? type : `image/${ext}`)
    if (!stored) return ''
    if (stored.url) return stored.url
    return `r2://${stored.key}`
  } catch {
    return ''
  }
}

async function extractOgImage(pageUrl) {
  try {
    const res = await fetch(pageUrl, {
      headers: FETCH_HEADERS,
      redirect: 'follow',
      signal: AbortSignal.timeout(10000)
    })
    if (!res.ok) return ''
    const html = await res.text()
    const og =
      html.match(/property=["']og:image["'][^>]*content=["']([^"']+)["']/i) ||
      html.match(/content=["']([^"']+)["'][^>]*property=["']og:image["']/i) ||
      html.match(/name=["']twitter:image["'][^>]*content=["']([^"']+)["']/i)
    if (!og?.[1]) return ''
    return new URL(og[1], pageUrl).toString()
  } catch {
    return ''
  }
}

function namePartsOf(name) {
  return String(name || '')
    .toLowerCase()
    .split(/\s+/)
    .map((p) => p.replace(/[^a-z0-9'-]/g, ''))
    .filter((p) => p.length > 1)
}

/** 0–3: how strongly haystack mentions the person. */
function nameHitScore(haystack, parts) {
  if (!parts.length || !haystack) return 0
  const hits = parts.filter((p) => haystack.includes(p)).length
  if (hits === parts.length) return 3
  if (hits >= 2) return 2
  if (hits === 1 && parts.some((p) => p.length >= 4 && haystack.includes(p))) return 1
  return 0
}

function imageUrlsFromImgTag(tag) {
  const urls = []
  for (const attr of ['src', 'data-src', 'data-lazy-src', 'data-original', 'data-url', 'data-image']) {
    const m = tag.match(new RegExp(`\\b${attr}=["']([^"']+)["']`, 'i'))
    if (m?.[1]) urls.push(m[1].trim())
  }
  const srcset =
    tag.match(/\bsrcset=["']([^"']+)["']/i)?.[1] ||
    tag.match(/\bdata-srcset=["']([^"']+)["']/i)?.[1]
  if (srcset) {
    for (const part of srcset.split(',')) {
      const u = part.trim().split(/\s+/)[0]
      if (u) urls.push(u)
    }
  }
  return [...new Set(urls)].filter(Boolean)
}

function isJunkImageUrl(url) {
  const value = String(url || '')
  if (!value) return true
  // LinkedIn aero CDN serves UI sprites / default silhouettes, not decodeable headshots.
  if (/static\.licdn\.com|\/aero-v1\/|licdn\.com\/aero/i.test(value)) return true
  if (/ghost|default.?photo|default.?avatar|no.?photo|anonymous/i.test(value)) return true
  return /logo|icon|sprite|favicon|wordmark|placeholder|spacer|blank|1x1|pixel\.|tracking/i.test(
    value
  )
}

function isBlockedPhotoHotlink(url) {
  return /imgs\.search\.brave\.com|media\.licdn\.com|static\.licdn\.com/i.test(String(url || ''))
}

function unwrapBraveImageUrl(url) {
  const value = String(url || '').trim()
  try {
    const parsed = new URL(value)
    if (parsed.hostname !== 'imgs.search.brave.com') return value
    const encoded = parsed.pathname.split('/').filter(Boolean).pop() || ''
    if (!encoded) return value
    const padded = encoded.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - (encoded.length % 4)) % 4)
    const decoded = atob(padded).replace(/&amp;/g, '&')
    if (/^https?:\/\//i.test(decoded)) return decoded
  } catch {
    /* keep the original URL */
  }
  return value
}

function displayPhotoUrl(url) {
  const value = String(url || '').trim()
  if (!value || isBlockedPhotoHotlink(value) || isJunkImageUrl(value)) return ''
  return value
}

function extractHeadshotNearName(html, name, pageUrl, domain) {
  const nameParts = namePartsOf(name)
  if (!nameParts.length) return null
  const lower = String(html || '').toLowerCase()
  const pageNameScore = nameHitScore(lower, nameParts)
  if (pageNameScore < 1) return null

  const imgTagRe = /<img\b[^>]*>/gi
  let match
  const images = []
  while ((match = imgTagRe.exec(html))) {
    const tag = match[0]
    const urls = imageUrlsFromImgTag(tag)
    if (!urls.length) continue
    const alt = (tag.match(/\balt=["']([^"']*)["']/i)?.[1] || '').toLowerCase()
    const title = (tag.match(/\btitle=["']([^"']*)["']/i)?.[1] || '').toLowerCase()
    const nearby = html
      .slice(Math.max(0, match.index - 600), match.index + tag.length + 600)
      .toLowerCase()
    const altScore = Math.max(nameHitScore(alt, nameParts), nameHitScore(title, nameParts))
    const nearScore = nameHitScore(nearby, nameParts)
    if (altScore < 1 && nearScore < 1) continue
    for (const src of urls) {
      if (isJunkImageUrl(src) || isSvgSource(src)) continue
      let absolute = ''
      try {
        absolute = new URL(src, pageUrl).toString()
      } catch {
        continue
      }
      if (!/^https?:\/\//i.test(absolute)) continue
      let score = altScore * 4 + nearScore * 2
      if (/\/(team|people|staff|leadership|our-people|about|directors|management)\//i.test(absolute)) {
        score += 3
      }
      if (/portrait|headshot|profile|photo|person|avatar/i.test(absolute + alt)) score += 2
      if (domain && absolute.toLowerCase().includes(String(domain).toLowerCase())) score += 1
      images.push({ url: absolute, score })
    }
  }
  images.sort((a, b) => b.score - a.score)
  if (images[0] && images[0].score >= 2) {
    const confidence = Math.min(0.92, 0.5 + images[0].score * 0.06)
    return candidate(images[0].url, confidence, `staff:${domain || 'web'}`, { pageUrl })
  }

  // OG/Twitter image only when the page clearly mentions the person.
  if (pageNameScore >= 2) {
    const og =
      html.match(/property=["']og:image["'][^>]*content=["']([^"']+)["']/i) ||
      html.match(/content=["']([^"']+)["'][^>]*property=["']og:image["']/i) ||
      html.match(/name=["']twitter:image["'][^>]*content=["']([^"']+)["']/i)
    if (og?.[1] && !isJunkImageUrl(og[1]) && !isSvgSource(og[1])) {
      try {
        return candidate(new URL(og[1], pageUrl).toString(), 0.58, `staff:og:${domain || 'web'}`, {
          pageUrl
        })
      } catch {
        /* ignore */
      }
    }
  }
  return null
}

async function scrapeHeadshotFromPage(pageUrl, name, domain) {
  try {
    const res = await fetch(pageUrl, {
      headers: FETCH_HEADERS,
      redirect: 'follow',
      signal: AbortSignal.timeout(10000)
    })
    if (!res.ok) return null
    const type = (res.headers.get('content-type') || '').toLowerCase()
    // Direct image hit from search (rare but useful).
    if (type.startsWith('image/') && !type.includes('svg')) {
      return candidate(pageUrl, 0.7, `staff:direct:${domain || 'web'}`, { pageUrl })
    }
    let html = await res.text()
    if (html.length > 1_500_000) html = html.slice(0, 1_500_000)
    return extractHeadshotNearName(html, name, pageUrl, domain)
  } catch {
    return null
  }
}

/** Google-style queries: "{name} {company} Namibia", not site:domain crawls. */
function generalHeadshotQueries(name, company, country = 'NA') {
  const person = String(name || '')
    .replace(/\s+/g, ' ')
    .trim()
  const org = String(company || '')
    .replace(/\s+/g, ' ')
    .trim()
  const place = countryLabelOf(country)
  if (!person) return []
  const queries = new Set()
  if (org) queries.add(`${person} ${org} ${place}`)
  if (org) queries.add(`${person} ${org}`)
  queries.add(`${person} ${place}`)
  if (org) queries.add(`${person} ${org} photo`)
  for (const variant of nameVariants(person).slice(0, 2)) {
    if (org) queries.add(`${variant} ${org} ${place}`)
    queries.add(`${variant} ${place}`)
  }
  return [...queries].filter(Boolean).slice(0, 5)
}

async function findStaffPhoto(env, domain, name, company, country = 'NA', deadline = 0) {
  const queries = generalHeadshotQueries(name, company, country).slice(0, 2)
  let best = null
  for (const query of queries) {
    if (deadline && Date.now() + 4000 > deadline) break
    const hits = await webSearch(env, query, 5)
    const fromSearch = headshotFromHits(hits, name)
    if (fromSearch && (!best || fromSearch.confidence > best.confidence)) {
      best = fromSearch
      if (best.confidence >= 0.8) return best
    }
    const pages = (hits || []).filter(
      (h) =>
        h?.url &&
        !/linkedin\.com|facebook\.com|instagram\.com|twitter\.com|x\.com|tiktok\.com/i.test(h.url)
    )
    if (!pages.length) continue

    const ranked = await rankWithAi(
      env,
      `Pick the best web page likely to show a profile photo or headshot of "${name}"${
        company ? ` (${company}, ${countryLabelOf(country)})` : ''
      }. Prefer official bios, news profiles, company people pages, or speaker listings that include a face photo. Reject social networks and pure logo/icon pages.`,
      pages.slice(0, 5)
    )

    const toTry = []
    if (ranked.pick?.url) toTry.push(ranked.pick)
    for (const hit of pages.slice(0, 2)) {
      if (!toTry.some((item) => item.url === hit.url)) toTry.push(hit)
    }

    for (const page of toTry) {
      if (deadline && Date.now() + 3000 > deadline) break
      const found = await scrapeHeadshotFromPage(page.url, name, domain)
      if (!found?.value) continue
      const boosted = {
        ...found,
        confidence: Math.max(
          found.confidence,
          ranked.pick?.url === page.url ? ranked.confidence || 0 : 0
        ),
        source: found.source || 'web_search'
      }
      if (!best || boosted.confidence > best.confidence) best = boosted
      if (best.confidence >= 0.8) return best
    }
  }
  return best
}

function nameVariants(name) {
  const parts = String(name || '')
    .trim()
    .split(/\s+/)
    .filter(Boolean)
  const out = new Set([name.trim()])
  if (parts.length >= 2) {
    out.add(`${parts[parts.length - 1]} ${parts[0]}`)
    out.add(parts.filter((_, i) => i !== 1 || parts.length === 2).join(' '))
  }
  return [...out].filter(Boolean)
}

async function patchContact(sb, env, id, profileId, body) {
  await sb(
    env,
    `app_contacts?id=eq.${encodeURIComponent(id)}&profile_id=eq.${encodeURIComponent(profileId)}`,
    {
      method: 'PATCH',
      body: { ...body, updated_at: new Date().toISOString() },
      prefer: 'return=minimal'
    }
  )
}

async function patchStage(sb, env, contactId, profileId, enrichment, stage) {
  enrichment.stage = stage
  await patchContact(sb, env, contactId, profileId, {
    status: 'enriching',
    enrichment,
    enrichment_stage: stage,
    error: ''
  })
}

async function persistLiveMedia(sb, env, contactId, profileId, enrichment) {
  const photo = enrichment.photo?.value || ''
  const logo = enrichment.logo?.value || ''
  await patchContact(sb, env, contactId, profileId, {
    status: 'enriching',
    enrichment,
    logo_url: logo,
    photo_url: displayPhotoUrl(photo),
    // banner_url is logo-only for clients that still read it as header media
    banner_url: logo,
    website: enrichment.website?.value || '',
    linkedin_url: enrichment.linkedin?.value || ''
  })
}

function openaiEnrichKey(env) {
  return String(
    env.OPENAI_BUSINESS_CARD_OCR_KEY ||
      env.openai_business_card_ocr_key ||
      env.OPENAI_API_KEY ||
      ''
  )
    .trim()
    .replace(/^["']|["']$/g, '')
}

function braveKey(env) {
  return String(env.BRAVE_SEARCH_API_KEY || env.brave_search_api_key || '')
    .trim()
    .replace(/^["']|["']$/g, '')
}

function normalizeBraveWeb(payload) {
  const rows = payload?.web?.results || payload?.results || []
  return (Array.isArray(rows) ? rows : [])
    .map((item) => ({
      title: String(item.title || '').trim(),
      url: String(item.url || item.link || '').trim(),
      description: String(item.description || item.snippet || '').trim(),
      imageUrl: String(
        item.thumbnail?.src || item.thumbnail || item.image || item.meta_url?.favicon || ''
      ).trim()
    }))
    .filter((item) => item.url)
}

function normalizeBraveImages(payload) {
  const rows = payload?.results || payload?.images?.results || []
  return (Array.isArray(rows) ? rows : [])
    .map((item) => ({
      title: String(item.title || '').trim(),
      url: String(item.url || item.source || item.page_url || '').trim(),
      description: String(item.description || '').trim(),
      imageUrl: String(
        item.properties?.url || item.thumbnail?.src || item.thumbnail || item.src || ''
      ).trim()
    }))
    .filter((item) => item.imageUrl && !isJunkImageUrl(item.imageUrl) && !isSvgSource(item.imageUrl))
}

async function braveSearch(env, query, { limit = 8, type = 'web' } = {}) {
  const key = braveKey(env)
  const q = String(query || '').trim().slice(0, 400)
  if (!key || !q) return []
  const endpoint =
    type === 'images'
      ? 'https://api.search.brave.com/res/v1/images/search'
      : 'https://api.search.brave.com/res/v1/web/search'
  try {
    const url = new URL(endpoint)
    url.searchParams.set('q', q)
    url.searchParams.set('count', String(Math.min(20, Math.max(1, limit))))
    if (type === 'web') url.searchParams.set('text_decorations', 'false')
    const res = await fetch(url.toString(), {
      headers: {
        Accept: 'application/json',
        'X-Subscription-Token': key
      },
      signal: AbortSignal.timeout(10000)
    })
    if (!res.ok) return []
    const payload = await res.json()
    return type === 'images' ? normalizeBraveImages(payload) : normalizeBraveWeb(payload)
  } catch {
    return []
  }
}

async function openaiJson(env, { system, user, maxTokens = 900 }) {
  const key = openaiEnrichKey(env)
  if (!key) return null
  try {
    const res = await fetch('https://api.openai.com/v1/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${key}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({
        model: 'gpt-4o-mini',
        temperature: 0,
        max_tokens: maxTokens,
        response_format: { type: 'json_object' },
        messages: [
          { role: 'system', content: system },
          { role: 'user', content: user }
        ]
      }),
      signal: AbortSignal.timeout(22000)
    })
    if (!res.ok) return null
    const payload = await res.json()
    const text = String(payload?.choices?.[0]?.message?.content || '').trim()
    const match = text.match(/\{[\s\S]*\}/)
    if (!match) return null
    return JSON.parse(match[0])
  } catch {
    return null
  }
}

function clipQueryList(list, max = 6) {
  return (Array.isArray(list) ? list : [])
    .map((q) => String(q || '').replace(/\s+/g, ' ').trim().slice(0, 400))
    .filter(Boolean)
    .slice(0, max)
}

function seedsBlock(seeds) {
  return `Seeds (user-entered / confirmed — preferred when clear):
name=${seeds.name || ''}
company=${seeds.company || ''}
title=${seeds.title || ''}
email=${seeds.email || ''}
phone=${seeds.phone || ''}
website=${seeds.website || ''}
location=${seeds.location || ''}
country=${seeds.country || ''}

Raw transcript (OCR dump or manual-entry text; may contain typos / ambiguity — use as evidence, not gospel):
${String(seeds.ocrRaw || '').slice(0, 6000) || '(none)'}`
}

/** Round A: normalize OCR typos and invent search queries. */
async function openaiPlanResearch(env, seeds) {
  const parsed = await openaiJson(env, {
    system:
      'You are a CRM research agent for both scanned cards and manual contact entry. Correct likely typos (OCR or typing) using email domain, phone country codes, and world knowledge when strongly supported. Do not invent emails or phone numbers. Prefer empty over wrong. Invent precise web and image search queries to verify the person and company. Reply JSON only.',
    user: `${seedsBlock(seeds)}

Return JSON:
{"normalized":{"name":"","company":"","title":"","email":"","phone":"","website":"","location":""},"corrections":["why a seed was fixed"],"queries":{"web":["..."],"images":["..."]},"confidence":0-1}
Include LinkedIn person, official company site, and headshot-oriented image queries when useful.`,
    maxTokens: 800
  })
  if (!parsed || typeof parsed !== 'object') {
    return {
      normalized: {
        name: seeds.name,
        company: seeds.company,
        title: seeds.title,
        email: seeds.email,
        phone: seeds.phone,
        website: seeds.website,
        location: seeds.location
      },
      corrections: [],
      queries: {
        web: [
          `${quote(seeds.name)} ${quote(seeds.company)} ${seeds.country}`.replace(/\s+/g, ' ').trim(),
          `site:linkedin.com/in ${seeds.name} ${seeds.company}`.replace(/\s+/g, ' ').trim(),
          websiteQuery(seeds.company, seeds.country)
        ].filter(Boolean),
        images: [photoQuery(seeds.name, seeds.company)].filter(Boolean)
      },
      confidence: 0.3
    }
  }
  const n = parsed.normalized && typeof parsed.normalized === 'object' ? parsed.normalized : {}
  const q = parsed.queries && typeof parsed.queries === 'object' ? parsed.queries : {}
  return {
    normalized: {
      name: String(n.name || seeds.name || '').trim() || seeds.name,
      company: String(n.company || seeds.company || '').trim() || seeds.company,
      title: String(n.title || seeds.title || '').trim(),
      email: String(n.email || seeds.email || '').trim().toLowerCase(),
      phone: String(n.phone || seeds.phone || '').trim(),
      website: String(n.website || seeds.website || '').trim(),
      location: String(n.location || seeds.location || '').trim()
    },
    corrections: Array.isArray(parsed.corrections)
      ? parsed.corrections.map((c) => String(c || '').trim()).filter(Boolean).slice(0, 8)
      : [],
    queries: {
      web: clipQueryList(q.web, 6),
      images: clipQueryList(q.images, 6)
    },
    confidence: Math.max(0, Math.min(1, Number(parsed.confidence) || 0))
  }
}

function formatHitsForPrompt(hits) {
  return (hits || [])
    .slice(0, 18)
    .map(
      (h, i) =>
        `${i + 1}. ${h.title}\n${h.url}\n${h.description}${h.imageUrl ? `\nimage:${h.imageUrl}` : ''}`
    )
    .join('\n\n')
}

/** Round C: judge search hits into high-accuracy candidates. */
async function openaiJudgeHits(env, { seeds, normalized, hits, round }) {
  const parsed = await openaiJson(env, {
    system:
      'You are a CRM research agent judging web/image search hits. Accuracy over recall: leave fields empty rather than guess. Prefer official company domains and linkedin.com/in for the same person+company. Reject logos-as-faces, LinkedIn aero sprites, icons, stock photos of wrong people. Require evidence in the hits. Never invent URLs. Reply JSON only.',
    user: `${seedsBlock(seeds)}

Normalized (from prior pass):
${JSON.stringify(normalized || {})}

Search hits (round ${round}):
${formatHitsForPrompt(hits) || '(none)'}

Return JSON:
{"confidence":0-1,"linkedin":"","website":"","photo":"","title":"","about":"","location":"","domain":"","canonicalCompany":"","needMoreSearch":false,"followUpQueries":{"web":[],"images":[]},"rejectPhotoReason":"","notes":""}
photo must be an image URL from hits. about max 160 chars. Set needMoreSearch true only if critical fields are missing and specific follow-up queries would help.`,
    maxTokens: 900
  })
  if (!parsed || typeof parsed !== 'object') {
    return {
      confidence: 0,
      fields: {},
      needMoreSearch: false,
      followUpQueries: { web: [], images: [] },
      notes: ''
    }
  }
  const photo = String(parsed.photo || '').trim()
  const follow = parsed.followUpQueries && typeof parsed.followUpQueries === 'object'
    ? parsed.followUpQueries
    : {}
  return {
    confidence: Math.max(0, Math.min(1, Number(parsed.confidence) || 0)),
    fields: {
      linkedin: String(parsed.linkedin || '').trim(),
      website: String(parsed.website || '').trim(),
      photo: photo && !isJunkImageUrl(photo) && !isSvgSource(photo) ? photo : '',
      title: String(parsed.title || '').trim(),
      about: clipAbout(String(parsed.about || '').trim()),
      location: String(parsed.location || '').trim(),
      domain: String(parsed.domain || '')
        .trim()
        .toLowerCase()
        .replace(/^www\./, ''),
      canonicalCompany: String(parsed.canonicalCompany || '').trim()
    },
    needMoreSearch: parsed.needMoreSearch === true,
    followUpQueries: {
      web: clipQueryList(follow.web, 6),
      images: clipQueryList(follow.images, 6)
    },
    rejectPhotoReason: String(parsed.rejectPhotoReason || '').trim(),
    notes: String(parsed.notes || '').trim()
  }
}

async function runQueryBatch(env, queries, { preferCloudflare = true } = {}) {
  const hits = []
  const webQs = clipQueryList(queries?.web, 6)
  const imageQs = clipQueryList(queries?.images, 6)

  async function searchWeb(q) {
    if (preferCloudflare) {
      let batch = await webSearch(env, q, 6)
      if (!batch.length) batch = await braveSearch(env, q, { limit: 8, type: 'web' })
      return batch
    }
    let batch = await braveSearch(env, q, { limit: 8, type: 'web' })
    if (!batch.length) batch = await webSearch(env, q, 6)
    return batch
  }

  async function searchImages(q) {
    // Profile photos: Cloudflare first — Brave image search is weaker for headshots.
    if (preferCloudflare) {
      let batch = await webSearch(env, q, 6)
      if (!batch.length) {
        batch = await braveSearch(env, q, { limit: 8, type: 'images' })
      }
      return batch
    }
    let batch = await braveSearch(env, q, { limit: 8, type: 'images' })
    if (!batch.length) batch = await webSearch(env, q, 5)
    return batch
  }

  for (const q of webQs) {
    hits.push(...(await searchWeb(q)))
  }
  for (const q of imageQs) {
    hits.push(...(await searchImages(q)))
  }
  const seen = new Set()
  return hits.filter((h) => {
    const key = `${h.url}|${h.imageUrl}`
    if (seen.has(key)) return false
    seen.add(key)
    return true
  })
}

function applyMatchedFields(enrichment, fields, source, minConfidence = 0.55) {
  if (!fields) return
  const conf = Math.max(minConfidence, 0.55)
  if (fields.linkedin) {
    enrichment.linkedin = candidate(fields.linkedin, conf, source)
  }
  if (fields.website && (!enrichment.website || enrichment.website.source !== 'user')) {
    enrichment.website = candidate(fields.website, conf, source)
  }
  if (fields.photo) {
    enrichment.photo = candidate(fields.photo, conf, source)
  }
  if (fields.title && (!enrichment.title || enrichment.title.source !== 'user')) {
    enrichment.title = candidate(fields.title, conf, source)
  }
  if (fields.about && (!enrichment.about || enrichment.about.source !== 'user')) {
    enrichment.about = candidate(clipAbout(fields.about), conf, source)
  }
  if (fields.location && (!enrichment.location || enrichment.location.source !== 'user')) {
    enrichment.location = candidate(fields.location, conf, source)
  }
  if (fields.canonicalCompany) enrichment.suggestedCompany = fields.canonicalCompany
}

export async function runContactEnrichment(
  env,
  sb,
  {
    profileId,
    contactId,
    name,
    company,
    email,
    phone = '',
    country,
    title: knownTitle = '',
    about: knownAbout = '',
    location: knownLocation = '',
    website: knownWebsite = '',
    ocrRaw = ''
  }
) {
  const enrichment = {
    companyCandidates: [],
    linkedin: null,
    website: knownWebsite ? candidate(knownWebsite, 1, 'user') : null,
    photo: null,
    logo: null,
    banner: null,
    title: knownTitle ? candidate(knownTitle, 1, 'user') : null,
    about: knownAbout ? candidate(clipAbout(knownAbout), 1, 'user') : null,
    location: knownLocation ? candidate(knownLocation, 1, 'user') : null,
    suggestedCompany: '',
    ocrRaw: String(ocrRaw || '').slice(0, 8000),
    stage: 'Starting…'
  }

  const countryLabel = countryLabelOf(country)
  const seeds = {
    name,
    company,
    title: knownTitle,
    email,
    phone,
    website: knownWebsite,
    location: knownLocation,
    country: countryLabel,
    ocrRaw: enrichment.ocrRaw
  }
  let companyRow = null
  const deadline = Date.now() + 45000
  const hasTime = (needMs = 2500) => Date.now() + needMs < deadline

  const finish = async (status = 'ready', error = '') => {
    enrichment.stage = ''
    enrichment.banner = null
    delete enrichment.ocrRaw
    const logo = enrichment.logo?.value || ''
    await patchContact(sb, env, contactId, profileId, {
      status,
      enrichment,
      enrichment_stage: '',
      website: enrichment.website?.value || '',
      linkedin_url: enrichment.linkedin?.value || '',
      logo_url: logo,
      photo_url: displayPhotoUrl(enrichment.photo?.value),
      banner_url: logo,
      about: enrichment.about?.value || knownAbout || '',
      location: enrichment.location?.value || knownLocation || '',
      error
    })
  }

  try {
    await patchStage(sb, env, contactId, profileId, enrichment, 'Planning search…')

    const plan = await openaiPlanResearch(env, seeds)
    const normalized = plan.normalized
    // Soft-correct display seeds when OpenAI is confident (never invent email/phone)
    if (plan.confidence >= 0.55) {
      if (normalized.title && (!enrichment.title || enrichment.title.source !== 'user')) {
        enrichment.title = candidate(normalized.title, plan.confidence, 'openai.normalize')
      }
      if (normalized.location && (!enrichment.location || enrichment.location.source !== 'user')) {
        enrichment.location = candidate(normalized.location, plan.confidence, 'openai.normalize')
      }
      if (normalized.website && (!enrichment.website || enrichment.website.source !== 'user')) {
        enrichment.website = candidate(normalized.website, plan.confidence, 'openai.normalize')
      }
      if (normalized.company) enrichment.suggestedCompany = normalized.company
    }

    let hits = []
    await patchStage(sb, env, contactId, profileId, enrichment, 'Researching…')
    // Cloudflare primary (photos); Brave only if CF returns nothing.
    hits = await runQueryBatch(env, plan.queries, { preferCloudflare: true })
    if (!hits.length && hasTime(4000) && braveKey(env)) {
      hits = await runQueryBatch(
        env,
        {
          web: plan.queries.web.length
            ? plan.queries.web
            : [
                `${quote(normalized.name || name)} ${quote(normalized.company || company)} ${countryLabel}`,
                `site:linkedin.com/in ${normalized.name || name} ${normalized.company || company}`,
                websiteQuery(normalized.company || company, countryLabel)
              ],
          images: plan.queries.images.length
            ? plan.queries.images
            : [photoQuery(normalized.name || name, normalized.company || company)]
        },
        { preferCloudflare: false }
      )
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Verifying…')
    let judgment = await openaiJudgeHits(env, {
      seeds,
      normalized,
      hits,
      round: 1
    })

    // One follow-up research round when the brain asks for more evidence
    if (
      judgment.needMoreSearch &&
      hasTime(8000) &&
      (judgment.followUpQueries.web.length || judgment.followUpQueries.images.length)
    ) {
      await patchStage(sb, env, contactId, profileId, enrichment, 'Researching more…')
      const more = await runQueryBatch(env, judgment.followUpQueries, {
        preferCloudflare: true
      })
      if (!more.length && braveKey(env)) {
        hits = [
          ...hits,
          ...(await runQueryBatch(env, judgment.followUpQueries, {
            preferCloudflare: false
          }))
        ]
      } else {
        hits = [...hits, ...more]
      }
      const seen = new Set()
      hits = hits.filter((h) => {
        const key = `${h.url}|${h.imageUrl}`
        if (seen.has(key)) return false
        seen.add(key)
        return true
      })
      judgment = await openaiJudgeHits(env, {
        seeds,
        normalized,
        hits,
        round: 2
      })
    }

    if (judgment.confidence >= 0.45) {
      applyMatchedFields(enrichment, judgment.fields, 'openai.research', judgment.confidence)
      await persistLiveMedia(sb, env, contactId, profileId, enrichment)
    } else if (hits.length) {
      // Low confidence: only take LinkedIn / photo heuristics, leave rest empty
      const personName = normalized.name || name
      const linkedinHits = collectLinkedinHits(hits)
      const heuristic = pickBestLinkedin(personName, linkedinHits)
      if (heuristic?.hit?.url) {
        enrichment.linkedin = candidate(heuristic.hit.url, 0.5, 'web_search')
      }
      const photoHit = headshotFromHits(hits, personName)
      if (photoHit) enrichment.photo = photoHit
      await persistLiveMedia(sb, env, contactId, profileId, enrichment)
    }

    const fromEmail = emailDomain(normalized.email || email)
    let domain =
      (judgment.confidence >= 0.7 && judgment.fields?.domain) ||
      fromEmail ||
      normalizeDomain(enrichment.website?.value || normalized.website || knownWebsite) ||
      domainFromUrl(enrichment.website?.value || normalized.website || '') ||
      ''

    await patchStage(sb, env, contactId, profileId, enrichment, 'Verifying company…')
    const seededWebsite =
      enrichment.website?.value ||
      normalized.website ||
      knownWebsite ||
      (fromEmail ? `https://${fromEmail}` : '') ||
      (domain ? `https://${domain}` : '')
    companyRow = await resolveCompany(env, sb, {
      name: enrichment.suggestedCompany || normalized.company || company,
      website: seededWebsite,
      cacheLogo: true
    })
    if (companyRow?.domain) {
      domain = companyRow.domain
      enrichment.companyCandidates = [
        candidate(companyRow.domain, 0.9, companyRow.source || 'logo.dev', {
          name: companyRow.name,
          logoUrl: displayLogoUrl(companyRow)
        })
      ]
      enrichment.suggestedCompany =
        companyRow.name || enrichment.suggestedCompany || normalized.company || company
      if (!enrichment.website?.value) {
        enrichment.website = candidate(`https://${companyRow.domain}`, 0.85, 'companies')
      }
      await patchContact(sb, env, contactId, profileId, {
        company_id: companyRow.id,
        enrichment
      })
    }

    // Logo.dev only after a trusted domain
    if (domain && (judgment.confidence >= 0.7 || fromEmail || companyRow?.domain)) {
      await patchStage(sb, env, contactId, profileId, enrichment, 'Finding logo…')
      const logoDisplay = displayLogoUrl(companyRow) || logoCdnUrl(env, domain)
      if (logoDisplay) {
        enrichment.logo = candidate(logoDisplay, 0.95, 'logo.dev.cdn')
        enrichment.banner = null
        await persistLiveMedia(sb, env, contactId, profileId, enrichment)
      }
      const brand = await fetchBrand(env, domain)
      if (brand) {
        if (!enrichment.suggestedCompany && brand.name) enrichment.suggestedCompany = brand.name
        if (!enrichment.about?.value && brand.description) {
          enrichment.about = candidate(clipAbout(brand.description), 0.75, 'logo.dev.brand')
        }
        if (!enrichment.location?.value) {
          const fromBrand = brandAddress(brand)
          if (fromBrand) enrichment.location = candidate(fromBrand, 0.75, 'logo.dev.brand')
        }
      }
    }

    if (enrichment.photo?.value) {
      if (isJunkImageUrl(enrichment.photo.value) || isSvgSource(enrichment.photo.value)) {
        enrichment.photo = null
        await persistLiveMedia(sb, env, contactId, profileId, enrichment)
      } else {
        const stored = await downloadToMedia(
          env,
          profileId,
          contactId,
          'photo',
          enrichment.photo.value
        )
        if (stored) {
          enrichment.photo = { ...enrichment.photo, value: stored }
        } else if (
          isBlockedPhotoHotlink(enrichment.photo.value) ||
          /licdn\.com|linkedin\.com/i.test(enrichment.photo.value)
        ) {
          enrichment.photo = null
        }
        await persistLiveMedia(sb, env, contactId, profileId, enrichment)
      }
    } else if (domain && hasTime(3000)) {
      await patchStage(sb, env, contactId, profileId, enrichment, 'Finding photo…')
      try {
        const staff = await findStaffPhoto(
          env,
          domain,
          normalized.name || name,
          normalized.company || company,
          country,
          deadline
        )
        if (staff?.value && !isJunkImageUrl(staff.value) && !isSvgSource(staff.value)) {
          const stored = await downloadToMedia(env, profileId, contactId, 'photo', staff.value)
          if (stored) {
            enrichment.photo = candidate(stored, staff.confidence, staff.source, {
              pageUrl: staff.pageUrl
            })
          } else if (
            !isBlockedPhotoHotlink(staff.value) &&
            !/licdn\.com|linkedin\.com/i.test(staff.value)
          ) {
            enrichment.photo = candidate(staff.value, staff.confidence, staff.source, {
              pageUrl: staff.pageUrl
            })
          }
          await persistLiveMedia(sb, env, contactId, profileId, enrichment)
        }
      } catch {
        /* leave photo empty */
      }
    }

    enrichment.banner = null
    await finish('ready')
  } catch (err) {
    try {
      await finish('failed', err?.message || 'Enrichment failed')
    } catch {
      /* ignore persist failure */
    }
  }
}

export async function maybeFinalizeStaleEnrichment(env, sb, row, maxAgeMs = 40000) {
  if (!row || String(row.status || '') !== 'enriching') return row
  const updated = Date.parse(String(row.updated_at || '')) || 0
  if (updated && Date.now() - updated < maxAgeMs) return row
  const enrichment = { ...(row.enrichment || {}), stage: '' }
  await sb(
    env,
    `app_contacts?id=eq.${encodeURIComponent(row.id)}&profile_id=eq.${encodeURIComponent(row.profile_id)}`,
    {
      method: 'PATCH',
      body: {
        status: 'ready',
        enrichment,
        enrichment_stage: '',
        website: enrichment.website?.value || row.website || '',
        linkedin_url: enrichment.linkedin?.value || row.linkedin_url || '',
        logo_url: enrichment.logo?.value || row.logo_url || '',
        photo_url: displayPhotoUrl(enrichment.photo?.value || row.photo_url),
        banner_url: enrichment.logo?.value || row.logo_url || '',
        about: enrichment.about?.value || row.about || '',
        location: enrichment.location?.value || row.location || '',
        updated_at: new Date().toISOString()
      },
      prefer: 'return=minimal'
    }
  )
  return {
    ...row,
    status: 'ready',
    enrichment,
    enrichment_stage: '',
    website: enrichment.website?.value || row.website || '',
    linkedin_url: enrichment.linkedin?.value || row.linkedin_url || '',
    photo_url: displayPhotoUrl(enrichment.photo?.value || row.photo_url),
    logo_url: enrichment.logo?.value || row.logo_url || '',
    banner_url: enrichment.logo?.value || row.logo_url || '',
    about: enrichment.about?.value || row.about || '',
    location: enrichment.location?.value || row.location || ''
  }
}

/** Lightweight owner-profile lookup after signup: headshot + company logo. */
export async function enrichOwnerProfile(
  env,
  sb,
  {
    name = '',
    company = '',
    website = '',
    country = 'NA',
    needPhoto = true,
    needBanner = true
  } = {}
) {
  const person = String(name || '').trim()
  const org = String(company || '').trim()
  const site = String(website || '').trim()
  const place = String(country || 'NA').trim() || 'NA'
  const deadline = Date.now() + 22000
  let logo = ''
  let domain = ''
  let resolvedWebsite = site

  if ((needBanner || needPhoto) && (org || site)) {
    try {
      const row = await resolveCompany(env, sb, { name: org, website: site, cacheLogo: true })
      if (row) {
        domain = String(row.domain || '').trim()
        logo = displayLogoUrl(row, env)
        if (!resolvedWebsite && domain) resolvedWebsite = `https://${domain}`
      }
    } catch {
      /* leave logo empty */
    }
  }

  let photo = ''
  if (needPhoto && person) {
    try {
      const hit = await findStaffPhoto(env, domain, person, org, place, deadline)
      const value = String(hit?.value || '').trim()
      if (value && !/licdn\.com|linkedin\.com/i.test(value)) photo = value
    } catch {
      /* leave photo empty */
    }
  }

  return {
    photo,
    logo: needBanner ? logo : '',
    banner: needBanner ? logo : '',
    website: resolvedWebsite
  }
}

export function serializeContactRow(row, env = null) {
  const enrichment = row.enrichment || {}
  const company = row.companies || row.company_row || null
  const logoFromCompany = displayLogoUrl(company, env)
  return {
    id: row.id,
    profileId: row.profile_id,
    peerProfileId: row.peer_profile_id || '',
    leadSource: row.lead_source || '',
    name: row.name || '',
    phone: row.phone || '',
    email: row.email || '',
    company: row.company || '',
    companyId: row.company_id || company?.id || '',
    title: row.title || '',
    about: row.about || '',
    location: row.location || '',
    country: row.country || 'NA',
    website: row.website || '',
    linkedinUrl: row.linkedin_url || '',
    photoUrl: displayPhotoUrl(row.photo_url),
    logoUrl: logoFromCompany || row.logo_url || '',
    bannerUrl: logoFromCompany || row.logo_url || '',
    status: row.status || 'enriching',
    enrichmentStage: row.enrichment_stage || enrichment.stage || '',
    enrichment,
    error: row.error || '',
    createdAt: row.created_at || '',
    updatedAt: row.updated_at || ''
  }
}
