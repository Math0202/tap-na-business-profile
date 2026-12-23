const TOKEN_KEY = 'tapna_events_session'

export function getSession() {
  try {
    return JSON.parse(localStorage.getItem(TOKEN_KEY) || 'null')
  } catch {
    return null
  }
}

export function setSession(session) {
  if (!session) localStorage.removeItem(TOKEN_KEY)
  else localStorage.setItem(TOKEN_KEY, JSON.stringify(session))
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
  const session = getSession()
  const headers = { Accept: 'application/json', 'Content-Type': 'application/json' }
  if (session?.token) headers.Authorization = `Bearer ${session.token}`
  const res = await fetch(path, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined
  })
  const data = await res.json().catch(() => ({}))
  if (!res.ok || data.ok === false) {
    throw new Error(data.error || `HTTP ${res.status}`)
  }
  return data
}

export async function loginStaff(email, password) {
  const data = await request('/api/staff/login', { method: 'POST', body: { email, password } })
  setSession({ token: data.accessToken, kind: 'staff', user: data.user })
  return data
}

export async function loginOrganizer(identifier, password) {
  const data = await request('/api/auth/login', {
    method: 'POST',
    body: { identifier, passwordHash: hashPassword(password) }
  })
  setSession({ token: data.token, kind: 'organizer', user: data.profile })
  return data
}

export const api = {
  session: () => request('/api/events-admin/session'),
  events: () => request('/api/events-admin/events'),
  createEvent: (body) => request('/api/events-admin/events', { method: 'POST', body }),
  event: (id) => request(`/api/events-admin/events/${encodeURIComponent(id)}`),
  saveEvent: (id, body) => request(`/api/events-admin/events/${encodeURIComponent(id)}`, { method: 'PUT', body }),
  addOrg: (id, body) => request(`/api/events-admin/events/${encodeURIComponent(id)}/orgs`, { method: 'POST', body }),
  addParticipant: (id, body) =>
    request(`/api/events-admin/events/${encodeURIComponent(id)}/participants`, { method: 'POST', body }),
  importParticipants: (id, rows) =>
    request(`/api/events-admin/events/${encodeURIComponent(id)}/import`, { method: 'POST', body: { rows } }),
  addRep: (id, body) =>
    request(`/api/events-admin/events/${encodeURIComponent(id)}/representatives`, { method: 'POST', body }),
  addOrganizer: (id, body) =>
    request(`/api/events-admin/events/${encodeURIComponent(id)}/organizers`, { method: 'POST', body }),
  addProduct: (id, body) =>
    request(`/api/events-admin/events/${encodeURIComponent(id)}/products`, { method: 'POST', body }),
  addSession: (id, body) =>
    request(`/api/events-admin/events/${encodeURIComponent(id)}/sessions`, { method: 'POST', body }),
  addZone: (id, body) =>
    request(`/api/events-admin/events/${encodeURIComponent(id)}/zones`, { method: 'POST', body }),
  issueBadges: (id) =>
    request(`/api/events-admin/events/${encodeURIComponent(id)}/badges`, { method: 'POST', body: {} }),
  report: (id) => request(`/api/events-admin/events/${encodeURIComponent(id)}/report`)
}
