/**
 * Shared company records: Logo.dev Search for discovery, CDN for display,
 * optional self-host via GET /v2/brands/logo (not CDN scrape).
 */

function uid(prefix = 'co') {
  return `${prefix}_${crypto.randomUUID().replace(/-/g, '').slice(0, 16)}`
}

export function normalizeDomain(input) {
  let raw = String(input || '').trim().toLowerCase()
  if (!raw) return ''
  try {
    if (!/^https?:\/\//i.test(raw)) raw = `https://${raw}`
    const host = new URL(raw).hostname.replace(/^www\./, '')
    return host
  } catch {
    return raw
      .replace(/^https?:\/\//i, '')
      .replace(/^www\./, '')
      .split('/')[0]
      .trim()
  }
}

export function logoCdnUrl(env, domain, { theme = '', size = 128 } = {}) {
  const host = normalizeDomain(domain)
  const pk = String(env.LOGO_DEV_PUBLISHABLE_KEY || '').trim()
  if (!host || !pk) return ''
  const params = new URLSearchParams({
    token: pk,
    format: 'png',
    size: String(size),
    retina: 'true',
    fallback: '404'
  })
  if (theme === 'dark' || theme === 'light') params.set('theme', theme)
  return `https://img.logo.dev/${encodeURIComponent(host)}?${params.toString()}`
}

export function faviconUrl(domain) {
  const host = normalizeDomain(domain)
  if (!host) return ''
  return `https://www.google.com/s2/favicons?domain=${encodeURIComponent(host)}&sz=128`
}

export function displayLogoUrl(company, env = null) {
  if (!company) return ''
  const cached = String(company.logo_cached_url || '').trim()
  if (cached && !cached.startsWith('r2://')) return cached
  const cdn = String(company.logo_cdn_url || '').trim()
  if (cdn) return cdn
  if (env && company.domain) {
    const built = logoCdnUrl(env, company.domain)
    if (built) return built
  }
  return faviconUrl(company.domain)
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

async function putCompanyLogo(env, domain, bytes, contentType, ext) {
  const serviceKey = String(env.SUPABASE_SERVICE_ROLE_KEY || '')
    .trim()
    .replace(/^["']|["']$/g, '')
  if (!serviceKey.startsWith('eyJ')) return null
  const key = `${normalizeDomain(domain)}/logo.${ext}`
  const res = await fetch(`${env.SUPABASE_URL}/storage/v1/object/company-logos/${key}`, {
    method: 'POST',
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`,
      'Content-Type': contentType || 'image/png',
      'x-upsert': 'true'
    },
    body: bytes
  })
  if (!res.ok) return null
  return `${env.SUPABASE_URL}/storage/v1/object/public/company-logos/${key}`
}

/** Self-host via official Logo API (not CDN scrape). */
export async function cacheCompanyLogoFromApi(env, domain) {
  const host = normalizeDomain(domain)
  const token = String(env.LOGO_DEV_TOKEN || env.LOGO_DEV_SECRET_KEY || '').trim()
  if (!host || !token) return { url: '', etag: '' }
  try {
    const res = await fetch(
      `https://api.logo.dev/v2/brands/logo?domain=${encodeURIComponent(host)}`,
      { headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' } }
    )
    if (res.status !== 200) return { url: '', etag: '' }
    const payload = await res.json()
    const data = payload?.data || {}
    const downloadUrl = data.url
    const etag = String(data.etag || '')
    if (!downloadUrl) return { url: '', etag }
    const fileUrl = new URL(downloadUrl)
    fileUrl.searchParams.set('format', 'png')
    fileUrl.searchParams.set('size', '256')
    const file = await fetch(fileUrl.toString())
    if (!file.ok) return { url: '', etag }
    const type = file.headers.get('content-type') || 'image/png'
    if (!type.startsWith('image/') || type.includes('svg')) return { url: '', etag }
    const bytes = new Uint8Array(await file.arrayBuffer())
    if (bytes.byteLength < 200) return { url: '', etag }
    const stored = await putCompanyLogo(env, host, bytes, type, 'png')
    return { url: stored || '', etag }
  } catch {
    return { url: '', etag: '' }
  }
}

export async function findCompanyByDomain(sb, env, domain) {
  const host = normalizeDomain(domain)
  if (!host) return null
  const rows = await sb(
    env,
    `companies?domain=eq.${encodeURIComponent(host)}&select=*&limit=1`
  )
  return rows?.[0] || null
}

export async function upsertCompany(sb, env, { name, domain, source = 'logo.dev.search', cachedUrl = '', etag = '' }) {
  const host = normalizeDomain(domain)
  if (!host) return null
  const existing = await findCompanyByDomain(sb, env, host)
  const cdn = logoCdnUrl(env, host)
  const now = new Date().toISOString()
  if (existing) {
    const body = {
      name: name || existing.name || host,
      logo_cdn_url: cdn || existing.logo_cdn_url || '',
      updated_at: now
    }
    if (cachedUrl) body.logo_cached_url = cachedUrl
    if (etag) body.logo_etag = etag
    if (source) body.source = source
    await sb(env, `companies?id=eq.${encodeURIComponent(existing.id)}`, {
      method: 'PATCH',
      body,
      prefer: 'return=minimal'
    })
    return { ...existing, ...body, domain: host }
  }
  const row = {
    id: uid('co'),
    name: name || host,
    domain: host,
    logo_cdn_url: cdn,
    logo_cached_url: cachedUrl || '',
    logo_etag: etag || '',
    source,
    created_at: now,
    updated_at: now
  }
  await sb(env, 'companies', {
    method: 'POST',
    body: row,
    prefer: 'return=minimal'
  })
  return row
}

function preferLocalDomain(hits, preferNa = true) {
  const rows = Array.isArray(hits) ? hits : []
  if (!rows.length) return null
  if (preferNa) {
    const na = rows.find((h) => /\.na$/i.test(String(h.domain || '')))
    if (na) return na
    const africa = rows.find((h) => /\.(za|bw|zw|zm|ao|mz)$/i.test(String(h.domain || '')))
    if (africa) return africa
  }
  return rows[0]
}

/**
 * Resolve company once: reuse DB row; Search API only on miss.
 * Does not call Brand API. Sets CDN URL; optionally caches via Logo API.
 * When preferNa, Logo.dev Search prefers .na domains over international twins.
 */
export async function resolveCompany(
  env,
  sb,
  { name = '', website = '', cacheLogo = false, preferNa = true } = {}
) {
  let domain = normalizeDomain(website)
  let companyName = String(name || '').trim()
  let source = 'website'

  if (domain) {
    const existing = await findCompanyByDomain(sb, env, domain)
    if (existing) {
      if (cacheLogo && !existing.logo_cached_url) {
        const cached = await cacheCompanyLogoFromApi(env, domain)
        if (cached.url) {
          return upsertCompany(sb, env, {
            name: existing.name || companyName,
            domain,
            source: existing.source || source,
            cachedUrl: cached.url,
            etag: cached.etag
          })
        }
      }
      return existing
    }
  }

  if (!domain && companyName) {
    // Search Namibia / Windhoek first — bare names often hit the wrong country.
    const queries = preferNa
      ? [
          `${companyName} Namibia`,
          `${companyName} Windhoek Namibia`,
          companyName
        ]
      : [companyName]
    let pick = null
    for (const q of queries) {
      const hits = await logoDevSearch(env, q)
      pick = preferLocalDomain(hits, preferNa)
      if (pick?.domain) break
    }
    if (pick?.domain) {
      domain = normalizeDomain(pick.domain)
      if (!companyName) companyName = pick.name
      source = 'logo.dev.search'
    }
  }

  if (!domain) return null

  let cachedUrl = ''
  let etag = ''
  if (cacheLogo) {
    const cached = await cacheCompanyLogoFromApi(env, domain)
    cachedUrl = cached.url
    etag = cached.etag
  }

  return upsertCompany(sb, env, {
    name: companyName,
    domain,
    source,
    cachedUrl,
    etag
  })
}

export async function migrateCompaniesFromContacts(env, sb) {
  const rows = await sb(env, 'app_contacts?select=id,company,website,logo_url&limit=500')
  let n = 0
  for (const row of rows || []) {
    const domain =
      normalizeDomain(row.website) ||
      (String(row.logo_url || '').includes('img.logo.dev/')
        ? normalizeDomain(String(row.logo_url).split('img.logo.dev/')[1]?.split('?')[0])
        : '')
    if (!domain && !row.company) continue
    let resolvedDomain = domain
    if (!resolvedDomain && row.company) {
      let hits = await logoDevSearch(env, `${row.company} Namibia`)
      let local = preferLocalDomain(hits, true)
      if (!local?.domain) {
        hits = await logoDevSearch(env, row.company)
        local = preferLocalDomain(hits, true)
      }
      resolvedDomain = local?.domain || hits[0]?.domain || ''
    }
    if (!resolvedDomain) continue
    const cached =
      row.logo_url && String(row.logo_url).includes('/storage/v1/object/public/')
        ? row.logo_url
        : ''
    const company = await upsertCompany(sb, env, {
      name: row.company || resolvedDomain,
      domain: resolvedDomain,
      source: 'migration',
      cachedUrl: cached
    })
    if (company?.id) {
      await sb(env, `app_contacts?id=eq.${encodeURIComponent(row.id)}`, {
        method: 'PATCH',
        body: { company_id: company.id, updated_at: new Date().toISOString() },
        prefer: 'return=minimal'
      })
      n += 1
    }
  }
  return n
}
