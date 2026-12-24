/**
 * Event hub APIs. Additive only — does not change card claim, web profiles, or admin card tools.
 */

const APP_ORIGIN = 'https://app.tapnam.com'
const EVENTS_ORIGIN = 'https://events.tapnam.com'
const SLUG_ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz'
const ROLES = new Set(['sponsor', 'partner', 'exhibitor', 'speaker', 'delegate'])
const ORG_ROLES = new Set(['sponsor', 'partner', 'exhibitor'])

function hashPassword(password) {
  let str = 'tapna|' + String(password || '')
  let hash = 2166136261
  for (let i = 0; i < str.length; i++) {
    hash ^= str.charCodeAt(i)
    hash = Math.imul(hash, 16777619)
  }
  return ('00000000' + (hash >>> 0).toString(16)).slice(-8)
}

function randomBadgeSlug(len = 16) {
  const bytes = crypto.getRandomValues(new Uint8Array(len))
  let out = ''
  for (let i = 0; i < len; i++) out += SLUG_ALPHABET[bytes[i] % SLUG_ALPHABET.length]
  return out
}

/** Long public slug for app-only profiles. Never reuses 6-character NFC card slugs. */
export async function ensureAppShareSlug(env, sbClient, row) {
  const existing = String(row?.app_share_slug || '').trim()
  if (existing) return existing
  const id = String(row?.id || '').trim()
  if (!id) return ''
  for (let i = 0; i < 12; i++) {
    const slug = randomBadgeSlug(16)
    const [cards, badges, profiles] = await Promise.all([
      sbClient(env, `cards?slug=eq.${encodeURIComponent(slug)}&select=id&limit=1`),
      sbClient(env, `event_badges?slug=eq.${encodeURIComponent(slug)}&select=id&limit=1`),
      sbClient(env, `profiles?app_share_slug=eq.${encodeURIComponent(slug)}&select=id&limit=1`)
    ])
    if (cards?.length || badges?.length || profiles?.length) continue
    try {
      await sbClient(env, `profiles?id=eq.${encodeURIComponent(id)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: { app_share_slug: slug }
      })
      row.app_share_slug = slug
      return slug
    } catch {
      /* unique race — try another slug */
    }
  }
  const again = await sbClient(
    env,
    `profiles?id=eq.${encodeURIComponent(id)}&select=app_share_slug&limit=1`
  )
  const saved = String(again?.[0]?.app_share_slug || '').trim()
  if (saved) row.app_share_slug = saved
  return saved
}

function normalizeEmail(value) {
  return String(value || '').trim().toLowerCase()
}

function normalizePhone(value) {
  return String(value || '').replace(/[^\d+]/g, '')
}

function eventPublic(row) {
  if (!row) return null
  return {
    id: row.id,
    slug: row.slug,
    name: row.name,
    venue: row.venue,
    dateLabel: row.date_label || '',
    startsAt: row.starts_at || '',
    endsAt: row.ends_at || '',
    blurb: row.blurb || '',
    imageUrl: row.image_url || '',
    status: row.status
  }
}

function publicPerson(profile, attendee, { revealPrivate = false } = {}) {
  return {
    id: attendee?.id || profile?.id || '',
    profileId: profile?.id || attendee?.profile_id || '',
    name: profile?.name || '',
    company: profile?.company || '',
    title: attendee?.title || profile?.title || '',
    role: attendee?.role || 'delegate',
    avatarUrl: profile?.avatar || '',
    logoUrl: profile?.logo || '',
    website: profile?.website || '',
    phone: revealPrivate ? profile?.phone || '' : '',
    email: revealPrivate ? profile?.email || profile?.login_email || '' : '',
    personalHidden: !revealPrivate
  }
}

async function loadInterestCatalog(env, sb) {
  const [categories, presets] = await Promise.all([
    sb(
      env,
      'interest_categories?active=eq.true&select=id,label,hint,sort_order&order=sort_order.asc'
    ),
    sb(
      env,
      'interest_presets?active=eq.true&select=category_id,label,sort_order&order=sort_order.asc'
    )
  ])
  const grouped = (Array.isArray(categories) ? categories : []).map((category) => ({
    id: category.id,
    label: category.label,
    hint: category.hint || '',
    items: (Array.isArray(presets) ? presets : [])
      .filter((row) => row.category_id === category.id)
      .sort((a, b) => (a.sort_order || 0) - (b.sort_order || 0))
      .map((row) => row.label)
      .filter(Boolean)
  }))
  return {
    categories: grouped,
    presets: grouped.flatMap((category) => category.items)
  }
}

function interestSource(label, presetLabels) {
  return presetLabels.has(String(label).toLowerCase()) ? 'preset' : 'custom'
}

export async function handleEventApi(request, env, url, h) {
  const { pathname } = url
  const method = request.method
  if (
    !pathname.startsWith('/api/app/events') &&
    !pathname.startsWith('/api/app/badges') &&
    !pathname.startsWith('/api/app/invites') &&
    !pathname.startsWith('/api/app/signup') &&
    !pathname.startsWith('/api/app/interests') &&
    !pathname.startsWith('/api/app/connect') &&
    !pathname.startsWith('/api/app/activity') &&
    !pathname.startsWith('/api/app/profiles') &&
    !pathname.startsWith('/api/events-admin') &&
    !pathname.startsWith('/api/admin/event-hubs')
  ) {
    return null
  }

  const json = h.json
  const bad = h.bad
  const sb = h.sb
  const uid = h.uid
  const readJson = h.readJson

  async function logActivity(eventId, profileId, action, detail = '') {
    try {
      await sb(env, 'event_activity', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('eact'),
          event_id: eventId || null,
          profile_id: profileId || null,
          action,
          detail: String(detail || '').slice(0, 500)
        }
      })
    } catch {
      /* non-fatal */
    }
  }

  async function logApp(profileId, action, detail = '', extra = {}) {
    try {
      await sb(env, 'app_activity', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('aact'),
          profile_id: profileId || null,
          action,
          detail: String(detail || '').slice(0, 500),
          channel: String(extra.channel || '').slice(0, 32),
          slug: String(extra.slug || '').slice(0, 80)
        }
      })
    } catch {
      /* non-fatal */
    }
  }

  async function uniqueBadgeSlug() {
    for (let i = 0; i < 12; i++) {
      const slug = randomBadgeSlug(16)
      const [cards, badges, profiles] = await Promise.all([
        sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&select=id&limit=1`),
        sb(env, `event_badges?slug=eq.${encodeURIComponent(slug)}&select=id&limit=1`),
        sb(env, `profiles?app_share_slug=eq.${encodeURIComponent(slug)}&select=id&limit=1`)
      ])
      if (!cards?.length && !badges?.length && !profiles?.length) return slug
    }
    throw new Error('Could not allocate a unique badge slug')
  }

  async function loadEvent(idOrSlug) {
    const key = String(idOrSlug || '').trim()
    if (!key) return null
    let rows = await sb(
      env,
      `event_hubs?id=eq.${encodeURIComponent(key)}&deleted=eq.false&select=*&limit=1`
    )
    if (rows?.[0]) return rows[0]
    rows = await sb(
      env,
      `event_hubs?slug=eq.${encodeURIComponent(key)}&deleted=eq.false&select=*&limit=1`
    )
    return rows?.[0] || null
  }

  async function attendeeFor(eventId, profileId) {
    if (!eventId || !profileId) return null
    const rows = await sb(
      env,
      `event_attendees?event_id=eq.${encodeURIComponent(eventId)}&profile_id=eq.${encodeURIComponent(profileId)}&select=*&limit=1`
    )
    return rows?.[0] || null
  }

  async function requirePublishedEvent(id) {
    const event = await loadEvent(id)
    if (!event || event.status !== 'published') return null
    return event
  }

  async function profilesByIds(ids) {
    const unique = [...new Set((ids || []).filter(Boolean))]
    if (!unique.length) return {}
    const filter = unique.map((id) => `id.eq.${encodeURIComponent(id)}`).join(',')
    const rows = await sb(
      env,
      `profiles?or=(${filter})&deleted=eq.false&select=id,name,title,company,phone,email,login_email,avatar,logo,website,show_phone,show_email,address`
    )
    const map = {}
    for (const row of rows || []) map[row.id] = row
    return map
  }

  async function acceptedPair(a, b, eventId) {
    if (!a || !b) return false
    let q =
      `event_connect_requests?from_profile_id=eq.${encodeURIComponent(a)}` +
      `&to_profile_id=eq.${encodeURIComponent(b)}&status=eq.accepted&select=id&limit=1`
    if (eventId) q += `&event_id=eq.${encodeURIComponent(eventId)}`
    const rows = await sb(env, q)
    return Boolean(rows?.[0])
  }

  async function findProfilesByEmailOrPhone(email, phone) {
    const clauses = []
    if (email) {
      clauses.push(`login_email.ilike.${encodeURIComponent(email)}`)
      clauses.push(`email.ilike.${encodeURIComponent(email)}`)
    }
    if (phone) {
      clauses.push(`login_phone.eq.${encodeURIComponent(phone)}`)
      clauses.push(`phone.eq.${encodeURIComponent(phone)}`)
    }
    if (!clauses.length) return []
    return (
      (await sb(
        env,
        `profiles?or=(${clauses.join(',')})&deleted=eq.false&select=id,name,email,login_email,phone,login_phone,company,title&limit=10`
      )) || []
    )
  }

  async function sendInviteEmail({ email, name, eventName, token, existingAccount }) {
    if (!email || !h.sendCloudflareEmail) return
    const link = `${APP_ORIGIN}/invite/${encodeURIComponent(token)}`
    const intro = existingAccount
      ? `You already have a tap-na account. Sign in to join ${eventName}.`
      : `Complete your tap-na profile to join ${eventName}, or delete the invite if this was not meant for you.`
    await h.sendCloudflareEmail(env, {
      to: email,
      subject: `You're invited to ${eventName} on tap-na`,
      html: `<p>Hi ${name || 'there'},</p><p>${intro}</p><p><a href="${link}">Open invite</a></p><p>If the button does not work, paste this link: ${link}</p>`,
      text: `${intro}\n${link}`
    })
  }

  async function notifyConnectRequest(ownerId, fromProfile, eventName) {
    if (!ownerId || !h.sendCloudflareEmail) return
    const people = await profilesByIds([ownerId])
    const owner = people[ownerId]
    const to = String(owner?.email || owner?.login_email || '').trim()
    if (!to) return
    const who = String(fromProfile?.name || 'Someone').trim() || 'Someone'
    const eventLabel = eventName || 'an event'
    try {
      await h.sendCloudflareEmail(env, {
        to,
        silentSkip: true,
        subject: `${who} wants to connect on tap-na`,
        html: `<p>Hi ${owner?.name || 'there'},</p><p>${who} scanned your badge or asked to connect at ${eventLabel}.</p><p>Open the Tap-na app and accept the request to share your personal details.</p>`,
        text: `${who} wants to connect at ${eventLabel}. Open the Tap-na app and accept to share your personal details.`
      })
    } catch {
      /* non-fatal */
    }
  }

  async function addEventParticipant(event, body) {
    const email = normalizeEmail(body?.email)
    const phone = String(body?.phone || '').trim()
    const name = String(body?.name || '').trim()
    const role = ROLES.has(body?.role) ? body.role : 'delegate'
    if (!email && !phone) return { error: bad('Email or phone required') }
    const emailHits = email ? await findProfilesByEmailOrPhone(email, '') : []
    const phoneHits = phone ? await findProfilesByEmailOrPhone('', normalizePhone(phone)) : []
    let profileId = emailHits[0]?.id || ''
    let conflict = ''
    if (emailHits[0] && phoneHits[0] && emailHits[0].id !== phoneHits[0].id) {
      conflict = 'Email and phone belong to different accounts'
    }
    if (!profileId && phoneHits[0] && !emailHits[0]) profileId = phoneHits[0].id
    if (profileId) {
      const already = await attendeeFor(event.id, profileId)
      if (already) {
        await sb(env, `event_attendees?id=eq.${encodeURIComponent(already.id)}`, {
          method: 'PATCH',
          prefer: 'return=minimal',
          body: {
            role,
            org_id: body?.orgId || already.org_id,
            title: String(body?.title || already.title || '').trim(),
            updated_at: new Date().toISOString()
          }
        })
        return { attendee: already, linkedExisting: true, updated: true }
      }
    }
    const attendee = {
      id: uid('att'),
      event_id: event.id,
      profile_id: profileId || null,
      org_id: body?.orgId || null,
      role,
      title: String(body?.title || name || '').trim(),
      join_source: 'invite',
      profile_status: conflict ? 'conflict' : profileId ? 'complete' : 'invited'
    }
    await sb(env, 'event_attendees', { method: 'POST', prefer: 'return=minimal', body: attendee })
    if (profileId) await ensureBadge(event.id, attendee)
    const token = uid('inv')
    const invite = {
      id: uid('einv'),
      event_id: event.id,
      attendee_id: attendee.id,
      email,
      phone,
      token,
      kind: 'attendee',
      status: conflict ? 'conflict' : 'pending',
      conflict_reason: conflict,
      sms_status: 'deferred'
    }
    await sb(env, 'event_invites', { method: 'POST', prefer: 'return=minimal', body: invite })
    if (!conflict && email) {
      try {
        await sendInviteEmail({
          email,
          name: name || emailHits[0]?.name,
          eventName: event.name,
          token,
          existingAccount: Boolean(profileId)
        })
        await sb(env, `event_invites?id=eq.${encodeURIComponent(invite.id)}`, {
          method: 'PATCH',
          prefer: 'return=minimal',
          body: { status: 'sent', sent_at: new Date().toISOString() }
        })
        invite.status = 'sent'
      } catch {
        invite.status = 'pending'
      }
    }
    await logActivity(event.id, profileId || null, 'participant_add', email || phone)
    return {
      attendee,
      invite: { ...invite, url: `${APP_ORIGIN}/invite/${token}` },
      sms: { sent: false, status: 'deferred', reason: 'SMS provider is not configured yet' }
    }
  }

  async function issueSession(profileId) {
    const token = uid('tok')
    const expires = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString()
    await sb(env, 'sessions', {
      method: 'POST',
      prefer: 'return=minimal',
      body: { id: uid('sess'), profile_id: profileId, token, expires_at: expires }
    })
    return token
  }

  async function ensureBadge(eventId, attendee) {
    const existing = await sb(
      env,
      `event_badges?attendee_id=eq.${encodeURIComponent(attendee.id)}&select=*&limit=1`
    )
    if (existing?.[0]) return existing[0]
    const slug = await uniqueBadgeSlug()
    const row = {
      id: uid('bdg'),
      event_id: eventId,
      attendee_id: attendee.id,
      profile_id: attendee.profile_id || null,
      slug
    }
    await sb(env, 'event_badges', { method: 'POST', prefer: 'return=minimal', body: row })
    return row
  }

  async function requireEventAdmin(eventId) {
    const staffGate = await h.requireStaff(env, request, { roles: ['admin'] })
    if (!staffGate.error) return { staff: staffGate.staff, organizer: null }
    const profile = await h.getSessionProfile(env, request)
    if (!profile) return { error: bad('Login required', 401) }
    const rows = await sb(
      env,
      `event_organizers?event_id=eq.${encodeURIComponent(eventId)}&profile_id=eq.${encodeURIComponent(profile.id)}&status=eq.active&select=*&limit=1`
    )
    if (!rows?.[0]) return { error: bad('Forbidden', 403) }
    return { staff: null, organizer: rows[0], profile }
  }

  async function requireAnyEventAdmin() {
    const staffGate = await h.requireStaff(env, request, { roles: ['admin'] })
    if (!staffGate.error) return { staff: staffGate.staff, profile: null, eventIds: null }
    const profile = await h.getSessionProfile(env, request)
    if (!profile) return { error: bad('Login required', 401) }
    const rows = await sb(
      env,
      `event_organizers?profile_id=eq.${encodeURIComponent(profile.id)}&status=eq.active&select=event_id`
    )
    const eventIds = (rows || []).map((r) => r.event_id)
    if (!eventIds.length) return { error: bad('Forbidden', 403) }
    return { staff: null, profile, eventIds }
  }

  // ----- public badge + app signup -----

  const publicProfileMatch = pathname.match(/^\/api\/app\/profiles\/([^/]+)$/)
  if (publicProfileMatch && method === 'GET') {
    const slug = decodeURIComponent(publicProfileMatch[1] || '').trim()
    if (!slug || slug.length < 12) return bad('Profile not found', 404)
    const rows = await sb(
      env,
      `profiles?app_share_slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*&limit=1`
    )
    const row = rows?.[0]
    if (!row) return bad('Profile not found', 404)
    const pub = h.publicProfile
      ? await h.publicProfile(env, row, { includeCards: false, includePrivate: false })
      : null
    if (!pub) return bad('Profile not found', 404)
    const profile = {
      ...pub,
      phone: pub.phone || row.phone || '',
      email: pub.email || row.email || '',
      whatsapp: pub.whatsapp || '',
      workCell: pub.workCell || row.work_cell || '',
      shareSlug: pub.appShareSlug || slug,
      cardShareSlug: pub.shareSlug || '',
      appShareSlug: pub.appShareSlug || slug,
      publicProfileUrl: `${APP_ORIGIN}/p/${encodeURIComponent(slug)}`,
      cardProfileUrl: pub.shareSlug
        ? `https://tapnam.com/c/${encodeURIComponent(pub.shareSlug)}`
        : ''
    }
    return json({
      ok: true,
      card: {
        id: pub.shareSlug || slug,
        slug,
        kind: pub.cardType === 'table' ? 'table' : 'personal',
        industry: pub.industry || '',
        personalType: pub.cardType === 'table' ? '' : pub.personalType || 'business',
        status: row.disabled || pub.disabled ? 'disabled' : 'linked',
        profileId: pub.id
      },
      profile,
      destination: '',
      redirectSlug: '',
      preset: null,
      pendingTeamInvite: null,
      isDesignatedLead: false,
      teamIntegrations: null
    })
  }

  if (pathname === '/api/app/signup' && method === 'POST') {
    const body = await readJson(request)
    const email = normalizeEmail(body?.email)
    const phone = String(body?.phone || '').trim()
    const name = String(body?.name || '').trim()
    const password = String(body?.password || '')
    if (!name || !email || !password) return bad('Name, email, and password are required')
    const existing = await findProfilesByEmailOrPhone(email, '')
    if (existing.length) return bad('An account with this email already exists. Sign in instead.', 409)
    const phoneHits = phone ? await findProfilesByEmailOrPhone('', normalizePhone(phone)) : []
    if (phoneHits.length) return bad('An account with this phone already exists. Sign in instead.', 409)
    const id = uid('prf')
    await sb(env, 'profiles', {
      method: 'POST',
      prefer: 'return=minimal',
      body: {
        id,
        card_type: 'personal',
        name,
        title: String(body?.role || body?.title || '').trim(),
        company: String(body?.company || '').trim(),
        phone,
        email,
        login_email: email,
        login_phone: phone,
        password_hash: hashPassword(password),
        website: String(body?.website || '').trim(),
        address: String(body?.address || '').trim(),
        avatar: String(body?.avatar || '').trim(),
        banner: String(body?.banner || '').trim(),
        linkedin: String(body?.linkedin || '').trim(),
        instagram: String(body?.instagram || '').trim(),
        facebook: String(body?.facebook || '').trim(),
        x: String(body?.x || '').trim(),
        youtube: String(body?.youtube || '').trim(),
        tiktok: String(body?.tiktok || '').trim(),
        signup_source: 'app'
      }
    })
    const interests = Array.isArray(body?.interests) ? body.interests : []
    const catalog = await loadInterestCatalog(env, sb)
    const presetLabels = new Set(catalog.presets.map((label) => String(label).toLowerCase()))
    for (const item of interests) {
      const label = String(item?.label || item || '').trim()
      if (!label) continue
      await sb(env, 'profile_interests', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('int'),
          profile_id: id,
          label,
          source: interestSource(label, presetLabels)
        }
      })
    }
    try {
      await ensureAppShareSlug(env, sb, { id })
    } catch {
      /* slug is assigned lazily on the next profile fetch */
    }
    const token = await issueSession(id)
    await logApp(id, 'signup', email)
    return json({ ok: true, token, profileId: id })
  }

  if (pathname === '/api/app/interests/catalog' && method === 'GET') {
    const catalog = await loadInterestCatalog(env, sb)
    return json({ ok: true, ...catalog })
  }

  if (pathname === '/api/app/interests' && method === 'GET') {
    const profile = await h.getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const [catalog, rows] = await Promise.all([
      loadInterestCatalog(env, sb),
      sb(
        env,
        `profile_interests?profile_id=eq.${encodeURIComponent(profile.id)}&select=label,source&order=created_at.asc`
      )
    ])
    return json({ ok: true, ...catalog, interests: rows || [] })
  }

  if (pathname === '/api/app/interests' && method === 'PUT') {
    const profile = await h.getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const interests = Array.isArray(body?.interests) ? body.interests : []
    const catalog = await loadInterestCatalog(env, sb)
    const presetLabels = new Set(catalog.presets.map((label) => String(label).toLowerCase()))
    await sb(env, `profile_interests?profile_id=eq.${encodeURIComponent(profile.id)}`, {
      method: 'DELETE',
      prefer: 'return=minimal'
    })
    for (const item of interests) {
      const label = String(item?.label || item || '').trim()
      if (!label) continue
      await sb(env, 'profile_interests', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('int'),
          profile_id: profile.id,
          label,
          source: interestSource(label, presetLabels)
        }
      })
    }
    return json({ ok: true })
  }

  const inviteMatch = pathname.match(/^\/api\/app\/invites\/([^/]+)(?:\/(complete|decline))?$/)
  if (inviteMatch && method === 'GET' && !inviteMatch[2]) {
    const token = decodeURIComponent(inviteMatch[1])
    const rows = await sb(env, `event_invites?token=eq.${encodeURIComponent(token)}&select=*&limit=1`)
    const invite = rows?.[0]
    if (!invite) return bad('Invite not found', 404)
    const event = await loadEvent(invite.event_id)
    const existing = invite.email ? await findProfilesByEmailOrPhone(invite.email, '') : []
    let attendee = null
    if (invite.attendee_id) {
      const attendeeRows = await sb(
        env,
        `event_attendees?id=eq.${encodeURIComponent(invite.attendee_id)}&select=*&limit=1`
      )
      attendee = attendeeRows?.[0] || null
    }
    const linked = existing[0] || (attendee?.profile_id ? (await profilesByIds([attendee.profile_id]))[attendee.profile_id] : null)
    return json({
      ok: true,
      invite: {
        email: invite.email,
        phone: invite.phone,
        kind: invite.kind,
        status: invite.status,
        conflictReason: invite.conflict_reason || '',
        existingAccount: existing.length > 0,
        name: linked?.name || attendee?.title || '',
        role: attendee?.role || '',
        company: linked?.company || '',
        title: attendee?.title || linked?.title || ''
      },
      event: eventPublic(event)
    })
  }

  if (inviteMatch && inviteMatch[2] === 'decline' && method === 'POST') {
    const token = decodeURIComponent(inviteMatch[1])
    const rows = await sb(env, `event_invites?token=eq.${encodeURIComponent(token)}&select=*&limit=1`)
    const invite = rows?.[0]
    if (!invite) return bad('Invite not found', 404)
    await sb(env, `event_invites?id=eq.${encodeURIComponent(invite.id)}`, {
      method: 'PATCH',
      prefer: 'return=minimal',
      body: { status: 'declined' }
    })
    if (invite.attendee_id) {
      await sb(env, `event_attendees?id=eq.${encodeURIComponent(invite.attendee_id)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: { profile_status: 'deleted', updated_at: new Date().toISOString() }
      })
    }
    return json({ ok: true })
  }

  if (inviteMatch && inviteMatch[2] === 'complete' && method === 'POST') {
    const token = decodeURIComponent(inviteMatch[1])
    const body = await readJson(request)
    const rows = await sb(env, `event_invites?token=eq.${encodeURIComponent(token)}&select=*&limit=1`)
    const invite = rows?.[0]
    if (!invite) return bad('Invite not found', 404)
    if (invite.status === 'declined') return bad('This invite was deleted', 409)
    const sessionProfile = await h.getSessionProfile(env, request)
    const email = normalizeEmail(invite.email || body?.email)
    const existing = email ? await findProfilesByEmailOrPhone(email, '') : []
    let profile = sessionProfile
    if (sessionProfile && email) {
      const sessionEmail = normalizeEmail(sessionProfile.login_email || sessionProfile.email)
      if (sessionEmail && sessionEmail !== email) {
        return bad('You are signed in with a different account than this invite.', 409)
      }
    }
    if (!profile && existing[0]) {
      return json({
        ok: false,
        needsLogin: true,
        email,
        error: 'An account already exists for this email. Sign in to join the event.'
      }, 409)
    }
    let createdFromInvite = false
    if (!profile) {
      const password = String(body?.password || '')
      const name = String(body?.name || '').trim()
      if (!name || !password) return bad('Name and password are required')
      const id = uid('prf')
      await sb(env, 'profiles', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id,
          card_type: 'personal',
          name,
          title: String(body?.role || '').trim(),
          company: String(body?.company || '').trim(),
          phone: String(body?.phone || invite.phone || '').trim(),
          email,
          login_email: email,
          login_phone: String(body?.phone || invite.phone || '').trim(),
          password_hash: hashPassword(password),
          website: String(body?.website || '').trim(),
          address: String(body?.address || '').trim(),
          avatar: String(body?.avatar || '').trim(),
          banner: String(body?.banner || '').trim(),
          linkedin: String(body?.linkedin || '').trim(),
          instagram: String(body?.instagram || '').trim(),
          facebook: String(body?.facebook || '').trim(),
          x: String(body?.x || '').trim(),
          signup_source: 'event'
        }
      })
      profile = { id, name, email }
      createdFromInvite = true
    }
    try {
      await ensureAppShareSlug(env, sb, profile)
    } catch {
      /* slug is assigned lazily on the next profile fetch */
    }
    if (invite.attendee_id) {
      await sb(env, `event_attendees?id=eq.${encodeURIComponent(invite.attendee_id)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: {
          profile_id: profile.id,
          profile_status: 'complete',
          updated_at: new Date().toISOString()
        }
      })
      const attendeeRows = await sb(
        env,
        `event_attendees?id=eq.${encodeURIComponent(invite.attendee_id)}&select=*&limit=1`
      )
      if (attendeeRows?.[0]) await ensureBadge(invite.event_id, { ...attendeeRows[0], profile_id: profile.id })
    }
    if (invite.org_rep_id) {
      await sb(env, `event_org_reps?id=eq.${encodeURIComponent(invite.org_rep_id)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: { profile_id: profile.id, invite_status: 'accepted', updated_at: new Date().toISOString() }
      })
    }
    if (invite.kind === 'organizer') {
      await sb(
        env,
        `event_organizers?event_id=eq.${encodeURIComponent(invite.event_id)}&email=eq.${encodeURIComponent(email)}`,
        {
          method: 'PATCH',
          prefer: 'return=minimal',
          body: { profile_id: profile.id, status: 'active', updated_at: new Date().toISOString() }
        }
      )
    }
    const interests = Array.isArray(body?.interests) ? body.interests : []
    const catalog = await loadInterestCatalog(env, sb)
    const presetLabels = new Set(catalog.presets.map((label) => String(label).toLowerCase()))
    for (const item of interests) {
      const label = String(item?.label || item || '').trim()
      if (!label) continue
      await sb(env, 'profile_interests', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('int'),
          profile_id: profile.id,
          label,
          source: interestSource(label, presetLabels)
        }
      }).catch(() => {})
    }
    await sb(env, `event_invites?id=eq.${encodeURIComponent(invite.id)}`, {
      method: 'PATCH',
      prefer: 'return=minimal',
      body: { status: 'accepted', accepted_at: new Date().toISOString() }
    })
    const sessionToken = sessionProfile ? null : await issueSession(profile.id)
    await logActivity(invite.event_id, profile.id, 'invite_complete', invite.kind)
    if (createdFromInvite) await logApp(profile.id, 'signup', invite.kind || 'invite')
    else await logApp(profile.id, 'invite_complete', invite.kind || '')
    return json({ ok: true, token: sessionToken, profileId: profile.id, eventId: invite.event_id })
  }

  const badgeMatch = pathname.match(/^\/api\/app\/badges\/([^/]+)(?:\/(scan))?$/)
  if (badgeMatch && method === 'GET' && !badgeMatch[2]) {
    const slug = decodeURIComponent(badgeMatch[1])
    const badges = await sb(env, `event_badges?slug=eq.${encodeURIComponent(slug)}&select=*&limit=1`)
    const badge = badges?.[0]
    if (!badge) return bad('Badge not found', 404)
    const event = await loadEvent(badge.event_id)
    const attendeeRows = await sb(
      env,
      `event_attendees?id=eq.${encodeURIComponent(badge.attendee_id)}&select=*&limit=1`
    )
    const attendee = attendeeRows?.[0]
    const people = await profilesByIds([badge.profile_id || attendee?.profile_id])
    const profile = people[badge.profile_id || attendee?.profile_id]
    const viewer = await h.getSessionProfile(env, request)
    const reveal =
      viewer &&
      profile &&
      (viewer.id === profile.id || (await acceptedPair(viewer.id, profile.id, badge.event_id)))
    return json({
      ok: true,
      badge: {
        slug: badge.slug,
        url: `${APP_ORIGIN}/c/${encodeURIComponent(badge.slug)}`,
        eventId: badge.event_id
      },
      event: eventPublic(event),
      card: publicPerson(profile, attendee, { revealPrivate: reveal })
    })
  }

  if (badgeMatch && badgeMatch[2] === 'scan' && method === 'POST') {
    const viewer = await h.getSessionProfile(env, request)
    if (!viewer) return bad('Unauthorized', 401)
    const slug = decodeURIComponent(badgeMatch[1])
    const badges = await sb(env, `event_badges?slug=eq.${encodeURIComponent(slug)}&select=*&limit=1`)
    const badge = badges?.[0]
    if (!badge) return bad('Badge not found', 404)
    const ownerId = badge.profile_id
    if (!ownerId) return bad('Badge is not linked to a profile yet', 409)
    if (ownerId === viewer.id) return bad('You cannot scan your own badge')
    const myAttendee = await attendeeFor(badge.event_id, viewer.id)
    const theirAttendee = await attendeeFor(badge.event_id, ownerId)
    await sb(env, 'event_taps', {
      method: 'POST',
      prefer: 'return=minimal',
      body: {
        id: uid('tap'),
        event_id: badge.event_id,
        from_profile_id: viewer.id,
        to_profile_id: ownerId,
        source: 'badge'
      }
    })
    const existing = await sb(
      env,
      `event_connect_requests?from_profile_id=eq.${encodeURIComponent(viewer.id)}&to_profile_id=eq.${encodeURIComponent(ownerId)}&event_id=eq.${encodeURIComponent(badge.event_id)}&select=*&limit=1`
    )
    let connect = existing?.[0]
    if (!connect) {
      connect = {
        id: uid('ecn'),
        event_id: badge.event_id,
        from_profile_id: viewer.id,
        to_profile_id: ownerId,
        badge_id: badge.id,
        status: 'pending'
      }
      await sb(env, 'event_connect_requests', { method: 'POST', prefer: 'return=minimal', body: connect })
      const event = await loadEvent(badge.event_id)
      await notifyConnectRequest(ownerId, viewer, event?.name)
    }
    if (myAttendee && theirAttendee) {
      const roomExisting = await sb(
        env,
        `event_rooms?event_id=eq.${encodeURIComponent(badge.event_id)}&or=(and(from_profile_id.eq.${encodeURIComponent(viewer.id)},to_profile_id.eq.${encodeURIComponent(ownerId)}),and(from_profile_id.eq.${encodeURIComponent(ownerId)},to_profile_id.eq.${encodeURIComponent(viewer.id)}))&status=neq.declined&select=*&limit=1`
      )
      if (!roomExisting?.[0]) {
        await sb(env, 'event_rooms', {
          method: 'POST',
          prefer: 'return=minimal',
          body: {
            id: uid('erm'),
            event_id: badge.event_id,
            from_profile_id: viewer.id,
            to_profile_id: ownerId,
            topic: 'Badge scan',
            status: 'pending'
          }
        })
      }
    }
    const people = await profilesByIds([ownerId])
    const reveal = await acceptedPair(viewer.id, ownerId, badge.event_id)
    await logActivity(badge.event_id, viewer.id, 'badge_scan', slug)
    await logApp(viewer.id, 'badge_scan', slug, { channel: 'qr', slug })
    return json({
      ok: true,
      connect,
      sameEvent: Boolean(myAttendee && theirAttendee),
      card: publicPerson(people[ownerId], theirAttendee, { revealPrivate: reveal })
    })
  }

  if (pathname === '/api/app/connect' && method === 'GET') {
    const profile = await h.getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const incoming = await sb(
      env,
      `event_connect_requests?to_profile_id=eq.${encodeURIComponent(profile.id)}&select=*&order=created_at.desc&limit=100`
    )
    const outgoing = await sb(
      env,
      `event_connect_requests?from_profile_id=eq.${encodeURIComponent(profile.id)}&select=*&order=created_at.desc&limit=100`
    )
    const people = await profilesByIds([
      ...(incoming || []).map((row) => row.from_profile_id),
      ...(outgoing || []).map((row) => row.to_profile_id)
    ])
    const decorate = (row, peerId) => ({
      ...row,
      peerName: people[peerId]?.name || '',
      peerCompany: people[peerId]?.company || ''
    })
    return json({
      ok: true,
      incoming: (incoming || []).map((row) => decorate(row, row.from_profile_id)),
      outgoing: (outgoing || []).map((row) => decorate(row, row.to_profile_id))
    })
  }

  const connectMatch = pathname.match(/^\/api\/app\/connect\/([^/]+)\/(accept|decline)$/)
  if (connectMatch && method === 'POST') {
    const profile = await h.getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const id = decodeURIComponent(connectMatch[1])
    const rows = await sb(env, `event_connect_requests?id=eq.${encodeURIComponent(id)}&select=*&limit=1`)
    const reqRow = rows?.[0]
    if (!reqRow) return bad('Request not found', 404)
    if (reqRow.to_profile_id !== profile.id) return bad('Forbidden', 403)
    const status = connectMatch[2] === 'accept' ? 'accepted' : 'declined'
    await sb(env, `event_connect_requests?id=eq.${encodeURIComponent(id)}`, {
      method: 'PATCH',
      prefer: 'return=minimal',
      body: { status, updated_at: new Date().toISOString() }
    })
    if (status === 'accepted' && reqRow.event_id) {
      await sb(
        env,
        `event_rooms?event_id=eq.${encodeURIComponent(reqRow.event_id)}&from_profile_id=eq.${encodeURIComponent(reqRow.from_profile_id)}&to_profile_id=eq.${encodeURIComponent(reqRow.to_profile_id)}`,
        {
          method: 'PATCH',
          prefer: 'return=minimal',
          body: { status: 'accepted', updated_at: new Date().toISOString() }
        }
      )
    }
    await logActivity(reqRow.event_id, profile.id, `connect_${status}`, reqRow.from_profile_id)
    await logApp(profile.id, `connect_${status}`, reqRow.from_profile_id)
    return json({ ok: true, status })
  }

  if (pathname === '/api/app/activity' && method === 'POST') {
    const profile = await h.getSessionProfile(env, request)
    const body = await readJson(request)
    await logApp(profile?.id || null, String(body?.action || 'open'), String(body?.detail || ''))
    return json({ ok: true })
  }

  // ----- attendee app events -----

  if (pathname === '/api/app/events' && method === 'GET') {
    const profile = await h.getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const rows = await sb(
      env,
      'event_hubs?status=eq.published&deleted=eq.false&select=*&order=starts_at.asc'
    )
    const mine = await sb(
      env,
      `event_attendees?profile_id=eq.${encodeURIComponent(profile.id)}&select=event_id,role,profile_status`
    )
    const mineMap = {}
    for (const row of mine || []) mineMap[row.event_id] = row
    return json({
      ok: true,
      events: (rows || []).map((row) => ({
        ...eventPublic(row),
        joined: Boolean(mineMap[row.id]),
        myRole: mineMap[row.id]?.role || ''
      }))
    })
  }

  const eventMatch = pathname.match(
    /^\/api\/app\/events\/([^/]+)(?:\/(join|participants|products|sessions|zones|matches|rooms|taps))?(?:\/([^/]+)(?:\/(accept|decline|messages))?)?$/
  )
  if (eventMatch) {
    const event = await requirePublishedEvent(decodeURIComponent(eventMatch[1]))
    if (!event) return bad('Event not found', 404)
    const profile = await h.getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const action = eventMatch[2] || ''
    const nestedId = eventMatch[3] ? decodeURIComponent(eventMatch[3]) : ''
    const nestedAction = eventMatch[4] || ''
    const me = await attendeeFor(event.id, profile.id)

    if (!action && method === 'GET') {
      const [participants, products, sessions, zones, rooms, taps] = await Promise.all([
        sb(env, `event_attendees?event_id=eq.${encodeURIComponent(event.id)}&profile_status=neq.deleted&select=id`),
        sb(env, `event_products?event_id=eq.${encodeURIComponent(event.id)}&select=id`),
        sb(env, `event_sessions?event_id=eq.${encodeURIComponent(event.id)}&select=id`),
        sb(env, `event_floor_zones?event_id=eq.${encodeURIComponent(event.id)}&select=id`),
        sb(
          env,
          `event_rooms?event_id=eq.${encodeURIComponent(event.id)}&or=(from_profile_id.eq.${encodeURIComponent(profile.id)},to_profile_id.eq.${encodeURIComponent(profile.id)})&status=neq.declined&select=id,status`
        ),
        sb(
          env,
          `event_taps?event_id=eq.${encodeURIComponent(event.id)}&or=(from_profile_id.eq.${encodeURIComponent(profile.id)},to_profile_id.eq.${encodeURIComponent(profile.id)})&select=id`
        )
      ])
      const pending = (rooms || []).filter((r) => r.status === 'pending').length
      return json({
        ok: true,
        event: { ...eventPublic(event), joined: Boolean(me), myRole: me?.role || '' },
        counts: {
          participants: (participants || []).length,
          products: (products || []).length,
          sessions: (sessions || []).length,
          zones: (zones || []).length,
          rooms: (rooms || []).length,
          pending,
          taps: (taps || []).length
        }
      })
    }

    if (action === 'join' && method === 'POST') {
      if (me) return json({ ok: true, attendee: me, joined: true })
      const attendee = {
        id: uid('att'),
        event_id: event.id,
        profile_id: profile.id,
        role: 'delegate',
        title: profile.title || '',
        join_source: 'self',
        profile_status: 'complete'
      }
      await sb(env, 'event_attendees', { method: 'POST', prefer: 'return=minimal', body: attendee })
      const badge = await ensureBadge(event.id, attendee)
      await logActivity(event.id, profile.id, 'join', 'self')
      await logApp(profile.id, 'event_join', event.id)
      return json({ ok: true, attendee, badge: { slug: badge.slug, url: `${APP_ORIGIN}/c/${badge.slug}` } })
    }

    if (action === 'participants' && method === 'GET') {
      const rows = await sb(
        env,
        `event_attendees?event_id=eq.${encodeURIComponent(event.id)}&profile_status=neq.deleted&select=*&order=created_at.asc`
      )
      const people = await profilesByIds((rows || []).map((r) => r.profile_id))
      const out = []
      for (const row of rows || []) {
        if (!row.profile_id || row.profile_id === profile.id) continue
        const reveal = await acceptedPair(profile.id, row.profile_id, event.id)
        out.push(publicPerson(people[row.profile_id], row, { revealPrivate: reveal }))
      }
      return json({ ok: true, participants: out })
    }

    if (action === 'products' && method === 'GET') {
      const rows = await sb(
        env,
        `event_products?event_id=eq.${encodeURIComponent(event.id)}&select=*&order=sort_order.asc`
      )
      return json({
        ok: true,
        products: (rows || []).map((r) => ({
          id: r.id,
          name: r.name,
          company: r.company,
          category: r.category,
          imageUrl: r.image_url
        }))
      })
    }

    if (action === 'sessions' && method === 'GET') {
      const rows = await sb(
        env,
        `event_sessions?event_id=eq.${encodeURIComponent(event.id)}&select=*&order=sort_order.asc`
      )
      return json({
        ok: true,
        sessions: (rows || []).map((r) => ({
          id: r.id,
          title: r.title,
          timeLabel: r.time_label,
          venue: r.venue,
          speaker: r.speaker,
          speakerAvatarUrl: r.speaker_avatar_url
        }))
      })
    }

    if (action === 'zones' && method === 'GET') {
      const rows = await sb(
        env,
        `event_floor_zones?event_id=eq.${encodeURIComponent(event.id)}&select=*&order=sort_order.asc`
      )
      return json({
        ok: true,
        zones: (rows || []).map((r) => ({
          id: r.id,
          name: r.name,
          hall: r.hall,
          note: r.note,
          imageUrl: r.image_url
        }))
      })
    }

    if (action === 'matches' && method === 'GET') {
      const rows = await sb(
        env,
        `event_attendees?event_id=eq.${encodeURIComponent(event.id)}&profile_status=neq.deleted&select=*`
      )
      const people = await profilesByIds((rows || []).map((r) => r.profile_id))
      const myInterests = await sb(
        env,
        `profile_interests?profile_id=eq.${encodeURIComponent(profile.id)}&select=label`
      )
      const mine = new Set((myInterests || []).map((i) => String(i.label || '').toLowerCase()))
      const leads = []
      for (const row of rows || []) {
        if (!row.profile_id || row.profile_id === profile.id) continue
        const other = people[row.profile_id]
        if (!other) continue
        let score = 55
        if (me?.role === 'delegate' && row.role !== 'delegate') score += 15
        if (me?.role !== 'delegate' && row.role === 'delegate') score += 10
        const their = await sb(
          env,
          `profile_interests?profile_id=eq.${encodeURIComponent(row.profile_id)}&select=label`
        )
        const overlap = (their || []).filter((i) => mine.has(String(i.label || '').toLowerCase()))
        score += Math.min(25, overlap.length * 8)
        if (String(other.company || '').toLowerCase() === String(profile.company || '').toLowerCase()) score -= 10
        score = Math.max(40, Math.min(98, score))
        leads.push({
          id: row.id,
          profileId: row.profile_id,
          name: other.name,
          company: other.company,
          reason: overlap.length
            ? `Shared interests: ${overlap.map((i) => i.label).join(', ')}`
            : `${row.role} at ${other.company || 'this event'}`,
          scoreLabel: `${score}% match`,
          avatarUrl: other.avatar || '',
          logoUrl: other.logo || ''
        })
      }
      leads.sort((a, b) => parseInt(b.scoreLabel, 10) - parseInt(a.scoreLabel, 10))
      return json({ ok: true, matches: leads.slice(0, 20) })
    }

    if (action === 'rooms' && !nestedId && method === 'GET') {
      if (!me) return bad('Join this event to use networking', 403)
      const rows = await sb(
        env,
        `event_rooms?event_id=eq.${encodeURIComponent(event.id)}&or=(from_profile_id.eq.${encodeURIComponent(profile.id)},to_profile_id.eq.${encodeURIComponent(profile.id)})&order=updated_at.desc`
      )
      const peerIds = (rows || []).map((r) =>
        r.from_profile_id === profile.id ? r.to_profile_id : r.from_profile_id
      )
      const people = await profilesByIds(peerIds)
      const rooms = []
      for (const row of rows || []) {
        const peerId = row.from_profile_id === profile.id ? row.to_profile_id : row.from_profile_id
        const peerAtt = await attendeeFor(event.id, peerId)
        const reveal = row.status === 'accepted' && (await acceptedPair(profile.id, peerId, event.id))
        const peer = publicPerson(people[peerId], peerAtt, { revealPrivate: reveal })
        const messages = await sb(
          env,
          `event_messages?room_id=eq.${encodeURIComponent(row.id)}&select=*&order=created_at.asc`
        )
        rooms.push({
          id: row.id,
          eventId: event.id,
          peerId: peerAtt?.id || peerId,
          peerProfileId: peerId,
          peerName: peer.name,
          peerCompany: peer.company,
          direction: row.from_profile_id === profile.id ? 'outgoing' : 'incoming',
          status: row.status,
          topic: row.topic,
          meetTimeLabel: row.meet_time_label || null,
          meetVenue: row.meet_venue || null,
          messages: (messages || []).map((m) => ({
            id: m.id,
            text: m.body,
            fromMe: m.sender_profile_id === profile.id,
            sentAt: m.created_at
          }))
        })
      }
      return json({ ok: true, rooms })
    }

    if (action === 'rooms' && !nestedId && method === 'POST') {
      if (!me) return bad('Join this event to connect', 403)
      const body = await readJson(request)
      const peerProfileId = String(body?.peerProfileId || body?.profileId || '').trim()
      const peerAttendeeId = String(body?.peerId || '').trim()
      let peerAtt = null
      if (peerProfileId) peerAtt = await attendeeFor(event.id, peerProfileId)
      if (!peerAtt && peerAttendeeId) {
        const found = await sb(
          env,
          `event_attendees?id=eq.${encodeURIComponent(peerAttendeeId)}&event_id=eq.${encodeURIComponent(event.id)}&select=*&limit=1`
        )
        peerAtt = found?.[0] || null
      }
      if (!peerAtt?.profile_id) return bad('Participant not found', 404)
      if (peerAtt.profile_id === profile.id) return bad('You cannot connect with yourself')
      const existing = await sb(
        env,
        `event_rooms?event_id=eq.${encodeURIComponent(event.id)}&or=(and(from_profile_id.eq.${encodeURIComponent(profile.id)},to_profile_id.eq.${encodeURIComponent(peerAtt.profile_id)}),and(from_profile_id.eq.${encodeURIComponent(peerAtt.profile_id)},to_profile_id.eq.${encodeURIComponent(profile.id)}))&status=neq.declined&select=*&limit=1`
      )
      if (existing?.[0]) return json({ ok: true, room: existing[0] })
      const topic = String(body?.topic || '').trim()
      const room = {
        id: uid('erm'),
        event_id: event.id,
        from_profile_id: profile.id,
        to_profile_id: peerAtt.profile_id,
        topic,
        status: 'pending'
      }
      await sb(env, 'event_rooms', { method: 'POST', prefer: 'return=minimal', body: room })
      const intro =
        `Hi, I would like to connect with you at ${event.name}` +
        (topic ? `. I want to talk about: ${topic}.` : '.')
      await sb(env, 'event_messages', {
        method: 'POST',
        prefer: 'return=minimal',
        body: { id: uid('msg'), room_id: room.id, sender_profile_id: profile.id, body: intro }
      })
      await sb(env, 'event_connect_requests', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('ecn'),
          event_id: event.id,
          from_profile_id: profile.id,
          to_profile_id: peerAtt.profile_id,
          status: 'pending'
        }
      }).catch(() => {})
      await notifyConnectRequest(peerAtt.profile_id, profile, event.name)
      await logActivity(event.id, profile.id, 'connect', peerAtt.profile_id)
      await logApp(profile.id, 'connect', peerAtt.profile_id)
      return json({ ok: true, room })
    }

    if (action === 'rooms' && nestedId && nestedAction === 'accept' && method === 'POST') {
      const rooms = await sb(env, `event_rooms?id=eq.${encodeURIComponent(nestedId)}&select=*&limit=1`)
      const room = rooms?.[0]
      if (!room || room.event_id !== event.id) return bad('Room not found', 404)
      if (room.to_profile_id !== profile.id) return bad('Only the recipient can accept', 403)
      const body = (await readJson(request)) || {}
      await sb(env, `event_rooms?id=eq.${encodeURIComponent(room.id)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: {
          status: 'accepted',
          meet_time_label: String(body.meetTimeLabel || '').trim(),
          meet_venue: String(body.meetVenue || '').trim(),
          updated_at: new Date().toISOString()
        }
      })
      await sb(
        env,
        `event_connect_requests?event_id=eq.${encodeURIComponent(event.id)}&from_profile_id=eq.${encodeURIComponent(room.from_profile_id)}&to_profile_id=eq.${encodeURIComponent(profile.id)}`,
        {
          method: 'PATCH',
          prefer: 'return=minimal',
          body: { status: 'accepted', updated_at: new Date().toISOString() }
        }
      )
      return json({ ok: true })
    }

    if (action === 'rooms' && nestedId && nestedAction === 'decline' && method === 'POST') {
      const rooms = await sb(env, `event_rooms?id=eq.${encodeURIComponent(nestedId)}&select=*&limit=1`)
      const room = rooms?.[0]
      if (!room || room.event_id !== event.id) return bad('Room not found', 404)
      if (room.to_profile_id !== profile.id && room.from_profile_id !== profile.id) return bad('Forbidden', 403)
      await sb(env, `event_rooms?id=eq.${encodeURIComponent(room.id)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: { status: 'declined', updated_at: new Date().toISOString() }
      })
      await sb(
        env,
        `event_connect_requests?event_id=eq.${encodeURIComponent(event.id)}&from_profile_id=eq.${encodeURIComponent(room.from_profile_id)}&to_profile_id=eq.${encodeURIComponent(room.to_profile_id)}`,
        {
          method: 'PATCH',
          prefer: 'return=minimal',
          body: { status: 'declined', updated_at: new Date().toISOString() }
        }
      )
      return json({ ok: true })
    }

    if (action === 'rooms' && nestedId && nestedAction === 'messages' && method === 'GET') {
      const rooms = await sb(env, `event_rooms?id=eq.${encodeURIComponent(nestedId)}&select=*&limit=1`)
      const room = rooms?.[0]
      if (!room || room.event_id !== event.id) return bad('Room not found', 404)
      if (room.from_profile_id !== profile.id && room.to_profile_id !== profile.id) return bad('Forbidden', 403)
      const messages = await sb(
        env,
        `event_messages?room_id=eq.${encodeURIComponent(room.id)}&select=*&order=created_at.asc`
      )
      return json({
        ok: true,
        messages: (messages || []).map((m) => ({
          id: m.id,
          text: m.body,
          fromMe: m.sender_profile_id === profile.id,
          sentAt: m.created_at
        }))
      })
    }

    if (action === 'rooms' && nestedId && nestedAction === 'messages' && method === 'POST') {
      const rooms = await sb(env, `event_rooms?id=eq.${encodeURIComponent(nestedId)}&select=*&limit=1`)
      const room = rooms?.[0]
      if (!room || room.event_id !== event.id) return bad('Room not found', 404)
      if (room.from_profile_id !== profile.id && room.to_profile_id !== profile.id) return bad('Forbidden', 403)
      if (room.status !== 'accepted') return bad('Accept the request before chatting', 403)
      const body = await readJson(request)
      const text = String(body?.text || '').trim()
      if (!text) return bad('Message required')
      const msg = { id: uid('msg'), room_id: room.id, sender_profile_id: profile.id, body: text }
      await sb(env, 'event_messages', { method: 'POST', prefer: 'return=minimal', body: msg })
      return json({ ok: true, message: { id: msg.id, text, fromMe: true, sentAt: new Date().toISOString() } })
    }

    if (action === 'taps' && method === 'GET') {
      const rows = await sb(
        env,
        `event_taps?event_id=eq.${encodeURIComponent(event.id)}&or=(from_profile_id.eq.${encodeURIComponent(profile.id)},to_profile_id.eq.${encodeURIComponent(profile.id)})&select=*&order=created_at.desc`
      )
      const peerIds = (rows || []).map((r) =>
        r.from_profile_id === profile.id ? r.to_profile_id : r.from_profile_id
      )
      const people = await profilesByIds(peerIds)
      return json({
        ok: true,
        taps: (rows || []).map((r) => {
          const peerId = r.from_profile_id === profile.id ? r.to_profile_id : r.from_profile_id
          const peer = people[peerId] || {}
          return {
            id: r.id,
            name: peer.name || '',
            company: peer.company || '',
            tappedAtLabel: r.created_at,
            avatarUrl: peer.avatar || '',
            incoming: r.to_profile_id === profile.id
          }
        })
      })
    }
  }

  // ----- super admin event hubs -----

  if (pathname === '/api/admin/event-hubs' && method === 'GET') {
    const gate = await h.requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const [events, organizers, attendees, invites] = await Promise.all([
      sb(env, 'event_hubs?deleted=eq.false&select=*&order=starts_at.desc'),
      sb(env, 'event_organizers?select=id,event_id,profile_id,email,name,status,created_at&order=created_at.desc'),
      sb(env, 'event_attendees?select=id,event_id,profile_status'),
      sb(env, 'event_invites?select=id,event_id,kind,status,email')
    ])
    const organizersByEvent = {}
    for (const row of organizers || []) {
      if (!organizersByEvent[row.event_id]) organizersByEvent[row.event_id] = []
      organizersByEvent[row.event_id].push({
        id: row.id,
        name: row.name || '',
        email: row.email || '',
        status: row.status || '',
        profileId: row.profile_id || ''
      })
    }
    const countBy = (rows) => {
      const map = {}
      for (const row of rows || []) {
        const id = row.event_id
        if (!id) continue
        map[id] = (map[id] || 0) + 1
      }
      return map
    }
    const attendeeCounts = countBy(attendees)
    const inviteCounts = countBy(invites)
    const pendingCounts = countBy((invites || []).filter((row) => row.status === 'pending' || row.status === 'sent'))
    return json({
      ok: true,
      inviteOnly: true,
      manageOrigin: EVENTS_ORIGIN,
      totals: {
        events: (events || []).length,
        organizers: (organizers || []).length,
        attendees: (attendees || []).length,
        invites: (invites || []).length,
        pendingInvites: (invites || []).filter((row) => row.status === 'pending' || row.status === 'sent').length
      },
      events: (events || []).map((row) => ({
        ...eventPublic(row),
        attendeeCount: attendeeCounts[row.id] || 0,
        organizerCount: (organizersByEvent[row.id] || []).length,
        inviteCount: inviteCounts[row.id] || 0,
        pendingInviteCount: pendingCounts[row.id] || 0,
        organizers: organizersByEvent[row.id] || [],
        manageUrl: `${EVENTS_ORIGIN}/admin/events/${encodeURIComponent(row.id)}`
      }))
    })
  }

  if (pathname === '/api/admin/event-hubs' && method === 'POST') {
    const gate = await h.requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const name = String(body?.name || '').trim()
    if (!name) return bad('Name required')
    const id = uid('evt')
    const slugBase = name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || id
    const row = {
      id,
      slug: `${slugBase}-${id.slice(-6)}`,
      name,
      venue: String(body?.venue || '').trim(),
      date_label: String(body?.dateLabel || '').trim(),
      blurb: String(body?.blurb || '').trim(),
      image_url: String(body?.imageUrl || '').trim(),
      status: body?.status === 'published' ? 'published' : 'draft',
      starts_at: body?.startsAt || null,
      ends_at: body?.endsAt || null
    }
    await sb(env, 'event_hubs', { method: 'POST', prefer: 'return=minimal', body: row })
    return json({ ok: true, event: eventPublic(row) })
  }

  const adminHubMatch = pathname.match(/^\/api\/admin\/event-hubs\/([^/]+)(?:\/(organizers))?$/)
  if (adminHubMatch) {
    const gate = await h.requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const event = await loadEvent(decodeURIComponent(adminHubMatch[1]))
    if (!event || event.deleted) return bad('Event not found', 404)
    const section = adminHubMatch[2] || ''

    if (!section && method === 'PUT') {
      const body = await readJson(request)
      const patch = { updated_at: new Date().toISOString() }
      if (body.name !== undefined) patch.name = String(body.name || '').trim()
      if (body.venue !== undefined) patch.venue = String(body.venue || '').trim()
      if (body.dateLabel !== undefined) patch.date_label = String(body.dateLabel || '').trim()
      if (body.status !== undefined && ['draft', 'published', 'archived'].includes(body.status)) {
        patch.status = body.status
      }
      await sb(env, `event_hubs?id=eq.${encodeURIComponent(event.id)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: patch
      })
      return json({ ok: true, event: eventPublic({ ...event, ...patch }) })
    }

    if (section === 'organizers' && method === 'POST') {
      const body = await readJson(request)
      const email = normalizeEmail(body?.email)
      if (!email) return bad('Email required')
      const hits = await findProfilesByEmailOrPhone(email, '')
      const token = uid('inv')
      const row = {
        id: uid('eorg'),
        event_id: event.id,
        profile_id: hits[0]?.id || null,
        email,
        name: String(body?.name || '').trim(),
        invite_token: token,
        status: hits[0] ? 'active' : 'invited'
      }
      try {
        await sb(env, 'event_organizers', { method: 'POST', prefer: 'return=minimal', body: row })
      } catch {
        return bad('That organizer is already invited to this event')
      }
      await sb(env, 'event_invites', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('einv'),
          event_id: event.id,
          email,
          token,
          kind: 'organizer',
          status: 'pending',
          sms_status: 'deferred'
        }
      })
      try {
        await sendInviteEmail({
          email,
          name: row.name,
          eventName: event.name,
          token,
          existingAccount: Boolean(hits[0])
        })
      } catch {
        /* invite row still created */
      }
      return json({
        ok: true,
        organizer: {
          id: row.id,
          name: row.name,
          email: row.email,
          status: row.status,
          profileId: row.profile_id || ''
        },
        inviteUrl: `${EVENTS_ORIGIN}/login`
      })
    }
  }

  // ----- events admin -----

  if (pathname === '/api/events-admin/session' && method === 'GET') {
    const gate = await requireAnyEventAdmin()
    if (gate.error) return gate.error
    return json({
      ok: true,
      staff: Boolean(gate.staff),
      organizer: Boolean(gate.profile),
      eventIds: gate.eventIds
    })
  }

  if (pathname === '/api/events-admin/events' && method === 'GET') {
    const gate = await requireAnyEventAdmin()
    if (gate.error) return gate.error
    let rows
    if (gate.staff) {
      rows = await sb(env, 'event_hubs?deleted=eq.false&select=*&order=starts_at.desc')
    } else {
      const filter = gate.eventIds.map((id) => `id.eq.${encodeURIComponent(id)}`).join(',')
      rows = await sb(env, `event_hubs?or=(${filter})&deleted=eq.false&select=*`)
    }
    return json({ ok: true, events: (rows || []).map(eventPublic) })
  }

  if (pathname === '/api/events-admin/events' && method === 'POST') {
    const staffGate = await h.requireStaff(env, request, { roles: ['admin'] })
    if (staffGate.error) return staffGate.error
    const body = await readJson(request)
    const name = String(body?.name || '').trim()
    if (!name) return bad('Name required')
    const id = uid('evt')
    const slugBase = name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || id
    const row = {
      id,
      slug: `${slugBase}-${id.slice(-6)}`,
      name,
      venue: String(body?.venue || '').trim(),
      date_label: String(body?.dateLabel || '').trim(),
      blurb: String(body?.blurb || '').trim(),
      image_url: String(body?.imageUrl || '').trim(),
      status: body?.status === 'published' ? 'published' : 'draft',
      starts_at: body?.startsAt || null,
      ends_at: body?.endsAt || null
    }
    await sb(env, 'event_hubs', { method: 'POST', prefer: 'return=minimal', body: row })
    return json({ ok: true, event: eventPublic(row) })
  }

  const adminEvent = pathname.match(/^\/api\/events-admin\/events\/([^/]+)(?:\/([^/]+))?(?:\/([^/]+))?$/)
  if (adminEvent) {
    const event = await loadEvent(decodeURIComponent(adminEvent[1]))
    if (!event) return bad('Event not found', 404)
    const gate = await requireEventAdmin(event.id)
    if (gate.error) return gate.error
    const section = adminEvent[2] || ''
    const nested = adminEvent[3] ? decodeURIComponent(adminEvent[3]) : ''

    if (!section && method === 'GET') {
      const [orgs, attendees, products, sessions, zones, badges, invites, organizers] = await Promise.all([
        sb(env, `event_orgs?event_id=eq.${encodeURIComponent(event.id)}&deleted=eq.false&select=*`),
        sb(env, `event_attendees?event_id=eq.${encodeURIComponent(event.id)}&select=*`),
        sb(env, `event_products?event_id=eq.${encodeURIComponent(event.id)}&select=*&order=sort_order.asc`),
        sb(env, `event_sessions?event_id=eq.${encodeURIComponent(event.id)}&select=*&order=sort_order.asc`),
        sb(env, `event_floor_zones?event_id=eq.${encodeURIComponent(event.id)}&select=*&order=sort_order.asc`),
        sb(env, `event_badges?event_id=eq.${encodeURIComponent(event.id)}&select=*`),
        sb(env, `event_invites?event_id=eq.${encodeURIComponent(event.id)}&select=*&order=created_at.desc`),
        sb(env, `event_organizers?event_id=eq.${encodeURIComponent(event.id)}&select=*`)
      ])
      return json({
        ok: true,
        event: eventPublic(event),
        orgs: orgs || [],
        attendees: attendees || [],
        products: products || [],
        sessions: sessions || [],
        zones: zones || [],
        badges: (badges || []).map((b) => ({ ...b, url: `${APP_ORIGIN}/c/${b.slug}` })),
        invites: invites || [],
        organizers: organizers || []
      })
    }

    if (!section && method === 'PUT') {
      const body = await readJson(request)
      const patch = { updated_at: new Date().toISOString() }
      if (body.name !== undefined) patch.name = String(body.name || '').trim()
      if (body.venue !== undefined) patch.venue = String(body.venue || '').trim()
      if (body.dateLabel !== undefined) patch.date_label = String(body.dateLabel || '').trim()
      if (body.blurb !== undefined) patch.blurb = String(body.blurb || '').trim()
      if (body.imageUrl !== undefined) patch.image_url = String(body.imageUrl || '').trim()
      if (body.status !== undefined && ['draft', 'published', 'archived'].includes(body.status)) {
        patch.status = body.status
      }
      await sb(env, `event_hubs?id=eq.${encodeURIComponent(event.id)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: patch
      })
      return json({ ok: true, event: eventPublic({ ...event, ...patch }) })
    }

    if (section === 'orgs' && method === 'POST') {
      const body = await readJson(request)
      const role = ORG_ROLES.has(body?.role) ? body.role : 'exhibitor'
      const row = {
        id: uid('org'),
        event_id: event.id,
        name: String(body?.name || '').trim(),
        role,
        website: String(body?.website || '').trim(),
        logo_url: String(body?.logoUrl || '').trim(),
        about: String(body?.about || '').trim()
      }
      if (!row.name) return bad('Organization name required')
      await sb(env, 'event_orgs', { method: 'POST', prefer: 'return=minimal', body: row })
      return json({ ok: true, org: row })
    }

    if (section === 'orgs' && nested && method === 'PUT') {
      const body = await readJson(request)
      const patch = { updated_at: new Date().toISOString() }
      if (body.name !== undefined) patch.name = String(body.name || '').trim()
      if (body.website !== undefined) patch.website = String(body.website || '').trim()
      if (body.about !== undefined) patch.about = String(body.about || '').trim()
      if (body.logoUrl !== undefined) patch.logo_url = String(body.logoUrl || '').trim()
      await sb(env, `event_orgs?id=eq.${encodeURIComponent(nested)}`, {
        method: 'PATCH',
        prefer: 'return=minimal',
        body: patch
      })
      return json({ ok: true })
    }

    if (section === 'participants' && method === 'POST') {
      const body = await readJson(request)
      const result = await addEventParticipant(event, body)
      if (result.error) return result.error
      return json({ ok: true, ...result })
    }

    if (section === 'import' && method === 'POST') {
      const body = await readJson(request)
      const rows = Array.isArray(body?.rows) ? body.rows : []
      if (!rows.length) return bad('Import rows required')
      const imported = []
      for (const row of rows.slice(0, 200)) {
        const result = await addEventParticipant(event, row)
        if (result.error) continue
        imported.push(result)
      }
      await logActivity(event.id, gate.profile?.id || null, 'participant_import', String(imported.length))
      return json({ ok: true, imported: imported.length, results: imported })
    }

    if (section === 'representatives' && method === 'POST') {
      const body = await readJson(request)
      const orgId = String(body?.orgId || '').trim()
      const email = normalizeEmail(body?.email)
      if (!orgId || !email) return bad('Organization and email required')
      const emailHits = await findProfilesByEmailOrPhone(email, '')
      const rep = {
        id: uid('rep'),
        event_id: event.id,
        org_id: orgId,
        profile_id: emailHits[0]?.id || null,
        name: String(body?.name || '').trim(),
        email,
        phone: String(body?.phone || '').trim(),
        can_edit_org: body?.canEditOrg !== false,
        invite_status: 'pending'
      }
      await sb(env, 'event_org_reps', { method: 'POST', prefer: 'return=minimal', body: rep })
      const token = uid('inv')
      await sb(env, 'event_invites', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('einv'),
          event_id: event.id,
          org_rep_id: rep.id,
          email,
          phone: rep.phone,
          token,
          kind: 'representative',
          status: 'pending',
          sms_status: 'deferred'
        }
      })
      try {
        await sendInviteEmail({
          email,
          name: rep.name,
          eventName: event.name,
          token,
          existingAccount: Boolean(emailHits[0])
        })
      } catch {
        /* invite row still created */
      }
      return json({
        ok: true,
        representative: rep,
        inviteUrl: `${APP_ORIGIN}/invite/${token}`,
        sms: { sent: false, status: 'deferred' }
      })
    }

    if (section === 'organizers' && method === 'POST') {
      if (!gate.staff) return bad('Only tap-na staff can invite organizers', 403)
      const body = await readJson(request)
      const email = normalizeEmail(body?.email)
      if (!email) return bad('Email required')
      const hits = await findProfilesByEmailOrPhone(email, '')
      const token = uid('inv')
      const row = {
        id: uid('eorg'),
        event_id: event.id,
        profile_id: hits[0]?.id || null,
        email,
        name: String(body?.name || '').trim(),
        invite_token: token,
        status: hits[0] ? 'active' : 'invited'
      }
      await sb(env, 'event_organizers', { method: 'POST', prefer: 'return=minimal', body: row })
      await sb(env, 'event_invites', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: uid('einv'),
          event_id: event.id,
          email,
          token,
          kind: 'organizer',
          status: 'pending',
          sms_status: 'deferred'
        }
      })
      try {
        await sendInviteEmail({
          email,
          name: row.name,
          eventName: event.name,
          token,
          existingAccount: Boolean(hits[0])
        })
      } catch {
        /* ignore */
      }
      return json({ ok: true, organizer: row, inviteUrl: `${EVENTS_ORIGIN}/login` })
    }

    if (section === 'products' && method === 'POST') {
      const body = await readJson(request)
      const row = {
        id: uid('epr'),
        event_id: event.id,
        org_id: body?.orgId || null,
        name: String(body?.name || '').trim(),
        company: String(body?.company || '').trim(),
        category: String(body?.category || '').trim(),
        image_url: String(body?.imageUrl || '').trim()
      }
      if (!row.name) return bad('Product name required')
      await sb(env, 'event_products', { method: 'POST', prefer: 'return=minimal', body: row })
      return json({ ok: true, product: row })
    }

    if (section === 'sessions' && method === 'POST') {
      const body = await readJson(request)
      const row = {
        id: uid('ses'),
        event_id: event.id,
        title: String(body?.title || '').trim(),
        time_label: String(body?.timeLabel || '').trim(),
        venue: String(body?.venue || '').trim(),
        speaker: String(body?.speaker || '').trim()
      }
      if (!row.title) return bad('Session title required')
      await sb(env, 'event_sessions', { method: 'POST', prefer: 'return=minimal', body: row })
      return json({ ok: true, session: row })
    }

    if (section === 'zones' && method === 'POST') {
      const body = await readJson(request)
      const row = {
        id: uid('zon'),
        event_id: event.id,
        name: String(body?.name || '').trim(),
        hall: String(body?.hall || '').trim(),
        note: String(body?.note || '').trim(),
        image_url: String(body?.imageUrl || '').trim()
      }
      if (!row.name) return bad('Zone name required')
      await sb(env, 'event_floor_zones', { method: 'POST', prefer: 'return=minimal', body: row })
      return json({ ok: true, zone: row })
    }

    if (section === 'badges' && method === 'POST') {
      const attendees = await sb(
        env,
        `event_attendees?event_id=eq.${encodeURIComponent(event.id)}&profile_id=not.is.null&select=*`
      )
      const badges = []
      for (const attendee of attendees || []) {
        badges.push(await ensureBadge(event.id, attendee))
      }
      return json({
        ok: true,
        badges: badges.map((b) => ({ ...b, url: `${APP_ORIGIN}/c/${b.slug}` }))
      })
    }

    if (section === 'report' && method === 'GET') {
      const [attendees, invites, taps, connects, activity] = await Promise.all([
        sb(env, `event_attendees?event_id=eq.${encodeURIComponent(event.id)}&select=id,role,profile_status`),
        sb(env, `event_invites?event_id=eq.${encodeURIComponent(event.id)}&select=id,status,kind`),
        sb(env, `event_taps?event_id=eq.${encodeURIComponent(event.id)}&select=id`),
        sb(env, `event_connect_requests?event_id=eq.${encodeURIComponent(event.id)}&select=id,status`),
        sb(
          env,
          `event_activity?event_id=eq.${encodeURIComponent(event.id)}&select=*&order=created_at.desc&limit=200`
        )
      ])
      return json({
        ok: true,
        report: {
          attendees: (attendees || []).length,
          invites: (invites || []).length,
          invitesAccepted: (invites || []).filter((i) => i.status === 'accepted').length,
          taps: (taps || []).length,
          connectPending: (connects || []).filter((c) => c.status === 'pending').length,
          connectAccepted: (connects || []).filter((c) => c.status === 'accepted').length,
          activity: activity || []
        }
      })
    }
  }

  if (pathname === '/api/events-admin/activity' && method === 'GET') {
    const staffGate = await h.requireStaff(env, request, { roles: ['admin'] })
    if (staffGate.error) return staffGate.error
    const [eventRows, appRows] = await Promise.all([
      sb(env, 'event_activity?select=*&order=created_at.desc&limit=200'),
      sb(env, 'app_activity?select=*&order=created_at.desc&limit=200')
    ])
    return json({ ok: true, eventActivity: eventRows || [], appActivity: appRows || [] })
  }

  return bad('Not found', 404)
}
