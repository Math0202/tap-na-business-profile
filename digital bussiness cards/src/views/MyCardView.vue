<script setup>
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import PageBanner from '../components/PageBanner.vue'
import LinkRow from '../components/LinkRow.vue'
import SecurityMarquee from '../components/SecurityMarquee.vue'
import ShareQrModal from '../components/ShareQrModal.vue'
import BookMeetingPopup from '../components/BookMeetingPopup.vue'
import ConnectPopup from '../components/ConnectPopup.vue'
import {
  loadPublicProfile,
  loadProfile,
  loadViewedProfile,
  clearViewedProfile,
  avatarUrl,
  bannerUrl,
  displayName,
  isProfileDeleted,
  isProfileDisabled,
  resolveSocialUrl,
  mapsSearchUrl,
  isLoggedIn,
  saveProfile,
  sessionPatchFromApiProfile,
  isBdoProfile
} from '../lib/profileStore'
import { downloadVcard, profileShareUrl, youtubeEmbedUrl, vcardPhotoLine } from '../lib/shareHelpers'
import { ownerReachPhone } from '../lib/connectShare'
import { preferredShareSlug, listCardsForAccount, cardImageSrc, kindLabel, personalTypeLabel } from '../lib/cardLinkStore'
import { trackVisit, trackShare, trackClick, LOCAL_ID } from '../lib/adminStore'
import { apiLogCardEvent, apiPublicCatalog, apiGetMe, ensureApiSession } from '../lib/api'
import { personalPagePath } from '../lib/profilePaths'
import { insuranceEnabled } from '../lib/insurance'
import { prepareProfileAppInstall, promptProfileAppInstall, canInstallProfileApp, isAndroidDevice } from '../lib/profileAppInstall'
import { CARD_ID_HINT_SHORT, CARD_ID_LABEL } from '../lib/cardLabels'

const route = useRoute()
const router = useRouter()

const profile = ref(loadPublicProfile())
const sharedCatalogItems = ref(null)
const shareOpen = ref(false)
const videoOpen = ref(false)
const bookOpen = ref(false)
const connectOpen = ref(false)
const saveProfileOpen = ref(false)
const saveProfileHint = ref('')
const installingProfile = ref(false)
const savingContact = ref(false)
const saveContactOpen = ref(false)
const saveContactHint = ref('')
const askShareOpen = ref(false)
const shareModal = ref(null)
const videoEl = ref(null)
const embedSrc = ref('')
const useEmbed = ref(false)
const visitSessionKey = ref(
  `vs_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 10)}`
)
const visitStartedAt = ref(Date.now())
let dwellSent = false

const deleted = computed(() => isProfileDeleted(profile.value))
const disabled = computed(() => isProfileDisabled(profile.value))
const name = computed(() => displayName(profile.value))
const bannerSrc = computed(() => bannerUrl(profile.value))
const showBooking = computed(
  () => !deleted.value && !disabled.value && profile.value.showBooking !== false
)
const bookingProfileId = computed(() =>
  String(profile.value.remoteProfileId || profile.value.id || '').trim()
)
const ownerPhone = computed(() => ownerReachPhone(profile.value))
const showConnect = computed(
  () =>
    !deleted.value &&
    !disabled.value &&
    profile.value.cardType !== 'table' &&
    !!ownerPhone.value
)
const catalogItems = computed(() => {
  const list = Array.isArray(sharedCatalogItems.value)
    ? sharedCatalogItems.value
    : Array.isArray(profile.value.catalogItems)
      ? profile.value.catalogItems
      : []
  return list.filter((item) => item && item.active !== false && String(item.name || '').trim())
})
const offerPreviewItems = computed(() => catalogItems.value.slice(0, 2))
function formatCatalogPrice(price) {
  if (price === null || price === undefined || price === '') return ''
  return 'N$ ' + Number(price).toLocaleString(undefined, {
    minimumFractionDigits: 0,
    maximumFractionDigits: 2
  })
}
function catalogDetail(item) {
  const price = formatCatalogPrice(item.price)
  const desc = String(item.description || '').trim()
  if (price && desc) return price + ' · ' + desc
  return price || desc
}
const title = computed(() => {
  if (deleted.value) return 'Create your profile'
  return String(profile.value.title || '').trim()
})
const company = computed(() => (deleted.value ? '' : String(profile.value.company || '').trim()))
const avatar = computed(() => avatarUrl(profile.value))
const actionsBlocked = computed(() => disabled.value || deleted.value)
const isVisitor = computed(() => {
  if (actionsBlocked.value) return false
  if (!isLoggedIn()) return true
  const mine = loadProfile()
  const viewedId = String(profile.value.remoteProfileId || profile.value.id || '').trim()
  const myId = String(mine.remoteProfileId || mine.id || '').trim()
  return !viewedId || !myId || viewedId !== myId
})
const hasVideo = computed(
  () => !deleted.value && !disabled.value && !!(profile.value.video && String(profile.value.video).trim())
)

function filledHref(value, network) {
  if (deleted.value || !String(value || '').trim()) return ''
  return linkHref(value, network)
}

const shareCopy = computed(() => {
  if (deleted.value) return 'Create a profile first, then share your QR code.'
  if (disabled.value) return 'This card is disabled. Enable it in Profile to share again.'
  const first = (profile.value.name || '').split(' ')[0] || 'this'
  return `Scan to save ${first}'s contact (includes profile link).`
})

const shareSlug = computed(() => {
  const p = profile.value
  return (
    p.shareSlug ||
    preferredShareSlug(p.remoteProfileId || p.id || LOCAL_ID, { cardType: p.cardType }) ||
    preferredShareSlug(LOCAL_ID, { cardType: p.cardType })
  )
})

const shareUrl = computed(() =>
  profileShareUrl(shareSlug.value, undefined, { cardType: profile.value.cardType || 'personal' })
)
const catalogPath = computed(() => personalPagePath(shareSlug.value, 'catalog'))
const insurancePath = computed(() => personalPagePath(shareSlug.value, 'insurance'))
const showInsurance = computed(
  () =>
    !deleted.value &&
    !disabled.value &&
    !!shareSlug.value &&
    insuranceEnabled({ ...profile.value, shareSlug: shareSlug.value })
)

const ownLinkedCards = computed(() => {
  if (!isLoggedIn()) return []
  return listCardsForAccount(profile.value)
})
const ownCardPreview = computed(() => {
  if (!isLoggedIn()) return null
  const card = ownLinkedCards.value[0]
  if (card) {
    return {
      src: cardImageSrc(card),
      label:
        card.kind === 'personal' && card.personalType
          ? `${kindLabel(card.kind)} · ${personalTypeLabel(card.personalType)}`
          : kindLabel(card.kind),
      serial: card.serial || ''
    }
  }
  const kind = profile.value.cardType === 'table' ? 'table' : 'personal'
  const personalType = kind === 'personal' ? profile.value.personalType || 'business' : ''
  return {
    src: cardImageSrc({ kind, personalType }),
    label:
      kind === 'personal' && personalType
        ? `${kindLabel(kind)} · ${personalTypeLabel(personalType)}`
        : kind === 'table'
          ? 'Table card'
          : 'Personal card',
    serial: shareSlug.value || ''
  }
})

const shareText = computed(() => {
  const n = profile.value.name || 'this digital business card'
  return `Check out ${n}'s digital business card:`
})

function contactDetail(kind, value) {
  const raw = String(value || '').trim()
  if (!raw) return ''
  if (kind === 'phone' || kind === 'email') return raw
  if (kind === 'whatsapp') {
    if (/wa\.me\//i.test(raw)) return raw.replace(/^https?:\/\//i, '').split(/[?#]/)[0]
    const digits = raw.replace(/[^\d]/g, '')
    return digits ? 'wa.me/' + digits : raw
  }
  if (kind === 'instagram' || kind === 'tiktok' || kind === 'x' || kind === 'facebook') {
    let handle = raw.replace(/^https?:\/\/(www\.)?/i, '')
    handle = handle.replace(/^(instagram\.com|tiktok\.com|x\.com|twitter\.com|facebook\.com|fb\.com)\//i, '')
    handle = handle.split(/[/?#]/)[0].replace(/^@/, '')
    return handle ? '@' + handle : raw
  }
  if (kind === 'website' || kind === 'linkedin' || kind === 'youtube') {
    return raw.replace(/^https?:\/\//i, '').replace(/\/$/, '')
  }
  return raw
}

function linkHref(value, network) {
  if (disabled.value || !value) return ''
  if (network === 'phone') return 'tel:' + value
  if (network === 'email') return 'mailto:' + value
  return resolveSocialUrl(network, value)
}

function refresh() {
  const mine = loadProfile()
  const myId = String(mine.remoteProfileId || mine.id || '').trim()
  const viewed = loadViewedProfile()
  const viewedId = String(viewed?.remoteProfileId || viewed?.id || '').trim()

  // /me or logged-in owner viewing their own card always shows the latest local profile
  if (route.path === '/me' && isLoggedIn()) {
    clearViewedProfile()
    profile.value = mine
  } else if (isLoggedIn() && (!viewed || !viewedId || (myId && viewedId === myId))) {
    profile.value = mine
  } else {
    profile.value = loadPublicProfile()
  }
  document.title = deleted.value
    ? 'Digital Business Card'
    : (profile.value.name + ' - Digital Business Card')
  const brand = profile.value.brandTheme
  if (brand?.accent) {
    document.documentElement.style.setProperty('--brand-accent', brand.accent)
    document.documentElement.style.setProperty(
      '--brand-on-accent',
      brand.onAccent || '#111111'
    )
  }
  loadSharedCatalogPreview()
  syncVisitorAppInstall()
}

async function hydrateOwnProfileFromApi() {
  if (!isLoggedIn()) return
  const mine = loadProfile()
  const myId = String(mine.remoteProfileId || mine.id || '').trim()
  const viewed = loadViewedProfile()
  const viewedId = String(viewed?.remoteProfileId || viewed?.id || '').trim()
  const viewingOwn =
    route.path === '/me' ||
    !viewed ||
    !viewedId ||
    (myId && viewedId === myId)
  if (!viewingOwn) return
  try {
    await ensureApiSession()
    const me = await apiGetMe()
    if (me.ok && me.data?.profile) {
      saveProfile(sessionPatchFromApiProfile(me.data.profile))
      profile.value = loadProfile()
    }
  } catch {
    /* keep local profile */
  }
}

function syncVisitorAppInstall() {
  if (!isVisitor.value || !shareSlug.value) return
  prepareProfileAppInstall({
    slug: shareSlug.value,
    avatar: avatar.value,
    name: name.value,
    company: profile.value.company || ''
  }).catch(() => {})
}

async function loadSharedCatalogPreview() {
  sharedCatalogItems.value = null
  const id = String(profile.value.remoteProfileId || profile.value.id || '').trim()
  if (!id) return
  try {
    const res = await apiPublicCatalog(id)
    if (res.ok && Array.isArray(res.data?.catalogItems)) {
      sharedCatalogItems.value = res.data.catalogItems
    }
  } catch {
    /* keep local catalogItems */
  }
}

function openShare() {
  if (actionsBlocked.value) {
    router.push(isLoggedIn() ? '/profile' : { path: '/login', query: { next: '/profile' } })
    return
  }
  trackClick(LOCAL_ID, 'share_open', 'Share / QR button')
  logRemote('share:open')
  shareOpen.value = true
}

async function saveProfileApp() {
  if (actionsBlocked.value || !shareSlug.value || installingProfile.value) return
  trackClick(LOCAL_ID, 'save_profile_app', 'Save profile')
  logRemote('click:save_profile_app')
  installingProfile.value = true
  try {
    // Prefer immediate native prompt when Chrome already offered install (keeps user gesture).
    if (!canInstallProfileApp()) {
      await prepareProfileAppInstall({
        slug: shareSlug.value,
        avatar: avatar.value,
        name: name.value,
        company: profile.value.company || ''
      }).catch(() => {})
    }

    const res = await promptProfileAppInstall({
      timeoutMs: isAndroidDevice() ? 4000 : 1500
    })
    if (!res.ok) {
      saveProfileHint.value = res.error || 'Could not prepare install.'
      saveProfileOpen.value = true
      return
    }
    // Native Android/Chrome Install dialog handled the action — no custom copy.
    if (res.method === 'install' || res.method === 'unavailable') return
    if (res.isIos) {
      saveProfileHint.value =
        'Tap Share in Safari, then choose “Add to Home Screen”. This profile’s photo will be the app icon.'
      saveProfileOpen.value = true
    }
  } finally {
    installingProfile.value = false
  }
}

async function saveContact() {
  if (deleted.value || disabled.value || !profile.value.name) {
    router.push('/profile')
    return
  }
  if (savingContact.value) return
  trackClick(LOCAL_ID, 'save_contact', 'Save contact')
  logRemote('click:save_contact')
  savingContact.value = true
  try {
    const parts = profile.value.name.trim().split(/\s+/)
    const first = parts[0] || ''
    const last = parts.slice(1).join(' ') || ''
    const photo = await vcardPhotoLine(profile.value.avatar)
    const websiteRaw = String(profile.value.website || '').trim()
    const contactUrl = websiteRaw
      ? resolveSocialUrl('website', websiteRaw)
      : shareUrl.value
    const bioText = String(profile.value.bio || '').trim()
    const noteLine = bioText
      ? 'NOTE:' + bioText.replace(/\\/g, '\\\\').replace(/;/g, '\\;').replace(/,/g, '\\,').replace(/\r?\n/g, '\\n')
      : 'NOTE:Digital business card'
    downloadVcard(profile.value.name.replace(/\s+/g, '_') + '.vcf', [
      'BEGIN:VCARD',
      'VERSION:3.0',
      'FN:' + profile.value.name,
      'N:' + last + ';' + first + ';;;',
      'TITLE:' + (profile.value.title || ''),
      'ORG:' + (profile.value.company || ''),
      profile.value.phone ? 'TEL;TYPE=CELL:' + profile.value.phone : '',
      profile.value.workCell ? 'TEL;TYPE=WORK:' + profile.value.workCell : '',
      profile.value.email ? 'EMAIL:' + profile.value.email : '',
      profile.value.address
        ? 'ADR;TYPE=WORK:;;' + profile.value.address.replace(/,/g, '\\,') + ';;;;'
        : '',
      contactUrl ? 'URL:' + contactUrl : '',
      photo,
      noteLine,
      'END:VCARD'
    ])
    saveContactHint.value = isAndroidDevice()
      ? 'Contact file ready. Open it and tap Save to add this person to your contacts.'
      : 'Contact file downloaded. Open the file to add this person to your contacts.'
    saveContactOpen.value = true
  } catch (err) {
    logRemote('friction:save_contact', { reason: String(err?.message || err || 'failed') })
    saveContactHint.value = 'Could not prepare the contact file. Please try again.'
    saveContactOpen.value = true
  } finally {
    savingContact.value = false
  }
}

function closeSaveContact() {
  saveContactOpen.value = false
  if (showConnect.value) askShareOpen.value = true
}

function acceptShareDetails() {
  askShareOpen.value = false
  openConnect()
}

function declineShareDetails() {
  askShareOpen.value = false
}

function openVideo() {
  if (!profile.value.video || disabled.value || deleted.value) return
  trackClick(LOCAL_ID, 'play_video', 'Play video')
  logRemote('click:play_video')
  const src = String(profile.value.video).trim()
  const yt = youtubeEmbedUrl(src)
  if (yt) {
    useEmbed.value = true
    embedSrc.value = yt
  } else {
    useEmbed.value = false
    embedSrc.value = ''
    if (videoEl.value) {
      videoEl.value.src = src
    }
  }
  videoOpen.value = true
}


function eventVia() {
  try {
    const via = String(route.query.via || '').toLowerCase()
    if (via === 'qr' || via === 'nfc') return via
  } catch {}
  return ''
}

function logRemote(action, extra = {}) {
  const slug = shareSlug.value
  if (!slug) return
  apiLogCardEvent(slug, action, eventVia(), {
    sessionKey: visitSessionKey.value,
    ...extra
  }).catch?.(() => {})
}

function onLinkTrack(key, label) {
  trackClick(LOCAL_ID, key, label)
  logRemote('click:' + (key || 'link'))
}

function onCatalogClick() {
  trackClick(LOCAL_ID, 'catalog', 'Catalog')
  logRemote('click:catalog')
}

function openBooking() {
  if (actionsBlocked.value) return
  trackClick(LOCAL_ID, 'book_meeting', 'Book a meeting')
  logRemote('click:book_meeting')
  bookOpen.value = true
}

function openConnect() {
  if (actionsBlocked.value) return
  trackClick(LOCAL_ID, 'connect', 'Connect')
  logRemote('click:connect')
  connectOpen.value = true
}

function onShareChannel(channel) {
  trackShare(LOCAL_ID, channel)
  logRemote('share:' + (channel || 'unknown'))
}

function onCopyLink() {
  trackShare(LOCAL_ID, 'copy link')
  trackClick(LOCAL_ID, 'copy_link', 'Copy link')
  logRemote('click:copy_link')
}

function onQrDownload() {
  trackClick(LOCAL_ID, 'download_qr', 'Download QR')
  logRemote('click:download_qr')
}

function closeVideo() {
  videoOpen.value = false
  embedSrc.value = ''
  if (videoEl.value) {
    videoEl.value.pause()
    videoEl.value.removeAttribute('src')
    videoEl.value.load()
  }
}

function onKeydown(e) {
  if (e.key === 'Escape') {
    shareOpen.value = false
    bookOpen.value = false
    closeVideo()
  }
}

function flushDwell() {
  if (dwellSent || deleted.value || disabled.value || !shareSlug.value) return
  const ms = Math.max(0, Date.now() - visitStartedAt.value)
  if (ms < 250) return
  dwellSent = true
  logRemote('dwell', { dwellMs: ms })
}

function onVisibilityChange() {
  if (document.visibilityState === 'hidden') flushDwell()
}

onMounted(() => {
  refresh()
  hydrateOwnProfileFromApi()
  visitStartedAt.value = Date.now()
  dwellSent = false
  if (!deleted.value && !disabled.value) trackVisit(LOCAL_ID)
  window.openShareProfile = openShare
  document.addEventListener('keydown', onKeydown)
  document.addEventListener('visibilitychange', onVisibilityChange)
  window.addEventListener('pagehide', flushDwell)
  window.addEventListener('focus', refresh)
  window.addEventListener('pageshow', refresh)
  if (route.hash === '#share') openShare()
})

onUnmounted(() => {
  flushDwell()
  if (window.openShareProfile === openShare) {
    delete window.openShareProfile
  }
  document.removeEventListener('keydown', onKeydown)
  document.removeEventListener('visibilitychange', onVisibilityChange)
  window.removeEventListener('pagehide', flushDwell)
  window.removeEventListener('focus', refresh)
  window.removeEventListener('pageshow', refresh)
})

watch(() => route.hash, (hash) => {
  if (hash === '#share') openShare()
})

watch(() => route.path, () => {
  refresh()
})
</script>

<template>
  <div
    class="min-h-screen flex flex-col items-center overflow-x-hidden"
    :class="{ 'bdo-font': isBdoProfile(profile) }"
  >
    <PageBanner :src="bannerSrc" />
    <main class="w-full max-w-md min-h-screen flex flex-col relative z-10 pb-32">
      <section class="relative w-full">
        <div class="w-full h-[160px]" aria-hidden="true" />
        <div class="absolute top-4 left-4 right-4 flex justify-end items-start z-20">
          <button
            v-show="hasVideo"
            type="button"
            aria-label="Play profile video"
            class="p-2 rounded-full bg-black/20"
            @click="openVideo"
          >
            <span class="material-symbols-outlined">play_circle</span>
          </button>
        </div>
        <div class="px-6 -mt-10 relative">
          <div class="flex items-end gap-4">
            <div class="profile-avatar w-36 h-36 rounded-full overflow-hidden shadow-xl shrink-0 border-[3px]">
              <img :src="avatar" alt="Portrait" class="w-full h-full object-cover" />
            </div>
            <div class="pb-2 flex-1 min-w-0">
              <h1 class="text-xl font-bold tracking-tight whitespace-nowrap overflow-hidden text-ellipsis" :title="name">
                {{ name }}
              </h1>
              <p
                v-if="title"
                class="text-gray-400 text-sm font-medium mt-0.5 whitespace-nowrap overflow-hidden text-ellipsis"
                :title="title"
              >
                {{ title }}
              </p>
              <p
                v-if="company"
                class="text-gray-500 text-sm mt-0.5 whitespace-nowrap overflow-hidden text-ellipsis"
                :title="company"
              >
                {{ company }}
              </p>
              <div class="mt-2 flex items-center gap-2 flex-wrap">
                <button
                  v-if="!isVisitor"
                  type="button"
                  aria-label="Share profile"
                  class="w-9 h-9 rounded-full bg-zinc-800 hover:bg-zinc-700 flex items-center justify-center transition-colors border border-zinc-700"
                  :class="{ 'opacity-40 pointer-events-none': actionsBlocked }"
                  :disabled="actionsBlocked"
                  @click="openShare"
                >
                  <span class="material-symbols-outlined text-[18px]">ios_share</span>
                </button>
                <RouterLink
                  v-if="isLoggedIn()"
                  to="/profile"
                  class="inline-flex items-center gap-1 h-9 px-3 rounded-full bg-zinc-800 hover:bg-zinc-700 text-xs font-semibold border border-zinc-700 no-underline text-white"
                >
                  <span class="material-symbols-outlined text-[16px]">edit</span>
                  Edit profile
                </RouterLink>
              </div>
            </div>
          </div>
        </div>
      </section>

      <div class="page-sheet flex-1 mt-6">
        <div
          v-if="ownCardPreview"
          class="mx-6 mb-4 rounded-2xl border border-[var(--border)] bg-zinc-900/40 p-4 space-y-3"
        >
          <div class="flex items-start justify-between gap-3">
            <div class="min-w-0">
              <p class="text-sm font-semibold">Your NFC card</p>
              <p class="text-xs text-gray-400 mt-0.5">{{ ownCardPreview.label }}</p>
              <p v-if="ownCardPreview.serial" class="mt-2">
                <span class="text-[10px] uppercase tracking-wide text-gray-500">{{ CARD_ID_LABEL }}</span>
                <span class="block text-[11px] font-mono text-gray-400 mt-0.5">{{ ownCardPreview.serial }}</span>
                <span class="block text-[10px] text-gray-500 mt-1">{{ CARD_ID_HINT_SHORT }}</span>
              </p>
            </div>
          </div>
          <div class="flex justify-center">
            <img
              :src="ownCardPreview.src"
              :alt="ownCardPreview.label"
              class="max-h-40 w-auto object-contain drop-shadow-lg"
            >
          </div>
        </div>

        <div
          v-if="disabled"
          class="mx-6 mb-4 rounded-2xl border border-amber-500/30 bg-amber-500/10 px-4 py-3"
        >
          <div class="flex items-start gap-3">
            <span class="material-symbols-outlined text-amber-400 text-[22px]">pause_circle</span>
            <div class="min-w-0">
              <p class="text-amber-300 text-sm font-semibold">Card disabled</p>
              <p class="text-amber-200/70 text-xs mt-0.5">Your public card is hidden. Enable it again in Profile settings.</p>
              <RouterLink to="/profile" class="inline-block mt-2 text-xs font-semibold text-amber-300 underline underline-offset-2">
                Manage card status
              </RouterLink>
            </div>
          </div>
        </div>

        <!-- About / Bio card -->
        <div
          v-if="profile.bio"
          class="mx-6 mb-4 card-item-bg rounded-2xl p-4 border border-[var(--border)]"
        >
          <div class="flex items-center gap-2 mb-2 text-gray-400">
            <span class="material-symbols-outlined text-[18px]">format_quote</span>
            <span class="text-xs font-semibold uppercase tracking-wider">About</span>
          </div>
          <p class="text-sm text-gray-200 leading-relaxed whitespace-pre-line">
            {{ profile.bio }}
          </p>
        </div>

        <section
          class="px-6 space-y-3"
          :class="{ 'opacity-40 pointer-events-none': disabled }"
        >
          <LinkRow
            v-if="filledHref(profile.phone, 'phone')"
            icon="phone"
            label="Number"
            track-key="phone"
            :detail="contactDetail('phone', profile.phone)"
            :href="filledHref(profile.phone, 'phone')"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.workCell, 'phone')"
            icon="smartphone"
            label="Work cell"
            track-key="work_cell"
            :detail="contactDetail('phone', profile.workCell)"
            :href="filledHref(profile.workCell, 'phone')"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.email, 'email')"
            icon="email"
            label="Email"
            track-key="email"
            :detail="contactDetail('email', profile.email)"
            :href="filledHref(profile.email, 'email')"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.whatsapp, 'whatsapp')"
            icon="whatsapp"
            label="WhatsApp"
            track-key="whatsapp"
            :detail="contactDetail('whatsapp', profile.whatsapp)"
            :href="filledHref(profile.whatsapp, 'whatsapp')"
            :external="true"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.linkedin, 'linkedin')"
            icon="linkedin"
            label="LinkedIn"
            track-key="linkedin"
            :detail="contactDetail('linkedin', profile.linkedin)"
            :href="filledHref(profile.linkedin, 'linkedin')"
            :external="true"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.youtube, 'youtube')"
            icon="youtube"
            label="YouTube"
            track-key="youtube"
            :detail="contactDetail('youtube', profile.youtube)"
            :href="filledHref(profile.youtube, 'youtube')"
            :external="true"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.facebook, 'facebook')"
            icon="facebook"
            label="Facebook"
            track-key="facebook"
            :detail="contactDetail('facebook', profile.facebook)"
            :href="filledHref(profile.facebook, 'facebook')"
            :external="true"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.x, 'x')"
            icon="x"
            label="X"
            track-key="x"
            :detail="contactDetail('x', profile.x)"
            :href="filledHref(profile.x, 'x')"
            :external="true"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.instagram, 'instagram')"
            icon="instagram"
            label="Instagram"
            track-key="instagram"
            :detail="contactDetail('instagram', profile.instagram)"
            :href="filledHref(profile.instagram, 'instagram')"
            :external="true"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.tiktok, 'tiktok')"
            icon="tiktok"
            label="TikTok"
            track-key="tiktok"
            :detail="contactDetail('tiktok', profile.tiktok)"
            :href="filledHref(profile.tiktok, 'tiktok')"
            :external="true"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="filledHref(profile.website, 'website')"
            icon="website"
            label="Website"
            track-key="website"
            :detail="contactDetail('website', profile.website)"
            :href="filledHref(profile.website, 'website')"
            :external="true"
            @track="onLinkTrack"
          />
          <LinkRow
            v-if="String(profile.address || '').trim() && !deleted"
            icon="location"
            label="Location"
            track-key="location"
            :detail="String(profile.address).trim()"
            :href="mapsSearchUrl(profile.address)"
            :external="true"
            @track="onLinkTrack"
          />
        </section>

        <section
          v-if="offerPreviewItems.length"
          class="px-6 mt-6 space-y-3"
          :class="{ 'opacity-40 pointer-events-none': disabled }"
        >
          <div class="flex items-center justify-between px-1">
            <p class="text-[10px] uppercase tracking-wide text-gray-500">Offers</p>
            <RouterLink
              :to="catalogPath"
              class="text-[11px] text-emerald-400 no-underline"
              @click="onCatalogClick"
            >View catalog</RouterLink>
          </div>
          <RouterLink
            v-for="item in offerPreviewItems"
            :key="item.id"
            :to="{ path: catalogPath, query: { item: item.id } }"
            class="card-item-bg rounded-2xl flex items-center p-4 no-underline text-inherit"
            @click="onCatalogClick"
          >
            <div class="w-12 h-12 rounded-full bg-white overflow-hidden flex items-center justify-center text-black mr-4 shadow-lg shrink-0">
              <img
                v-if="item.images?.[0]"
                :src="item.images[0]"
                :alt="item.name"
                class="w-full h-full object-cover"
              >
              <span v-else class="material-symbols-outlined text-[24px]">inventory_2</span>
            </div>
            <div class="min-w-0 flex-1 text-left">
              <template v-if="catalogDetail(item)">
                <p class="text-[10px] uppercase tracking-wide text-gray-500 leading-none mb-1">{{ item.name }}</p>
                <p class="link-row-detail text-gray-200 font-medium text-sm truncate">{{ catalogDetail(item) }}</p>
              </template>
              <span v-else class="link-row-detail text-gray-300 font-medium text-sm">{{ item.name }}</span>
            </div>
            <span class="material-symbols-outlined text-gray-500 text-[22px] shrink-0 ml-2">chevron_right</span>
          </RouterLink>
        </section>

        <div class="px-6 mt-8 mb-4 space-y-3">
          <button
            type="button"
            class="w-full py-4 rounded-full bg-white text-black font-bold text-lg hover:bg-gray-200 transition-all flex items-center justify-center gap-2"
            :class="{ 'opacity-40 pointer-events-none': actionsBlocked || savingContact }"
            :disabled="actionsBlocked || savingContact"
            @click="saveContact"
          >
            <span
              class="material-symbols-outlined"
              :class="{ 'animate-spin': savingContact }"
            >{{ savingContact ? 'progress_activity' : 'person_add' }}</span>
            {{ savingContact ? 'Preparing contact…' : 'Save Contact' }}
          </button>
          <button
            v-if="showBooking"
            type="button"
            class="w-full py-4 rounded-full font-bold text-lg transition-all flex items-center justify-center gap-2 border border-zinc-700"
            :class="{ 'opacity-40 pointer-events-none': actionsBlocked }"
            :style="{
              backgroundColor: 'var(--brand-accent, #27272a)',
              color: 'var(--brand-on-accent, #fff)'
            }"
            :disabled="actionsBlocked"
            @click="openBooking"
          >
            <span class="material-symbols-outlined">event</span>
            Book a meeting
          </button>
          <button
            v-if="showConnect"
            type="button"
            class="w-full py-4 rounded-full bg-zinc-800 text-white font-bold text-lg hover:bg-zinc-700 transition-all flex items-center justify-center gap-2 border border-zinc-700"
            :class="{ 'opacity-40 pointer-events-none': actionsBlocked }"
            :disabled="actionsBlocked"
            @click="openConnect"
          >
            <span class="material-symbols-outlined">handshake</span>
            Connect
          </button>
          <RouterLink
            v-if="showInsurance"
            :to="insurancePath"
            class="w-full py-4 rounded-full bg-[#c8102e] text-white font-bold text-lg hover:bg-[#a50d26] transition-all flex items-center justify-center no-underline"
            :class="{ 'opacity-40 pointer-events-none': actionsBlocked }"
            aria-label="Momentum Short-Term Insurance"
            @click="onLinkTrack('insurance', 'Momentum Short-Term Insurance')"
          >
            <img
              src="/msti/MSTI-Logo-White.png"
              alt=""
              class="h-7 w-auto object-contain"
            >
          </RouterLink>
        </div>
        <SecurityMarquee />
      </div>
    </main>

    <ShareQrModal
      ref="shareModal"
      :open="shareOpen"
      title="Share Profile"
      :copy-text="shareCopy"
      :share-text="shareText"
      :share-url="shareUrl"
      :file-base-name="profile.name || 'Profile'"
      :contact-name="profile.name || ''"
      :contact-company="profile.company || ''"
      :contact-phone="profile.phone || ''"
      :contact-email="profile.email || ''"
      :contact-title="profile.title || ''"
      @close="shareOpen = false"
      @share="onShareChannel"
      @copy="onCopyLink"
      @download="onQrDownload"
    />

    <BookMeetingPopup
      :open="bookOpen"
      :profile-id="bookingProfileId"
      :owner-name="name"
      @close="bookOpen = false"
    />

    <ConnectPopup
      :open="connectOpen"
      :profile-id="bookingProfileId"
      :owner-name="name"
      :owner-phone="ownerPhone"
      @close="connectOpen = false"
    />

    <Teleport to="body">
      <div
        v-if="saveProfileOpen"
        class="app-dialog-overlay fixed inset-0 z-[200] flex items-end sm:items-center justify-center p-4"
      >
        <div class="absolute inset-0 bg-black/70" @click="saveProfileOpen = false" />
        <div class="relative w-full max-w-md card-item-bg rounded-3xl p-5 shadow-2xl">
          <div class="flex items-center justify-between mb-3">
            <h2 class="text-lg font-bold">Save profile</h2>
            <button
              type="button"
              aria-label="Close"
              class="w-9 h-9 rounded-full bg-zinc-700 hover:bg-zinc-600 flex items-center justify-center"
              @click="saveProfileOpen = false"
            >
              <span class="material-symbols-outlined text-[20px]">close</span>
            </button>
          </div>
          <p class="text-sm text-gray-300">{{ saveProfileHint }}</p>
          <button
            type="button"
            class="w-full mt-4 py-3 rounded-full bg-white text-black font-bold text-sm hover:bg-gray-200 transition-colors"
            @click="saveProfileOpen = false"
          >
            Got it
          </button>
        </div>
      </div>
    </Teleport>

    <Teleport to="body">
      <div
        v-if="saveContactOpen"
        class="app-dialog-overlay fixed inset-0 z-[200] flex items-end sm:items-center justify-center p-4"
      >
        <div class="absolute inset-0 bg-black/70" @click="closeSaveContact" />
        <div class="relative w-full max-w-md card-item-bg rounded-3xl p-5 shadow-2xl">
          <div class="flex items-center justify-between mb-3">
            <h2 class="text-lg font-bold">Save Contact</h2>
            <button
              type="button"
              aria-label="Close"
              class="w-9 h-9 rounded-full bg-zinc-700 hover:bg-zinc-600 flex items-center justify-center"
              @click="closeSaveContact"
            >
              <span class="material-symbols-outlined text-[20px]">close</span>
            </button>
          </div>
          <p class="text-sm text-gray-300">{{ saveContactHint }}</p>
          <button
            type="button"
            class="w-full mt-4 py-3 rounded-full bg-white text-black font-bold text-sm hover:bg-gray-200 transition-colors"
            @click="closeSaveContact"
          >
            Got it
          </button>
        </div>
      </div>
    </Teleport>

    <Teleport to="body">
      <div
        v-if="askShareOpen"
        class="app-dialog-overlay fixed inset-0 z-[200] flex items-end sm:items-center justify-center p-4"
      >
        <div class="absolute inset-0 bg-black/70" @click="declineShareDetails" />
        <div class="relative w-full max-w-md card-item-bg rounded-3xl p-5 shadow-2xl">
          <div class="flex items-center justify-between mb-3">
            <h2 class="text-lg font-bold">Share your details?</h2>
            <button
              type="button"
              aria-label="Close"
              class="w-9 h-9 rounded-full bg-zinc-700 hover:bg-zinc-600 flex items-center justify-center"
              @click="declineShareDetails"
            >
              <span class="material-symbols-outlined text-[20px]">close</span>
            </button>
          </div>
          <p class="text-sm text-gray-300">
            Would you also like to share your details with {{ name }}?
          </p>
          <div class="mt-4 grid grid-cols-2 gap-3">
            <button
              type="button"
              class="py-3 rounded-full border border-[var(--border)] text-sm font-bold text-gray-300 hover:text-white transition-colors"
              @click="declineShareDetails"
            >
              No
            </button>
            <button
              type="button"
              class="py-3 rounded-full bg-white text-black font-bold text-sm hover:bg-gray-200 transition-colors"
              @click="acceptShareDetails"
            >
              Yes
            </button>
          </div>
        </div>
      </div>
    </Teleport>

    <Teleport to="body">
      <div
        v-if="videoOpen"
        class="app-dialog-overlay fixed inset-0 z-[200] flex items-center justify-center p-4"
      >
        <div class="absolute inset-0 bg-black/80" @click="closeVideo" />
        <div class="relative w-full max-w-md card-item-bg rounded-3xl p-4 shadow-2xl">
          <div class="flex items-center justify-between mb-3">
            <h2 class="text-lg font-bold">Profile video</h2>
            <button
              type="button"
              aria-label="Close"
              class="w-9 h-9 rounded-full bg-zinc-700 hover:bg-zinc-600 flex items-center justify-center"
              @click="closeVideo"
            >
              <span class="material-symbols-outlined text-[20px]">close</span>
            </button>
          </div>
          <div class="rounded-2xl overflow-hidden bg-black aspect-video">
            <iframe
              v-if="useEmbed"
              :src="embedSrc"
              class="w-full h-full"
              title="Profile video"
              allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture"
              allowfullscreen
            />
            <video v-else ref="videoEl" class="w-full h-full" controls playsinline />
          </div>
        </div>
      </div>
    </Teleport>
  </div>
</template>
