/**
 * Lead messaging for Tap Na profiles.
 * Rooms are created when someone messages a lead who also has an account.
 * Leads with an email get a download notice. Phone-only leads get a draft SMS.
 */

const APP_DOWNLOAD_URL = 'https://play.google.com/store/apps/details?id=com.tapna.app'
const APP_WEB_URL = 'https://app.tapnam.com'

function normalizeEmail(value) {
  return String(value || '').trim().toLowerCase()
}

function escapeIlike(value) {
  return String(value || '').replace(/\\/g, '\\\\').replace(/%/g, '\\%').replace(/_/g, '\\_')
}

function noticeCopy(senderName) {
  const who = String(senderName || 'Someone').trim() || 'Someone'
  const text =
    `${who} sent you a message on Tap Na. Download the Tap Na app to read and reply. ` +
    `Android: ${APP_DOWNLOAD_URL} Web: ${APP_WEB_URL}`
  const html =
    `<p>Hi there,</p>` +
    `<p>${escapeHtml(who)} sent you a message on Tap Na.</p>` +
    `<p>Download the Tap Na app to read and reply to it.</p>` +
    `<p><a href="${APP_DOWNLOAD_URL}">Download Tap Na for Android</a></p>` +
    `<p>You can also open <a href="${APP_WEB_URL}">${APP_WEB_URL}</a>.</p>`
  return { who, text, html, subject: `${who} sent you a message on Tap Na` }
}

function escapeHtml(value) {
  return String(value || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
}

async function loadOwnedContact(sb, env, profileId, contactId) {
  const rows = await sb(
    env,
    `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profileId)}&select=*&limit=1`
  )
  return rows?.[0] || null
}

async function loadProfile(sb, env, profileId) {
  const id = String(profileId || '').trim()
  if (!id) return null
  const rows = await sb(
    env,
    `profiles?id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&limit=1`
  )
  const profile = rows?.[0]
  if (!profile || profile.disabled) return null
  return profile
}

async function resolvePeerProfile(sb, env, viewer, contact) {
  const linked = String(contact?.peer_profile_id || '').trim()
  if (linked) {
    const peer = await loadProfile(sb, env, linked)
    if (peer && peer.id !== viewer.id) return peer
  }

  const email = normalizeEmail(contact?.email)
  if (!email) return null
  const pattern = encodeURIComponent(escapeIlike(email))
  const hits = await sb(
    env,
    `profiles?or=(email.ilike.${pattern},login_email.ilike.${pattern})&deleted=eq.false&select=*&limit=5`
  )
  const matches = (hits || []).filter((row) => {
    if (!row?.id || row.id === viewer.id || row.disabled) return false
    return normalizeEmail(row.email) === email || normalizeEmail(row.login_email) === email
  })
  if (matches.length !== 1) return null
  const peer = matches[0]
  if (!String(contact.peer_profile_id || '').trim()) {
    await sb(env, `app_contacts?id=eq.${encodeURIComponent(contact.id)}&profile_id=eq.${encodeURIComponent(viewer.id)}`, {
      method: 'PATCH',
      prefer: 'return=minimal',
      body: { peer_profile_id: peer.id, updated_at: new Date().toISOString() }
    })
  }
  return peer
}

async function findRoom(sb, env, profileId, peerId) {
  const rows = await sb(
    env,
    `lead_rooms?or=(and(from_profile_id.eq.${encodeURIComponent(profileId)},to_profile_id.eq.${encodeURIComponent(peerId)}),and(from_profile_id.eq.${encodeURIComponent(peerId)},to_profile_id.eq.${encodeURIComponent(profileId)}))&status=neq.declined&select=*&limit=1`
  )
  return rows?.[0] || null
}

async function loadMessages(sb, env, roomId, viewerId) {
  const rows = await sb(
    env,
    `lead_messages?room_id=eq.${encodeURIComponent(roomId)}&select=*&order=created_at.asc`
  )
  return (rows || []).map((row) => ({
    id: row.id,
    text: row.body || '',
    fromMe: row.sender_profile_id === viewerId,
    sentAt: row.created_at
  }))
}

function serializeRoom(room, viewer, peer, messages) {
  return {
    id: room.id,
    peerProfileId: peer?.id || '',
    peerName: peer?.name || '',
    peerCompany: peer?.company || '',
    peerPhotoUrl: peer?.avatar || '',
    status: room.status || 'accepted',
    messages
  }
}

async function ensureRecipientLead(sb, env, uid, recipient, sender) {
  const existing = await sb(
    env,
    `app_contacts?profile_id=eq.${encodeURIComponent(recipient.id)}&peer_profile_id=eq.${encodeURIComponent(sender.id)}&select=id&limit=1`
  )
  if (existing?.[0]) return
  const id = uid('lead')
  const name = String(sender.name || sender.company || 'Lead').trim() || 'Lead'
  await sb(env, 'app_contacts', {
    method: 'POST',
    prefer: 'return=minimal',
    body: {
      id,
      profile_id: recipient.id,
      peer_profile_id: sender.id,
      lead_source: 'inbound_message',
      name,
      phone: String(sender.phone || '').trim(),
      email: String(sender.email || '').trim(),
      company: String(sender.company || '').trim(),
      title: String(sender.title || '').trim(),
      about: String(sender.bio || '').trim(),
      location: String(sender.address || '').trim(),
      website: String(sender.website || '').trim(),
      country: 'NA',
      photo_url: String(sender.avatar || '').trim(),
      logo_url: String(sender.logo || '').trim(),
      status: 'confirmed',
      enrichment_stage: '',
      enrichment: {},
      error: '',
      updated_at: new Date().toISOString()
    }
  })
}

function leadEmail(contact, peer) {
  return String(contact?.email || peer?.email || peer?.login_email || '').trim()
}

function leadPhone(contact, peer) {
  return String(contact?.phone || peer?.phone || '').trim()
}

async function recordNotice(h, env, row) {
  await h.sb(env, 'lead_message_notices', {
    method: 'POST',
    prefer: 'return=minimal',
    body: row
  })
}

async function notifyLeadAboutMessage(h, env, { sender, contact, peer, roomId = '', messageText = '' }) {
  const email = leadEmail(contact, peer)
  const phone = leadPhone(contact, peer)
  const copy = noticeCopy(sender?.name)
  const base = {
    from_profile_id: sender.id,
    contact_id: String(contact?.id || ''),
    room_id: roomId,
    body: copy.text,
    message_body: String(messageText || '').trim().slice(0, 2000)
  }

  if (email) {
    const notice = {
      id: h.uid('lnt'),
      ...base,
      channel: 'email',
      destination: email,
      status: 'failed',
      detail: ''
    }
    try {
      if (!h.sendCloudflareEmail) throw new Error('Email is not configured')
      const result = await h.sendCloudflareEmail(env, {
        to: email,
        silentSkip: true,
        subject: copy.subject,
        html: copy.html,
        text: copy.text
      })
      notice.status = result?.skipped ? 'skipped' : 'sent'
      notice.detail = result?.skipped ? String(result.reason || 'skipped') : ''
    } catch (err) {
      notice.status = 'failed'
      notice.detail = String(err?.message || 'Email failed').slice(0, 300)
    }
    await recordNotice(h, env, notice)
    return {
      channel: 'email',
      status: notice.status,
      destination: email
    }
  }

  if (phone) {
    const notice = {
      id: h.uid('lnt'),
      ...base,
      channel: 'sms',
      destination: phone,
      status: 'draft',
      detail: 'SMS is still in draft mode'
    }
    await recordNotice(h, env, notice)
    return {
      channel: 'sms',
      status: 'draft',
      destination: phone
    }
  }

  return { channel: '', status: 'skipped', destination: '' }
}

export async function handleLeadChatApi(request, env, url, h) {
  const { pathname } = url
  const method = request.method
  const contactChat = pathname.match(/^\/api\/app\/contacts\/([^/]+)\/chat$/)
  const contactNotice = pathname.match(/^\/api\/app\/contacts\/([^/]+)\/message-notice$/)
  const roomMatch = pathname.match(/^\/api\/app\/lead-rooms\/([^/]+)(?:\/(messages))?$/)
  if (!contactChat && !contactNotice && !roomMatch) return null

  const profile = await h.getSessionProfile(env, request)
  if (!profile) return h.bad('Unauthorized', 401)

  if (contactChat && method === 'POST') {
    const contactId = decodeURIComponent(contactChat[1])
    const contact = await loadOwnedContact(h.sb, env, profile.id, contactId)
    if (!contact) return h.bad('Lead not found', 404)
    const peer = await resolvePeerProfile(h.sb, env, profile, contact)
    if (!peer) return h.bad('This lead is not on Tap Na yet', 409)

    let room = await findRoom(h.sb, env, profile.id, peer.id)
    if (!room) {
      room = {
        id: h.uid('lrm'),
        from_profile_id: profile.id,
        to_profile_id: peer.id,
        status: 'accepted'
      }
      await h.sb(env, 'lead_rooms', { method: 'POST', prefer: 'return=minimal', body: room })
    }
    await ensureRecipientLead(h.sb, env, h.uid, peer, profile)
    const messages = await loadMessages(h.sb, env, room.id, profile.id)
    return h.json({ ok: true, room: serializeRoom(room, profile, peer, messages) })
  }

  if (contactNotice && method === 'POST') {
    const contactId = decodeURIComponent(contactNotice[1])
    const contact = await loadOwnedContact(h.sb, env, profile.id, contactId)
    if (!contact) return h.bad('Lead not found', 404)
    const body = await h.readJson(request)
    const text = String(body?.text || '').trim()
    if (!text) return h.bad('Message required')
    if (text.length > 2000) return h.bad('Message is too long')
    if (!leadEmail(contact, null) && !leadPhone(contact, null)) {
      return h.bad('Add an email or phone number to message this lead')
    }
    const notice = await notifyLeadAboutMessage(h, env, {
      sender: profile,
      contact,
      peer: null,
      messageText: text
    })
    return h.json({ ok: true, notice })
  }

  if (roomMatch && method === 'GET' && !roomMatch[2]) {
    const roomId = decodeURIComponent(roomMatch[1])
    const rooms = await h.sb(env, `lead_rooms?id=eq.${encodeURIComponent(roomId)}&select=*&limit=1`)
    const room = rooms?.[0]
    if (!room) return h.bad('Conversation not found', 404)
    if (room.from_profile_id !== profile.id && room.to_profile_id !== profile.id) {
      return h.bad('Forbidden', 403)
    }
    const peerId = room.from_profile_id === profile.id ? room.to_profile_id : room.from_profile_id
    const peer = await loadProfile(h.sb, env, peerId)
    const messages = await loadMessages(h.sb, env, room.id, profile.id)
    return h.json({ ok: true, room: serializeRoom(room, profile, peer, messages) })
  }

  if (roomMatch && method === 'POST' && roomMatch[2] === 'messages') {
    const roomId = decodeURIComponent(roomMatch[1])
    const rooms = await h.sb(env, `lead_rooms?id=eq.${encodeURIComponent(roomId)}&select=*&limit=1`)
    const room = rooms?.[0]
    if (!room) return h.bad('Conversation not found', 404)
    if (room.from_profile_id !== profile.id && room.to_profile_id !== profile.id) {
      return h.bad('Forbidden', 403)
    }
    if (room.status !== 'accepted') return h.bad('This conversation is closed', 403)
    const body = await h.readJson(request)
    const text = String(body?.text || '').trim()
    if (!text) return h.bad('Message required')
    if (text.length > 2000) return h.bad('Message is too long')

    const msg = {
      id: h.uid('lmsg'),
      room_id: room.id,
      sender_profile_id: profile.id,
      body: text
    }
    await h.sb(env, 'lead_messages', { method: 'POST', prefer: 'return=minimal', body: msg })
    await h.sb(env, `lead_rooms?id=eq.${encodeURIComponent(room.id)}`, {
      method: 'PATCH',
      prefer: 'return=minimal',
      body: { updated_at: new Date().toISOString() }
    })

    const peerId = room.from_profile_id === profile.id ? room.to_profile_id : room.from_profile_id
    const peer = await loadProfile(h.sb, env, peerId)
    if (peer) await ensureRecipientLead(h.sb, env, h.uid, peer, profile)

    return h.json({
      ok: true,
      message: { id: msg.id, text, fromMe: true, sentAt: new Date().toISOString() },
      notice: { channel: '', status: 'skipped', destination: '' }
    })
  }

  return h.bad('Method not allowed', 405)
}
