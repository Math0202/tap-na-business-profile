/**
 * Contact enrichment: Web Search + Logo.dev company resolve (Search once) + public site fetch.
 * Logos: companies table CDN URL (display) / optional Logo API self-host — never scrape img.logo.dev.
 * No LinkedIn HTML scraping. Person photos/banners stored in contact-media.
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
    const out = await env.AI.run('@cf/meta/llama-3.2-3b-instruct', {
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
    const text = String(out?.response || out?.result?.response || '').trim()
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
    const out = await env.AI.run('@cf/meta/llama-3.2-3b-instruct', {
      messages: [
        {
          role: 'system',
          content: 'Extract only facts present in the evidence. Never invent. Reply JSON only.'
        },
        { role: 'user', content: `${task}\n\nEvidence:\n${evidence}\n\nJSON: {"value":"...","confidence":0-1}` }
      ],
      max_tokens: 160
    })
    const text = String(out?.response || out?.result?.response || '').trim()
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
  if (isSvgSource(sourceUrl)) return ''
  try {
    const url = new URL(sourceUrl)
    // Never scrape Logo.dev CDN for self-host (fair use). Use companies.cacheCompanyLogoFromApi instead.
    if (url.hostname.includes('img.logo.dev') || url.hostname === 'logo.dev') return ''
    const res = await fetch(url.toString(), {
      headers: FETCH_HEADERS,
      redirect: 'follow',
      signal: AbortSignal.timeout(12000)
    })
    if (!res.ok) return ''
    const type = res.headers.get('content-type') || 'image/png'
    if (!type.startsWith('image/') || isSvgSource(sourceUrl, type)) return ''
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
  await patchContact(sb, env, contactId, profileId, {
    status: 'enriching',
    enrichment,
    logo_url: enrichment.logo?.value || '',
    photo_url: photo,
    banner_url: enrichment.logo?.value || photo || enrichment.banner?.value || '',
    website: enrichment.website?.value || '',
    linkedin_url: enrichment.linkedin?.value || ''
  })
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
    country,
    title: knownTitle = '',
    about: knownAbout = '',
    location: knownLocation = '',
    website: knownWebsite = ''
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
    stage: 'Starting…'
  }

  const countryLabel = countryLabelOf(country)
  const fromEmail = emailDomain(email)
  let companyRow = null
  const deadline = Date.now() + 22000
  const hasTime = (needMs = 3000) => Date.now() + needMs < deadline

  const finish = async (status = 'ready', error = '') => {
    enrichment.stage = ''
    await patchContact(sb, env, contactId, profileId, {
      status,
      enrichment,
      enrichment_stage: '',
      website: enrichment.website?.value || '',
      linkedin_url: enrichment.linkedin?.value || '',
      logo_url: enrichment.logo?.value || '',
      photo_url: enrichment.photo?.value || '',
      banner_url:
        enrichment.logo?.value ||
        enrichment.photo?.value ||
        enrichment.banner?.value ||
        '',
      about: enrichment.about?.value || knownAbout || '',
      location: enrichment.location?.value || knownLocation || '',
      error
    })
  }

  try {
    await patchStage(sb, env, contactId, profileId, enrichment, 'Starting…')

    const webProbe = await probeWebSearch(
      env,
      `${name} ${company} ${countryLabel}`.replace(/\s+/g, ' ').trim(),
      2
    )
    let webSearchWarning = ''
    if (!webProbe.ok) {
      if (webProbe.error?.includes('402')) {
        webSearchWarning =
          'LinkedIn, photos, and address need Cloudflare AI Gateway web search. Add gateway credits or Ceramic/Exa/Linkup API keys on the default gateway.'
      } else if (webProbe.error?.includes('binding missing')) {
        webSearchWarning = 'Web search binding is missing on this Worker deployment.'
      }
      if (webSearchWarning) {
        await patchContact(sb, env, contactId, profileId, { error: webSearchWarning })
      }
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding company…')
    const seededWebsite = knownWebsite || (fromEmail ? `https://${fromEmail}` : '')
    companyRow = await resolveCompany(env, sb, {
      name: company,
      website: seededWebsite,
      cacheLogo: true
    })
    if (companyRow?.domain) {
      enrichment.companyCandidates = [
        candidate(companyRow.domain, 0.9, companyRow.source || 'logo.dev', {
          name: companyRow.name,
          logoUrl: displayLogoUrl(companyRow)
        })
      ]
      enrichment.suggestedCompany = companyRow.name || company
      if (!enrichment.website?.value) {
        enrichment.website = candidate(`https://${companyRow.domain}`, 0.85, 'companies')
      }
      await patchContact(sb, env, contactId, profileId, {
        company_id: companyRow.id,
        enrichment
      })
    }

    let domain = companyRow?.domain || fromEmail || normalizeDomain(knownWebsite) || ''
    if (!domain) {
      const websiteHits = [
        ...(await webSearch(env, websiteQuery(company, countryLabel), 5)),
        ...(await webSearch(env, aboutCompanyQuery(company, countryLabel), 3))
      ]
      const websiteRank = await rankWithAi(
        env,
        `Pick the official company website for "${company}" in ${countryLabel}.`,
        websiteHits
      )
      if (websiteRank.pick && websiteRank.confidence >= 0.4) {
        enrichment.website = candidate(websiteRank.pick.url, websiteRank.confidence, 'web_search')
        domain = domain || domainFromUrl(websiteRank.pick.url)
      }
      if (websiteRank.canonicalCompany) enrichment.suggestedCompany = websiteRank.canonicalCompany
      if (domain) {
        companyRow = await resolveCompany(env, sb, {
          name: enrichment.suggestedCompany || company,
          website: `https://${domain}`,
          cacheLogo: true
        })
        if (companyRow?.id) {
          await patchContact(sb, env, contactId, profileId, { company_id: companyRow.id })
        }
      }
    }

    // Brand API only when we still need about/banner extras — not for logo display.
    const brand = domain ? await fetchBrand(env, domain) : null
    if (brand) {
      if (!enrichment.suggestedCompany && brand.name) enrichment.suggestedCompany = brand.name
      if (!enrichment.about?.value && brand.description) {
        enrichment.about = candidate(clipAbout(brand.description), 0.9, 'logo.dev.brand')
      }
      if (!enrichment.website?.value && brand.domain) {
        enrichment.website = candidate(`https://${brand.domain}`, 0.75, 'logo.dev.brand')
      }
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding logo…')
    const logoDisplay = displayLogoUrl(companyRow) || logoCdnUrl(env, domain)
    if (logoDisplay) {
      enrichment.logo = candidate(logoDisplay, 0.95, 'logo.dev.cdn')
      await persistLiveMedia(sb, env, contactId, profileId, enrichment)
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding LinkedIn…')
    const linkedinQueries = [
      `site:linkedin.com/in ${name} ${company}`.replace(/\s+/g, ' ').trim(),
      `${name} ${company} ${countryLabel} LinkedIn profile`.replace(/\s+/g, ' ').trim()
    ]
    let linkedinHits = []
    for (const q of linkedinQueries) {
      linkedinHits.push(...(await webSearch(env, q, 6)))
      if (collectLinkedinHits(linkedinHits).length) break
    }
    linkedinHits = collectLinkedinHits(linkedinHits)
    const linkedinRank = linkedinHits.length
      ? await rankWithAi(
          env,
          `Pick the best LinkedIn profile URL for person "${name}" at "${company}" in ${countryLabel}. Only linkedin.com/in links.`,
          linkedinHits
        )
      : { pick: null, confidence: 0 }
    const heuristic = pickBestLinkedin(name, linkedinHits)
    const chosen =
      linkedinRank.pick && linkedinRank.confidence >= 0.3
        ? linkedinRank.pick
        : heuristic?.hit
    if (chosen?.url) {
      enrichment.linkedin = candidate(
        chosen.url,
        Math.max(linkedinRank.confidence || 0, heuristic?.score ? 0.7 : 0.55),
        'web_search'
      )
      const facts = factsFromPersonHit(chosen)
      if (facts.title && (!enrichment.title || enrichment.title.source !== 'user')) {
        enrichment.title = candidate(facts.title, 0.7, 'linkedin_snippet')
      }
      if (facts.about && (!enrichment.about || enrichment.about.source !== 'user')) {
        enrichment.about = candidate(facts.about, 0.68, 'linkedin_snippet')
      }
      if (facts.location && !enrichment.location?.value) {
        enrichment.location = candidate(facts.location, 0.7, 'linkedin_snippet')
      }
      const photoHit = headshotFromHits(linkedinHits, name)
      if (photoHit && !enrichment.photo?.value) {
        enrichment.photo = photoHit
        await persistLiveMedia(sb, env, contactId, profileId, enrichment)
      }
    }

    if (hasTime() && (!enrichment.title || enrichment.title.source !== 'user')) {
      await patchStage(sb, env, contactId, profileId, enrichment, 'Finding job title…')
      const titleHits = await webSearch(env, titleQuery(name, company, knownTitle), 5)
      const titleEvidence = titleHits
        .slice(0, 5)
        .map((h) => `${h.title}\n${h.description}`)
        .join('\n\n')
      const titleExtract = await extractWithAi(
        env,
        `Extract the job title/position for "${name}" at "${company}". Return only the title string.`,
        titleEvidence
      )
      if (titleExtract.value && (!enrichment.title || enrichment.title.source !== 'user')) {
        enrichment.title = candidate(titleExtract.value, titleExtract.confidence, 'web_search')
      } else if (titleExtract.value && knownTitle && titleExtract.confidence >= 0.7) {
        enrichment.title = candidate(titleExtract.value, titleExtract.confidence, 'web_search')
      }
    }

    if (hasTime() && (!enrichment.about || enrichment.about.source !== 'user')) {
      await patchStage(sb, env, contactId, profileId, enrichment, 'Finding about…')
      const aboutHits = await webSearch(env, aboutPersonQuery(name, company), 5)
      const aboutEvidence = [
        ...aboutHits.slice(0, 4).map((h) => `${h.title}\n${h.description}`),
        brand?.description || ''
      ]
        .filter(Boolean)
        .join('\n\n')
      const aboutExtract = await extractWithAi(
        env,
        `Write one short About blurb (max 160 chars) for "${name}" at "${company}" using only evidence. Prefer person facts; else company description.`,
        aboutEvidence
      )
      if (aboutExtract.value) {
        enrichment.about = candidate(clipAbout(aboutExtract.value), aboutExtract.confidence, 'web_search')
      } else if (brand?.description) {
        enrichment.about = candidate(clipAbout(brand.description), 0.7, 'logo.dev.brand')
      }
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding company address…')
    if (!enrichment.location?.value) {
      const fromBrand = brandAddress(brand)
      if (fromBrand) {
        enrichment.location = candidate(fromBrand, 0.8, 'logo.dev.brand')
      }
    }
    if (hasTime() && !enrichment.location?.value) {
      const addressHits = await webSearch(
        env,
        companyAddressQuery(company, countryLabel, domain),
        5
      )
      const contactHits = await webSearch(
        env,
        `${quote(company)} ${countryLabel} contact address office`.replace(/\s+/g, ' ').trim(),
        4
      )
      const addressEvidence = [
        ...addressHits.slice(0, 5).map((h) => `${h.title}\n${h.url}\n${h.description}`),
        ...contactHits.slice(0, 3).map((h) => `${h.title}\n${h.url}\n${h.description}`),
        brand?.description || ''
      ]
        .filter(Boolean)
        .join('\n\n')
      const loc = await extractWithAi(
        env,
        `Extract the company office / physical address for "${company}" in ${countryLabel}. Prefer a full street address. If only city/region is stated, return that. Never invent an address.`,
        addressEvidence
      )
      if (loc.value && loc.confidence >= 0.35) {
        enrichment.location = candidate(loc.value, loc.confidence, 'web_search')
      }
    }

    if (!enrichment.logo) {
      await patchStage(sb, env, contactId, profileId, enrichment, 'Finding logo…')
      const fallbackLogo = displayLogoUrl(companyRow) || logoCdnUrl(env, domain) || faviconUrl(domain)
      if (fallbackLogo) {
        enrichment.logo = candidate(fallbackLogo, 0.8, 'logo.dev.cdn')
        await persistLiveMedia(sb, env, contactId, profileId, enrichment)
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
          enrichment.photo = {
            ...enrichment.photo,
            value: stored
          }
        } else if (/licdn\.com|linkedin\.com/i.test(enrichment.photo.value)) {
          // LinkedIn CDN URLs often are not fetchable/decodable — never leave them as photo_url.
          enrichment.photo = null
        }
        await persistLiveMedia(sb, env, contactId, profileId, enrichment)
      }
    } else if (hasTime()) {
      await patchStage(sb, env, contactId, profileId, enrichment, 'Finding photo…')
      try {
        const staff = await findStaffPhoto(env, domain, name, company, country, deadline)
        if (staff?.value && !isJunkImageUrl(staff.value) && !isSvgSource(staff.value)) {
          const stored = await downloadToMedia(env, profileId, contactId, 'photo', staff.value)
          if (stored) {
            enrichment.photo = candidate(stored, staff.confidence, staff.source, {
              pageUrl: staff.pageUrl
            })
            await persistLiveMedia(sb, env, contactId, profileId, enrichment)
          } else if (!/licdn\.com|linkedin\.com/i.test(staff.value)) {
            enrichment.photo = candidate(staff.value, staff.confidence, staff.source, {
              pageUrl: staff.pageUrl
            })
            await persistLiveMedia(sb, env, contactId, profileId, enrichment)
          }
        }
      } catch {
        /* leave photo empty — never stick on Finding photo… */
      }
    }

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
        photo_url: enrichment.photo?.value || row.photo_url || '',
        banner_url:
          enrichment.logo?.value ||
          row.logo_url ||
          enrichment.photo?.value ||
          row.photo_url ||
          enrichment.banner?.value ||
          row.banner_url ||
          '',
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
    photo_url: enrichment.photo?.value || row.photo_url || '',
    logo_url: enrichment.logo?.value || row.logo_url || '',
    banner_url:
      enrichment.logo?.value ||
      row.logo_url ||
      enrichment.photo?.value ||
      row.photo_url ||
      enrichment.banner?.value ||
      row.banner_url ||
      '',
    about: enrichment.about?.value || row.about || '',
    location: enrichment.location?.value || row.location || ''
  }
}

export function serializeContactRow(row, env = null) {
  const enrichment = row.enrichment || {}
  const company = row.companies || row.company_row || null
  const logoFromCompany = displayLogoUrl(company, env)
  return {
    id: row.id,
    profileId: row.profile_id,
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
    photoUrl: row.photo_url || '',
    logoUrl: logoFromCompany || row.logo_url || '',
    bannerUrl: logoFromCompany || row.logo_url || row.photo_url || row.banner_url || '',
    status: row.status || 'enriching',
    enrichmentStage: row.enrichment_stage || enrichment.stage || '',
    enrichment,
    error: row.error || '',
    updatedAt: row.updated_at || ''
  }
}
