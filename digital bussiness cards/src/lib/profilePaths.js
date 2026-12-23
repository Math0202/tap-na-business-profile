import { apiResolveAppProfile, apiResolveCard } from './api'
import {
  isLoggedIn,
  isTableBusiness,
  loadProfile,
  loadPublicProfile,
  loadViewedProfile,
  setViewedProfile
} from './profileStore'

export function routeProfileSlug(route) {
  return String(route?.params?.serial || route?.params?.slug || '').trim()
}

export function isAppProfileSlug(slug) {
  return String(slug || '').trim().length >= 12
}

export function profilePathPrefix(slug = '') {
  if (typeof window !== 'undefined' && String(window.location.pathname || '').startsWith('/p/')) {
    return '/p'
  }
  return isAppProfileSlug(slug) ? '/p' : '/c'
}

/** Public personal-card URLs stay on the slug the visitor is browsing. */
export function personalPagePath(slug, page = 'profile') {
  const code = String(slug || '').trim()
  const suffix =
    page === 'catalog'
      ? '/catalog'
      : page === 'catalog-cart'
        ? '/catalog-cart'
        : page === 'finance'
          ? '/finance'
          : page === 'insurance'
            ? '/insurance'
            : ''
  if (!code) {
    if (page === 'catalog') return '/catalog'
    if (page === 'catalog-cart') return '/catalog-cart'
    if (page === 'finance') return '/finance'
    if (page === 'insurance') return '/insurance'
    return '/me'
  }
  return `${profilePathPrefix(code)}/${encodeURIComponent(code)}${suffix}`
}

/** Slug for the personal card currently on screen (route first, then session). */
export function browsingPersonalSlug(route) {
  const fromRoute = routeProfileSlug(route)
  if (fromRoute) return fromRoute
  if (isLoggedIn()) {
    const mine = loadProfile()
    if (!isTableBusiness(mine)) {
      const own = String(mine.shareSlug || '').trim()
      if (own) return own
    }
  }
  const viewed = loadViewedProfile()
  if (viewed && !isTableBusiness(viewed)) {
    const share = String(viewed.shareSlug || '').trim()
    if (share) return share
  }
  return String(loadProfile().shareSlug || '').trim()
}

/** Map leftover /me and /catalog links onto the slug being browsed. */
export function slugForLegacyPersonalRedirect(path) {
  if (path === '/me' && isLoggedIn()) {
    const mine = loadProfile()
    if (!isTableBusiness(mine)) return String(mine.shareSlug || '').trim()
    return ''
  }
  const viewed = loadViewedProfile()
  if (viewed && !isTableBusiness(viewed)) {
    const share = String(viewed.shareSlug || '').trim()
    if (share) return share
  }
  if (isLoggedIn()) {
    const mine = loadProfile()
    if (!isTableBusiness(mine)) return String(mine.shareSlug || '').trim()
  }
  return ''
}

export async function ensureViewedProfileFromSlug(serial) {
  const code = String(serial || '').trim()
  if (!code) return loadPublicProfile()
  const viewed = loadViewedProfile()
  if (viewed && String(viewed.shareSlug || '').toLowerCase() === code.toLowerCase()) {
    return viewed
  }
  try {
    const remote = isAppProfileSlug(code)
      ? await apiResolveAppProfile(code)
      : await apiResolveCard(code)
    if (remote?.ok && remote.profile && !isTableBusiness(remote.profile)) {
      const mine = loadProfile()
      const isMine =
        remote.profile.id && (mine.remoteProfileId === remote.profile.id || mine.id === remote.profile.id)
      const profileToView = isMine
        ? {
            ...remote.profile,
            ...mine,
            industry: remote.profile.industry || mine.industry || '',
            vehicleFinance: remote.profile.vehicleFinance || mine.vehicleFinance,
            banner: mine.banner || remote.profile.banner,
            bio: mine.bio || remote.profile.bio,
            shareSlug: remote.card?.slug || code
          }
        : { ...remote.profile, shareSlug: remote.card?.slug || code }
      setViewedProfile(profileToView)
    }
  } catch {
    /* keep whatever is already in session */
  }
  return loadPublicProfile()
}
