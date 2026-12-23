const TOKEN_KEY = 'tapna_app_host_token'

export function getToken() {
  return localStorage.getItem(TOKEN_KEY) || ''
}
export function setToken(token) {
  if (!token) localStorage.removeItem(TOKEN_KEY)
  else localStorage.setItem(TOKEN_KEY, token)
}

export function hashPassword(password) {
  let str = 'tapna|' + String(password || '')
  let hash = 2166136261
  for (let i = 0; i < str.length; i++) {
    hash ^= str.charCodeAt(i)
    hash = Math.imul(hash, 16777619)
  }
  return ('00000000' + (hash >>> 0).toString(16)).slice(-8)
}

async function request(path, { method = 'GET', body } = {}) {
  const headers = { Accept: 'application/json', 'Content-Type': 'application/json' }
  const token = getToken()
  if (token) headers.Authorization = `Bearer ${token}`
  const res = await fetch(path, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined
  })
  const data = await res.json().catch(() => ({}))
  if (!res.ok || data.ok === false) {
    const err = new Error(data.error || `HTTP ${res.status}`)
    err.status = res.status
    err.data = data
    throw err
  }
  return data
}

export const api = {
  signup: (body) => request('/api/app/signup', { method: 'POST', body }),
  login: (identifier, password) =>
    request('/api/auth/login', {
      method: 'POST',
      body: { identifier, passwordHash: hashPassword(password) }
    }),
  invite: (token) => request(`/api/app/invites/${encodeURIComponent(token)}`),
  completeInvite: (token, body) =>
    request(`/api/app/invites/${encodeURIComponent(token)}/complete`, { method: 'POST', body }),
  declineInvite: (token) =>
    request(`/api/app/invites/${encodeURIComponent(token)}/decline`, { method: 'POST', body: {} }),
  badge: (slug) => request(`/api/app/badges/${encodeURIComponent(slug)}`),
  publicProfile: (slug) => request(`/api/app/profiles/${encodeURIComponent(slug)}`),
  scanBadge: (slug) =>
    request(`/api/app/badges/${encodeURIComponent(slug)}/scan`, { method: 'POST', body: {} }),
  interests: () => request('/api/app/interests'),
  interestCatalog: () => request('/api/app/interests/catalog'),
  saveInterests: (interests) => request('/api/app/interests', { method: 'PUT', body: { interests } }),
  staffLogin: (email, password) =>
    request('/api/staff/login', { method: 'POST', body: { email, password } }),
  activity: () => request('/api/events-admin/activity'),
  updateMe: (body) => request('/api/me', { method: 'PUT', body }),
  enrichProfile: (body) => request('/api/app/profile/enrich', { method: 'POST', body }),
  async upload(file, kind = 'avatar') {
    const form = new FormData()
    form.append('file', file)
    form.append('kind', kind)
    const headers = { Accept: 'application/json' }
    const token = getToken()
    if (token) headers.Authorization = `Bearer ${token}`
    const res = await fetch('/api/upload', { method: 'POST', headers, body: form })
    const data = await res.json().catch(() => ({}))
    if (!res.ok || !data?.url) {
      throw new Error(data.error || `Upload failed (${res.status})`)
    }
    return String(data.url)
  }
}
