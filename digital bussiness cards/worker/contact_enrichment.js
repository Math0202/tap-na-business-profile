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

export function staffQuery(domain, name) {
  return personPhotoQuery(domain, name)
}

export function bannerQuery(company, country) {
  return `${company} ${countryLabelOf(country)} brand banner`.replace(/\s+/g, ' ').trim()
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
  if (!env.AI?.websearch) return []
  try {
    const response = await env.AI.websearch({
      gatewayId: 'default',
      query,
      provider: 'ceramic',
      limit
    })
    const payload = await response.json()
    const items = payload?.result?.items || payload?.items || payload?.results || []
    return (Array.isArray(items) ? items : [])
      .map((item) => ({
        title: String(item.title || item.name || '').trim(),
        url: String(item.url || item.link || '').trim(),
        description: String(item.description || item.snippet || item.content || '').trim()
      }))
      .filter((item) => item.url)
  } catch {
    return []
  }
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
            'You rank web search hits for CRM enrichment in Namibia. Strongly prefer .na domains, Namibia-local company pages, and Namibia-based people over international brands with the same name (e.g. prefer ol.na / namassets.com.na over global twins). Prefer official company sites, staff/our-people pages, and linkedin.com/in profiles. Never invent URLs or facts.'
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

async function downloadToMedia(env, profileId, contactId, kind, sourceUrl) {
  if (!sourceUrl) return ''
  if (isSvgSource(sourceUrl)) return ''
  try {
    const url = new URL(sourceUrl)
    // Never scrape Logo.dev CDN for self-host (fair use). Use companies.cacheCompanyLogoFromApi instead.
    if (url.hostname.includes('img.logo.dev') || url.hostname === 'logo.dev') return ''
    const res = await fetch(url.toString(), {
      headers: { 'User-Agent': 'TapNaContactEnrichment/1.0' },
      redirect: 'follow'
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
      headers: { 'User-Agent': 'TapNaContactEnrichment/1.0' },
      redirect: 'follow'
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

function extractHeadshotNearName(html, name, pageUrl, domain) {
  const nameParts = String(name || '')
    .toLowerCase()
    .split(/\s+/)
    .filter((p) => p.length > 2)
  if (!nameParts.length) return null
  const lower = html.toLowerCase()
  if (!nameParts.every((p) => lower.includes(p))) return null

  const imgTagRe = /<img\b[^>]*>/gi
  let match
  const images = []
  while ((match = imgTagRe.exec(html))) {
    const tag = match[0]
    const src =
      tag.match(/\b(?:src|data-src)=["']([^"']+)["']/i)?.[1] ||
      tag.match(/\bsrcset=["']([^"'\s,]+)/i)?.[1]
    if (!src || /logo|icon|sprite|svg|favicon/i.test(src)) continue
    const alt = (tag.match(/\balt=["']([^"']*)["']/i)?.[1] || '').toLowerCase()
    const nearby = html
      .slice(Math.max(0, match.index - 400), match.index + tag.length + 400)
      .toLowerCase()
    const nameInAlt = nameParts.every((p) => alt.includes(p))
    const nameNearby = nameParts.every((p) => nearby.includes(p))
    if (!nameInAlt && !nameNearby) continue
    try {
      images.push({
        url: new URL(src, pageUrl).toString(),
        score: nameInAlt ? 2 : 1
      })
    } catch {
      /* skip */
    }
  }
  images.sort((a, b) => b.score - a.score)
  if (images[0]) {
    return candidate(images[0].url, 0.75, `staff:${domain || 'web'}`, { pageUrl })
  }

  const og =
    html.match(/property=["']og:image["'][^>]*content=["']([^"']+)["']/i) ||
    html.match(/content=["']([^"']+)["'][^>]*property=["']og:image["']/i)
  if (og?.[1] && !/logo|icon|sprite|svg/i.test(og[1])) {
    try {
      return candidate(new URL(og[1], pageUrl).toString(), 0.55, `staff:og:${domain || 'web'}`, {
        pageUrl
      })
    } catch {
      return null
    }
  }
  return null
}

function braveSearchKey(env) {
  return String(env.BRAVE_SEARCH_API_KEY || env.BRAVE_API_KEY || '')
    .trim()
    .replace(/^["']|["']$/g, '')
}

/** Brave Images API — preferred source for person profile photos. */
async function braveImageSearch(env, query, { count = 12, country = 'ALL' } = {}) {
  const key = braveSearchKey(env)
  const q = String(query || '').trim()
  if (!key || !q) return []
  try {
    const url = new URL('https://api.search.brave.com/res/v1/images/search')
    url.searchParams.set('q', q.slice(0, 400))
    url.searchParams.set('count', String(Math.min(200, Math.max(1, count))))
    url.searchParams.set('safesearch', 'strict')
    url.searchParams.set('search_lang', 'en')
    url.searchParams.set('country', country || 'ALL')
    const res = await fetch(url.toString(), {
      headers: {
        Accept: 'application/json',
        'Accept-Encoding': 'gzip',
        'X-Subscription-Token': key
      }
    })
    if (!res.ok) return []
    const payload = await res.json()
    const rows = Array.isArray(payload?.results) ? payload.results : []
    return rows
      .map((row) => {
        const imageUrl = String(row?.properties?.url || '').trim()
        const thumb = String(row?.thumbnail?.src || '').trim()
        const pageUrl = String(row?.url || '').trim()
        const source = String(row?.source || row?.meta_url?.hostname || '').trim().toLowerCase()
        const title = String(row?.title || '').trim()
        const confidence = String(row?.confidence || '').toLowerCase()
        const width = Number(row?.properties?.width) || 0
        const height = Number(row?.properties?.height) || 0
        return {
          imageUrl: imageUrl || thumb,
          thumb,
          pageUrl,
          source,
          title,
          confidence,
          width,
          height
        }
      })
      .filter((row) => row.imageUrl && /^https?:\/\//i.test(row.imageUrl))
  } catch {
    return []
  }
}

function pickBraveStaffImage(images, { name, domain, preferNa = true }) {
  const nameParts = String(name || '')
    .toLowerCase()
    .split(/\s+/)
    .filter((p) => p.length > 2)
  const host = String(domain || '')
    .toLowerCase()
    .replace(/^www\./, '')
  let best = null
  for (const row of images || []) {
    const hay = `${row.title} ${row.pageUrl} ${row.source} ${row.imageUrl}`.toLowerCase()
    if (/logo|icon|sprite|favicon|banner|svg|wordmark|brandmark/i.test(hay)) continue
    if (/\.svg(\?|#|$)/i.test(row.imageUrl)) continue
    let score = 0
    if (row.confidence === 'high') score += 3
    else if (row.confidence === 'medium') score += 2
    else score += 1
    if (host && (row.source.includes(host) || hay.includes(host))) score += 5
    if (preferNa && (/\.na\b/i.test(hay) || /\bnambia\b/i.test(hay))) score += 4
    if (nameParts.length && nameParts.every((p) => hay.includes(p))) score += 4
    else if (nameParts.some((p) => hay.includes(p))) score += 1
    if (row.width >= 120 && row.height >= 120) score += 1
    if (row.width > 0 && row.height > 0) {
      const ratio = row.width / row.height
      if (ratio >= 0.55 && ratio <= 1.35) score += 2
    }
    if (!best || score > best.score) {
      best = {
        score,
        url: row.imageUrl,
        pageUrl: row.pageUrl,
        confidence: Math.min(0.95, 0.45 + score * 0.06)
      }
    }
  }
  return best && best.score >= 4 ? best : best && best.score >= 2 ? best : null
}

async function findStaffPhoto(env, domain, name, company, country = 'NA') {
  const preferNa = !country || country === 'NA'
  const countryLabel = countryLabelOf(country)
  // Cap Brave calls — stop on first usable hit to avoid enrichment search loops.
  const braveQueries = [
    personPhotoQuery(domain, name),
    domain && name && preferNa ? `${domain} ${name} Namibia` : '',
    name && company ? `${name} ${company}${preferNa ? ' Namibia' : ''} photo` : ''
  ].filter(Boolean)
  const braveCountries = preferNa ? ['NA', 'ALL'] : ['ALL']
  let braveAttempts = 0
  const maxBraveAttempts = 4
  for (const query of braveQueries) {
    for (const braveCountry of braveCountries) {
      if (braveAttempts >= maxBraveAttempts) break
      braveAttempts += 1
      const images = await braveImageSearch(env, query, { count: 10, country: braveCountry })
      const pick = pickBraveStaffImage(images, { name, domain, preferNa })
      if (pick?.url) {
        return candidate(pick.url, pick.confidence, 'brave.images', {
          pageUrl: pick.pageUrl || ''
        })
      }
    }
    if (braveAttempts >= maxBraveAttempts) break
  }

  // Fallback: web search → open staff page → extract headshot near name (max 3 queries)
  const queries = [
    personPhotoQuery(domain, name),
    domain ? `site:${domain} ${name}` : '',
    photoQuery(name, company)
  ].filter(Boolean).slice(0, 3)
  let best = null
  for (const query of queries) {
    const hits = await webSearch(env, query, 5)
    const ranked = await rankWithAi(
      env,
      `Pick the best page that shows a profile/headshot photo of "${name}" at "${company}" in ${countryLabel}${
        domain ? ` (prefer pages on ${domain} or other .na sites)` : ' (prefer Namibia / .na sites)'
      }. Prefer official staff/team/people/directory pages. Reject linkedin.com, news aggregators, and international brand pages that are not the local Namibia entity.`,
      hits.filter((h) => !/linkedin\.com/i.test(h.url))
    )
    if (!ranked.pick || ranked.confidence < 0.4) continue
    try {
      const res = await fetch(ranked.pick.url, {
        headers: { 'User-Agent': 'TapNaContactEnrichment/1.0' }
      })
      if (!res.ok) continue
      const html = await res.text()
      const found = extractHeadshotNearName(html, name, ranked.pick.url, domain)
      if (found && (!best || found.confidence > best.confidence)) {
        best = { ...found, confidence: Math.max(found.confidence, ranked.confidence) }
      }
      if (best && best.confidence >= 0.7) break
    } catch {
      /* continue */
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

  try {
    await patchStage(sb, env, contactId, profileId, enrichment, 'Starting…')

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding company…')
    const seededWebsite = knownWebsite || (fromEmail ? `https://${fromEmail}` : '')
    const preferNa = !country || country === 'NA'
    companyRow = await resolveCompany(env, sb, {
      name: company,
      website: seededWebsite,
      cacheLogo: true,
      preferNa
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
        `Pick the official company website for "${company}" in ${countryLabel}. Prefer .na / Namibia-local sites over international brand domains with the same name.`,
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
          cacheLogo: true,
          preferNa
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
      // Only use Logo.dev social banners for local .na domains — avoid global brand covers.
      const bannerSrc = brand.social_banners?.[0]?.url
      if (bannerSrc && /\.na$/i.test(domain)) {
        await patchStage(sb, env, contactId, profileId, enrichment, 'Finding banner…')
        const stored = await downloadToMedia(env, profileId, contactId, 'banner', bannerSrc)
        if (stored) enrichment.banner = candidate(stored, 0.85, 'logo.dev.brand')
      }
      if (!enrichment.website?.value && brand.domain) {
        enrichment.website = candidate(`https://${brand.domain}`, 0.75, 'logo.dev.brand')
      }
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding logo…')
    const logoDisplay = displayLogoUrl(companyRow) || logoCdnUrl(env, domain)
    if (logoDisplay) {
      enrichment.logo = candidate(logoDisplay, 0.95, 'logo.dev.cdn')
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding LinkedIn…')
    let linkedinHits = await webSearch(env, linkedinQuery(name, company, countryLabel), 5)
    linkedinHits = linkedinHits.filter((h) => /linkedin\.com\/in\//i.test(h.url))
    let linkedinRank = await rankWithAi(
      env,
      `Pick the best LinkedIn profile URL for person "${name}" at "${company}" in ${countryLabel}. Only linkedin.com/in links.`,
      linkedinHits
    )
    if ((!linkedinRank.pick || linkedinRank.confidence < 0.5) && nameVariants(name).length > 1) {
      // One name-variant retry only — avoid search fan-out loops.
      const variant = nameVariants(name).slice(1, 2)[0]
      if (variant) {
        const more = (await webSearch(env, linkedinQuery(variant, company, countryLabel), 5)).filter((h) =>
          /linkedin\.com\/in\//i.test(h.url)
        )
        const ranked = await rankWithAi(env, `Pick LinkedIn for "${variant}" at "${company}".`, more)
        if (ranked.pick && ranked.confidence > (linkedinRank.confidence || 0)) {
          linkedinRank = ranked
        }
      }
    }
    if (linkedinRank.pick && linkedinRank.confidence >= 0.4) {
      enrichment.linkedin = candidate(linkedinRank.pick.url, linkedinRank.confidence, 'web_search')
    }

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

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding about…')
    const aboutHits = await webSearch(env, aboutPersonQuery(name, company), 5)
    const aboutEvidence = [
      ...aboutHits.slice(0, 4).map((h) => `${h.title}\n${h.description}`),
      brand?.description || ''
    ]
      .filter(Boolean)
      .join('\n\n')
    if (!enrichment.about || enrichment.about.source !== 'user') {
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
    if (!enrichment.location?.value) {
      const addressHits = await webSearch(
        env,
        companyAddressQuery(company, countryLabel, domain),
        5
      )
      const contactHits = domain
        ? await webSearch(
            env,
            `${quote(company)} contact address ${countryLabel}`.replace(/\s+/g, ' ').trim(),
            3
          )
        : []
      const addressEvidence = [
        ...addressHits.slice(0, 5).map((h) => `${h.title}\n${h.url}\n${h.description}`),
        ...contactHits.slice(0, 3).map((h) => `${h.title}\n${h.url}\n${h.description}`),
        brand?.description || '',
        aboutEvidence
      ]
        .filter(Boolean)
        .join('\n\n')
      const loc = await extractWithAi(
        env,
        `Extract the company office / physical address for "${company}" in ${countryLabel}. Prefer a full street address (street, suburb/city, country). If only city/region is stated, return that. Prefer the local Namibia entity when names collide. Never invent an address.`,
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
      }
    }

    if (!enrichment.banner) {
      await patchStage(sb, env, contactId, profileId, enrichment, 'Finding banner…')
      let bannerUrl = ''
      if (enrichment.website?.value) bannerUrl = await extractOgImage(enrichment.website.value)
      if (!bannerUrl) {
        const bannerHits = await webSearch(env, bannerQuery(company, countryLabel), 5)
        const bannerRank = await rankWithAi(
          env,
          `Pick a wide brand/cover banner image for the Namibia/local company "${company}"${
            domain ? ` on ${domain}` : ''
          }, not a headshot and not an international twin brand page.`,
          bannerHits
        )
        if (bannerRank.pick && bannerRank.confidence >= 0.4) bannerUrl = bannerRank.pick.url
      }
      if (bannerUrl) {
        const stored = await downloadToMedia(env, profileId, contactId, 'banner', bannerUrl)
        if (stored) enrichment.banner = candidate(stored, 0.65, 'web_search')
      }
    }

    // No suitable banner → use company logo as banner fill.
    if (!enrichment.banner?.value && enrichment.logo?.value) {
      enrichment.banner = candidate(enrichment.logo.value, 0.55, 'logo.fallback')
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finding photo…')
    const staff = await findStaffPhoto(env, domain, name, company, country)
    if (staff?.value) {
      const stored = await downloadToMedia(env, profileId, contactId, 'photo', staff.value)
      if (stored) {
        enrichment.photo = candidate(stored, staff.confidence, staff.source, {
          pageUrl: staff.pageUrl
        })
      }
    }

    await patchStage(sb, env, contactId, profileId, enrichment, 'Finishing…')
    enrichment.stage = ''
    await patchContact(sb, env, contactId, profileId, {
      status: 'ready',
      enrichment,
      enrichment_stage: '',
      website: enrichment.website?.value || '',
      linkedin_url: enrichment.linkedin?.value || '',
      logo_url: enrichment.logo?.value || '',
      banner_url: enrichment.banner?.value || '',
      photo_url: enrichment.photo?.value || '',
      about: enrichment.about?.value || knownAbout || '',
      location: enrichment.location?.value || knownLocation || '',
      error: ''
    })
  } catch (err) {
    enrichment.stage = ''
    await patchContact(sb, env, contactId, profileId, {
      status: 'failed',
      enrichment,
      enrichment_stage: '',
      error: err?.message || 'Enrichment failed'
    })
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
    bannerUrl: row.banner_url || '',
    status: row.status || 'enriching',
    enrichmentStage: row.enrichment_stage || enrichment.stage || '',
    enrichment,
    error: row.error || '',
    updatedAt: row.updated_at || ''
  }
}
