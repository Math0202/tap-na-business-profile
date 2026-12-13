/**
 * Logo.dev Brand Kit import for owner profiles.
 * Stores files in Supabase assets bucket (not CDN URLs).
 * Brand API used only during import; display uses stored assets / CDN.
 */

const DEFAULT_THEME = { accent: '#18181b', onAccent: '#ffffff' }

function clipAbout(text, max = 160) {
  const clean = String(text || '').replace(/\s+/g, ' ').trim()
  if (clean.length <= max) return clean
  return `${clean.slice(0, max - 1).trimRight()}…`
}

export function pickAccent(colors) {
  const list = Array.isArray(colors) ? colors : []
  const accent = list.find((color) => Number(color?.oklch?.c) >= 0.08)
  if (!accent?.hex) return { ...DEFAULT_THEME }
  const l = Number(accent.oklch?.l)
  return {
    accent: String(accent.hex),
    onAccent: l > 0.7 ? '#18181b' : '#ffffff'
  }
}

export function effectiveTheme(profile) {
  const override = String(profile?.brand_accent_override || '').trim()
  if (override) {
    return { accent: override, onAccent: luminanceHint(override) }
  }
  const kitTheme = profile?.brand_kit?.theme
  if (kitTheme?.accent) {
    return {
      accent: String(kitTheme.accent),
      onAccent: String(kitTheme.onAccent || luminanceHint(kitTheme.accent))
    }
  }
  return { ...DEFAULT_THEME }
}

function luminanceHint(hex) {
  const m = String(hex || '').replace('#', '')
  if (m.length < 6) return '#ffffff'
  const r = parseInt(m.slice(0, 2), 16) / 255
  const g = parseInt(m.slice(2, 4), 16) / 255
  const b = parseInt(m.slice(4, 6), 16) / 255
  const l = 0.2126 * r + 0.7152 * g + 0.0722 * b
  return l > 0.7 ? '#18181b' : '#ffffff'
}

async function putProfileAsset(env, profileId, filename, bytes, contentType) {
  const serviceKey = String(env.SUPABASE_SERVICE_ROLE_KEY || '')
    .trim()
    .replace(/^["']|["']$/g, '')
  if (!serviceKey.startsWith('eyJ')) throw new Error('Storage unavailable')
  const path = `profiles/${profileId}/brand-kit/${filename}`
  const bucket = 'assets bucket'
  const res = await fetch(
    `${env.SUPABASE_URL}/storage/v1/object/${encodeURIComponent(bucket)}/${path}`,
    {
      method: 'POST',
      headers: {
        apikey: serviceKey,
        Authorization: `Bearer ${serviceKey}`,
        'Content-Type': contentType || 'image/png',
        'x-upsert': 'true'
      },
      body: bytes
    }
  )
  if (!res.ok) throw new Error(`Upload failed (${res.status})`)
  return {
    path,
    url: `${env.SUPABASE_URL}/storage/v1/object/public/${encodeURIComponent(bucket)}/${path}`
  }
}

async function storeBrandImage(env, profileId, slot, image, previous, size, theme) {
  if (!image?.url || !image?.etag) return null
  const variant = `${size}-${theme || 'default'}`
  if (previous?.etag === image.etag && previous?.variant === variant && previous?.url) {
    return previous
  }
  const url = new URL(image.url)
  url.searchParams.set('format', 'png')
  url.searchParams.set('size', String(size))
  if (theme) url.searchParams.set('theme', theme)
  const res = await fetch(url.toString())
  if (!res.ok) throw new Error(`Download failed: ${res.status}`)
  const bytes = new Uint8Array(await res.arrayBuffer())
  const file = `${slot}-${variant}-${String(image.etag).slice(0, 16)}.png`
  const stored = await putProfileAsset(env, profileId, file, bytes, 'image/png')
  return { etag: image.etag, variant, path: stored.path, url: stored.url }
}

export async function importBrandKit(env, profile, domain) {
  const clean = String(domain || '')
    .trim()
    .toLowerCase()
    .replace(/^https?:\/\//, '')
    .replace(/\/.*$/, '')
  if (!clean || !/^[a-z0-9.-]+\.[a-z]{2,}$/.test(clean)) {
    return { status: 'error', error: 'Invalid domain' }
  }

  const token = String(env.LOGO_DEV_TOKEN || env.LOGO_DEV_SECRET_KEY || '').trim()
  if (!token) return { status: 'error', error: 'Logo.dev not configured' }

  const res = await fetch(`https://api.logo.dev/v2/brands?domain=${encodeURIComponent(clean)}`, {
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' }
  })

  if (res.status === 202) {
    const body = await res.json().catch(() => null)
    const pending = body?.metadata?.pending
    const retryAfter = Number(res.headers.get('Retry-After')) || pending?.retry_after_seconds || 30
    const expiresIn = Number(pending?.expires_in_seconds) || 120
    return { status: 'pending', retryAfter, expiresIn, domain: clean }
  }
  const pub = String(env.LOGO_DEV_PUBLISHABLE_KEY || '').trim()
  const cdnLogo = pub
    ? `https://img.logo.dev/${clean}?token=${encodeURIComponent(pub)}&size=80&retina=true&format=webp&fallback=404`
    : ''

  if (res.status === 404) {
    return { status: 'not_found', domain: clean, cdnLogo }
  }
  if (!res.ok) {
    return { status: 'error', error: `Brand lookup failed (${res.status})`, domain: clean, cdnLogo }
  }

  const { data } = await res.json()
  const previous = profile?.brand_kit && typeof profile.brand_kit === 'object' ? profile.brand_kit : null
  const profileId = profile.id

  const logo = data.logo
    ? await storeBrandImage(env, profileId, 'logo', data.logo, previous?.logo, 512)
    : null
  const brandmark = data.brandmark
    ? await storeBrandImage(env, profileId, 'brandmark', data.brandmark, previous?.brandmark, 800, 'light')
    : null
  const banners = []
  if (data.social_banners?.[0]) {
    banners.push(
      await storeBrandImage(env, profileId, 'banner-0', data.social_banners[0], previous?.banners?.[0], 800)
    )
  }

  const colors = (data.colors || []).map((c) => String(c.hex || '')).filter(Boolean)
  const theme = pickAccent(data.colors || [])
  const about = clipAbout(data.description || '')

  const kit = {
    brandId: data.id,
    name: data.name || clean,
    domain: clean,
    logo,
    brandmark,
    banners: banners.filter(Boolean),
    colors,
    theme,
    about,
    socials: data.socials || {},
    importedAt: new Date().toISOString()
  }

  return { status: 'ready', kit, domain: clean, cdnLogo }
}

export function serializeBrandKit(profile) {
  const kit = profile?.brand_kit && typeof profile.brand_kit === 'object' ? profile.brand_kit : null
  return {
    domain: profile?.brand_domain || kit?.domain || '',
    kit,
    theme: effectiveTheme(profile),
    accentOverride: profile?.brand_accent_override || null
  }
}
