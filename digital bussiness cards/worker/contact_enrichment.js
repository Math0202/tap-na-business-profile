/**
 * Contact enrichment: Web Search + Logo.dev + public site fetch.
 * No LinkedIn HTML scraping. Images stored in R2 (CONTACT_MEDIA) or as remote URLs.
 */

function candidate(value, confidence, source, extra = {}) {
  return {
    value: value || '',
    confidence: Number(confidence) || 0,
    source: source || '',
    accepted: false,
    ...extra
  }
}

export function linkedinQuery(name, company, country) {
  return `${name} ${company} ${country} LinkedIn`.replace(/\s+/g, ' ').trim()
}

export function photoQuery(name, company) {
  return `${name} ${company} management`.replace(/\s+/g, ' ').trim()
}

export function websiteQuery(company, country) {
  return `${company} ${country} official website`.replace(/\s+/g, ' ').trim()
}

export function staffQuery(domain, name) {
  return `site:${domain} ${name}`.replace(/\s+/g, ' ').trim()
}

export function logoQuery(company) {
  return `${company} logo`.replace(/\s+/g, ' ').trim()
}

export function bannerQuery(company, country) {
  return `${company} ${country} brand banner`.replace(/\s+/g, ' ').trim()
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

Reply with JSON only: {"index":1-based-or-0,"confidence":0-1,"reason":"...","domain":"optional","canonicalCompany":"optional"}`
    const out = await env.AI.run('@cf/meta/llama-3.2-3b-instruct', {
      messages: [
        { role: 'system', content: 'You rank web search hits for CRM enrichment. Prefer official company sites and linkedin.com/in profiles. Never invent URLs.' },
        { role: 'user', content: prompt }
      ],
      max_tokens: 200
    })
    const text = String(out?.response || out?.result?.response || '').trim()
    const match = text.match(/\{[\s\S]*\}/)
    if (!match) return { pick: null, confidence: 0, reason: '' }
    const parsed = JSON.parse(match[0])
    const index = Number(parsed.index) || 0
    if (index < 1 || index > items.length) {
      return { pick: null, confidence: Number(parsed.confidence) || 0, reason: parsed.reason || '' }
    }
    return {
      pick: items[index - 1],
      confidence: Math.max(0, Math.min(1, Number(parsed.confidence) || 0)),
      reason: String(parsed.reason || ''),
      domain: String(parsed.domain || domainFromUrl(items[index - 1].url) || ''),
      canonicalCompany: String(parsed.canonicalCompany || '').trim()
    }
  } catch {
    return { pick: items[0] || null, confidence: 0.35, reason: 'fallback' }
  }
}

async function logoDevSearch(env, company) {
  const token = String(env.LOGO_DEV_TOKEN || env.LOGO_DEV_SECRET_KEY || '').trim()
  if (!token || !company) return []
  try {
    const url = `https://api.logo.dev/v2/search?q=${encodeURIComponent(company)}&method=match&limit=5`
    const res = await fetch(url, {
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' }
    })
    if (!res.ok) return []
    const payload = await res.json()
    const rows = payload?.data || []
    return rows.map((row) => ({
      name: String(row.name || ''),
      domain: String(row.domain || ''),
      logoUrl: String(row.logo_url || '')
    }))
  } catch {
    return []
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

async function downloadToMedia(env, profileId, contactId, kind, sourceUrl) {
  if (!sourceUrl) return ''
  try {
    const res = await fetch(sourceUrl, {
      headers: { 'User-Agent': 'TapNaContactEnrichment/1.0' },
      redirect: 'follow'
    })
    if (!res.ok) return sourceUrl
    const type = res.headers.get('content-type') || 'image/jpeg'
    if (!type.startsWith('image/')) return sourceUrl
    const bytes = new Uint8Array(await res.arrayBuffer())
    if (bytes.byteLength < 200 || bytes.byteLength > 8 * 1024 * 1024) return sourceUrl
    const ext = type.includes('png') ? 'png' : type.includes('webp') ? 'webp' : 'jpg'
    const key = `${profileId}/${contactId}/${kind}.${ext}`
    const stored = await putMedia(env, key, bytes, type)
    if (!stored) return sourceUrl
    if (stored.url) return stored.url
    return `r2://${stored.key}`
  } catch {
    return sourceUrl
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

async function findStaffPhoto(env, domain, name, company) {
  if (!domain) return null
  const hits = await webSearch(env, staffQuery(domain, name), 5)
  const ranked = await rankWithAi(
    env,
    `Pick the best public staff/team page for "${name}" at "${company}" on ${domain}. Prefer about/team/people pages. Reject linkedin.com.`,
    hits.filter((h) => !/linkedin\.com/i.test(h.url))
  )
  if (!ranked.pick || ranked.confidence < 0.45) return null
  try {
    const res = await fetch(ranked.pick.url, {
      headers: { 'User-Agent': 'TapNaContactEnrichment/1.0' }
    })
    if (!res.ok) return null
    const html = await res.text()
    const lower = html.toLowerCase()
    const nameParts = name
      .toLowerCase()
      .split(/\s+/)
      .filter((p) => p.length > 2)
    if (!nameParts.every((p) => lower.includes(p))) return null
    const imgMatch = html.match(/<img[^>]+src=["']([^"']+)["'][^>]*>/gi) || []
    for (const tag of imgMatch.slice(0, 40)) {
      const src = tag.match(/src=["']([^"']+)["']/i)?.[1]
      if (!src || /logo|icon|sprite|svg/i.test(src)) continue
      const abs = new URL(src, ranked.pick.url).toString()
      if (abs) {
        return candidate(abs, ranked.confidence, `staff:${domain}`, {
          pageUrl: ranked.pick.url
        })
      }
    }
  } catch {
    return null
  }
  return null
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

export async function runContactEnrichment(env, sb, { profileId, contactId, name, company, email, country }) {
  const enrichment = {
    companyCandidates: [],
    linkedin: null,
    website: null,
    photo: null,
    logo: null,
    banner: null,
    suggestedCompany: ''
  }

  const countryLabel = country === 'NA' || !country ? 'Namibia' : country
  const fromEmail = emailDomain(email)

  try {
    await patchContact(sb, env, contactId, profileId, {
      status: 'enriching',
      enrichment,
      error: ''
    })

    const brands = await logoDevSearch(env, company)
    enrichment.companyCandidates = brands.slice(0, 3).map((b) =>
      candidate(b.domain, 0.7, 'logo.dev', { name: b.name, logoUrl: b.logoUrl })
    )

    const websiteHits = await webSearch(env, websiteQuery(company, countryLabel), 5)
    const websiteRank = await rankWithAi(
      env,
      `Pick the official company website for "${company}" in ${countryLabel}.`,
      websiteHits
    )
    let domain = fromEmail || websiteRank.domain || brands[0]?.domain || ''
    if (websiteRank.pick && websiteRank.confidence >= 0.4) {
      enrichment.website = candidate(websiteRank.pick.url, websiteRank.confidence, 'web_search')
      domain = domain || domainFromUrl(websiteRank.pick.url)
    }
    if (websiteRank.canonicalCompany) enrichment.suggestedCompany = websiteRank.canonicalCompany
    if (brands[0]?.name && !enrichment.suggestedCompany) enrichment.suggestedCompany = brands[0].name

    await patchContact(sb, env, contactId, profileId, { enrichment })

    let linkedinHits = await webSearch(env, linkedinQuery(name, company, countryLabel), 5)
    linkedinHits = linkedinHits.filter((h) => /linkedin\.com\/in\//i.test(h.url))
    let linkedinRank = await rankWithAi(
      env,
      `Pick the best LinkedIn profile URL for person "${name}" at "${company}" in ${countryLabel}. Only linkedin.com/in links.`,
      linkedinHits
    )
    if ((!linkedinRank.pick || linkedinRank.confidence < 0.5) && nameVariants(name).length > 1) {
      for (const variant of nameVariants(name).slice(1)) {
        const more = (await webSearch(env, linkedinQuery(variant, company, countryLabel), 5)).filter((h) =>
          /linkedin\.com\/in\//i.test(h.url)
        )
        const ranked = await rankWithAi(
          env,
          `Pick LinkedIn for "${variant}" at "${company}".`,
          more
        )
        if (ranked.pick && ranked.confidence > (linkedinRank.confidence || 0)) {
          linkedinRank = ranked
          break
        }
      }
    }
    if (linkedinRank.pick && linkedinRank.confidence >= 0.4) {
      enrichment.linkedin = candidate(linkedinRank.pick.url, linkedinRank.confidence, 'web_search')
    }

    await patchContact(sb, env, contactId, profileId, { enrichment })

    const brand = brands.find((b) => b.domain === domain) || brands[0]
    let logoUrl = brand?.logoUrl || ''
    if (!logoUrl && domain) {
      const pub = String(env.LOGO_DEV_PUBLISHABLE_KEY || '').trim()
      if (pub) logoUrl = `https://img.logo.dev/${domain}?token=${encodeURIComponent(pub)}`
    }
    if (!logoUrl) {
      const logoHits = await webSearch(env, logoQuery(company), 5)
      const logoRank = await rankWithAi(env, `Pick a direct company logo image or brand page for "${company}".`, logoHits)
      if (logoRank.pick) logoUrl = logoRank.pick.url
    }
    if (logoUrl) {
      const stored = await downloadToMedia(env, profileId, contactId, 'logo', logoUrl)
      enrichment.logo = candidate(stored || logoUrl, brand ? 0.85 : 0.5, brand ? 'logo.dev' : 'web_search')
    }

    await patchContact(sb, env, contactId, profileId, {
      enrichment,
      logo_url: enrichment.logo?.value || '',
      website: enrichment.website?.value || '',
      linkedin_url: enrichment.linkedin?.value || ''
    })

    let bannerUrl = ''
    if (enrichment.website?.value) {
      bannerUrl = await extractOgImage(enrichment.website.value)
    }
    if (!bannerUrl) {
      const bannerHits = await webSearch(env, bannerQuery(company, countryLabel), 5)
      const bannerRank = await rankWithAi(
        env,
        `Pick a wide brand/cover banner image for company "${company}", not a headshot.`,
        bannerHits
      )
      if (bannerRank.pick && bannerRank.confidence >= 0.4) bannerUrl = bannerRank.pick.url
    }
    if (bannerUrl) {
      const stored = await downloadToMedia(env, profileId, contactId, 'banner', bannerUrl)
      enrichment.banner = candidate(stored || bannerUrl, 0.65, bannerUrl.includes('og') ? 'og:image' : 'web_search')
    }

    const staff = await findStaffPhoto(env, domain, name, company)
    if (staff?.value) {
      const stored = await downloadToMedia(env, profileId, contactId, 'photo', staff.value)
      enrichment.photo = candidate(stored || staff.value, staff.confidence, staff.source, {
        pageUrl: staff.pageUrl
      })
    }

    await patchContact(sb, env, contactId, profileId, {
      status: 'ready',
      enrichment,
      website: enrichment.website?.value || '',
      linkedin_url: enrichment.linkedin?.value || '',
      logo_url: enrichment.logo?.value || '',
      banner_url: enrichment.banner?.value || '',
      photo_url: enrichment.photo?.value || '',
      error: ''
    })
  } catch (err) {
    await patchContact(sb, env, contactId, profileId, {
      status: 'failed',
      enrichment,
      error: err?.message || 'Enrichment failed'
    })
  }
}

export function serializeContactRow(row) {
  return {
    id: row.id,
    profileId: row.profile_id,
    name: row.name || '',
    phone: row.phone || '',
    email: row.email || '',
    company: row.company || '',
    title: row.title || '',
    country: row.country || 'NA',
    website: row.website || '',
    linkedinUrl: row.linkedin_url || '',
    photoUrl: row.photo_url || '',
    logoUrl: row.logo_url || '',
    bannerUrl: row.banner_url || '',
    status: row.status || 'enriching',
    enrichment: row.enrichment || {},
    error: row.error || '',
    updatedAt: row.updated_at || ''
  }
}
