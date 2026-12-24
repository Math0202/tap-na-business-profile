<script setup>
import { computed, ref, watch, onMounted } from 'vue'
import { useRoute, useRouter, RouterLink } from 'vue-router'
import BrandMark from '../components/BrandMark.vue'
import AdminBottomNav from '../components/AdminBottomNav.vue'
import {
  profileThumb,
  profileLabel,
  profileMeta,
  activityIcon,
  CLICK_LABELS
} from '../lib/adminStore'
import ProfileButtonHits from '../components/ProfileButtonHits.vue'
import {
  cardPublicUrl,
  kindLabel,
  kindIcon,
  cardImageSrc
} from '../lib/cardLinkStore'
import {
  apiAdminGetProfile,
  apiAdminUpdateProfile,
  apiUpdateCardIndustry,
  apiAdminDeleteProfile,
  apiAdminProfileActivities
} from '../lib/api'
import { INDUSTRY_OPTIONS } from '../lib/vehicleFinance'

const route = useRoute()
const router = useRouter()

const entry = ref(null)
const activities = ref([])
const clickRows = ref([])
const linkedCards = ref([])
const appContacts = ref([])
const appNotes = ref([])
const stats = ref({ visits: 0, shares: 0, clicks: 0, total: 0, checkIns: 0, feedback: 0 })
const tab = ref('activity') // activity | manage
const savedMsg = ref('')
const saveError = ref('')
const showDeleteConfirm = ref(false)
const deleteConfirmText = ref('')
const toast = ref('')
const loading = ref(true)
const loadError = ref('')
const saving = ref(false)

const isBusiness = computed(() => entry.value?.cardType === 'table')

const form = ref({
  name: '',
  title: '',
  company: '',
  bio: '',
  email: '',
  phone: '',
  workCell: '',
  whatsapp: '',
  website: '',
  address: '',
  menuUrl: '',
  googleReview: '',
  x: '',
  instagram: '',
  tiktok: '',
  facebook: '',
  linkedin: '',
  youtube: '',
  cardType: 'personal',
  disabled: false
})

const profileId = computed(() => String(route.params.id || ''))

const canConfirmDelete = computed(() => deleteConfirmText.value.trim().toUpperCase() === 'DELETE')

const notFound = computed(() => !loading.value && !entry.value)

function formatDate(iso, withTime = false) {
  if (!iso) return '—'
  try {
    const d = new Date(iso)
    if (withTime) {
      return d.toLocaleString(undefined, {
        year: 'numeric',
        month: 'short',
        day: 'numeric',
        hour: '2-digit',
        minute: '2-digit'
      })
    }
    return d.toLocaleDateString(undefined, {
      year: 'numeric',
      month: 'short',
      day: 'numeric'
    })
  } catch {
    return '—'
  }
}

function applyProfile(p) {
  entry.value = {
    id: p.id,
    cardType: p.cardType === 'table' ? 'table' : 'personal',
    name: p.name || '',
    title: p.title || '',
    company: p.company || '',
    email: p.email || '',
    phone: p.phone || '',
    workCell: p.workCell || '',
    whatsapp: p.whatsapp || '',
    linkedin: p.linkedin || '',
    youtube: p.youtube || '',
    x: p.x || '',
    instagram: p.instagram || '',
    tiktok: p.tiktok || '',
    facebook: p.facebook || '',
    website: p.website || '',
    address: p.address || '',
    menuUrl: p.menuUrl || '',
    googleReview: p.googleReview || '',
    checkInUrl: p.checkInUrl || '',
    feedbackUrl: p.feedbackUrl || '',
    avatar: p.avatar || '',
    logo: p.logo || '',
    banner: p.banner || '',
    bio: p.bio || '',
    shareSlug: p.shareSlug || '',
    appSlug: p.appSlug || p.appShareSlug || '',
    sources: p.sources || { web: false, app: false },
    appContactCount: p.appContacts || 0,
    appNoteCount: p.appNotes || 0,
    remoteProfileId: p.id,
    createdAt: p.createdAt || '',
    updatedAt: p.updatedAt || '',
    disabled: !!p.disabled,
    deleted: false,
    local: false
  }
  linkedCards.value = (p.slugs || []).map((s) => ({
    serial: s.slug,
    kind: s.kind === 'personal' ? 'personal' : 'table',
    industry: s.industry || '',
    personalType: s.personalType || '',
    productId: s.productId || '',
    status: s.status || 'linked'
  }))
  form.value = {
    name: p.name || '',
    title: p.title || '',
    company: p.company || '',
    bio: p.bio || '',
    email: p.email || '',
    phone: p.phone || '',
    workCell: p.workCell || '',
    whatsapp: p.whatsapp || '',
    website: p.website || '',
    address: p.address || '',
    menuUrl: p.menuUrl || '',
    googleReview: p.googleReview || '',
    x: p.x || '',
    instagram: p.instagram || '',
    tiktok: p.tiktok || '',
    facebook: p.facebook || '',
    linkedin: p.linkedin || '',
    youtube: p.youtube || '',
    cardType: p.cardType === 'table' ? 'table' : 'personal',
    disabled: !!p.disabled
  }
  document.title = profileLabel(entry.value) + ' · Admin'
}

async function loadActivities() {
  const id = profileId.value
  if (!id) return
  const act = await apiAdminProfileActivities(id)
  if (!act.ok || !act.data) {
    activities.value = []
    clickRows.value = []
    stats.value = { visits: 0, shares: 0, clicks: 0, total: 0, checkIns: 0, feedback: 0 }
    return
  }
  const list = act.data.activities || []
  activities.value = list.slice(0, 40).map((a) => ({
    id: a.id,
    type: String(a.action || 'open').startsWith('click')
      ? 'click'
      : String(a.action || '').startsWith('share')
        ? 'share'
        : 'visit',
    label: a.action || 'open',
    detail: [a.slug, a.channel, a.device, a.city].filter(Boolean).join(' · '),
    at: a.at
  }))
  const clickMap = {}
  for (const a of list) {
    const action = String(a.action || '')
    let key = ''
    if (action === 'share:open') key = 'share_open'
    else if (action.startsWith('share:')) key = `share_${action.slice(6)}`
    else if (action.startsWith('click:')) key = action.slice(6)
    else if (action.startsWith('open:')) key = action.slice(5)
    if (!key) continue
    clickMap[key] = (clickMap[key] || 0) + 1
  }
  const p = entry.value || {}
  const present = new Set(['save_contact', 'share_open', 'copy_link', 'download_qr'])
  if (p.phone) present.add('phone')
  if (p.workCell) present.add('work_cell')
  if (p.email) present.add('email')
  if (p.whatsapp || p.phone) present.add('whatsapp')
  if (p.linkedin) present.add('linkedin')
  if (p.youtube) present.add('youtube')
  if (p.x) present.add('x')
  if (p.facebook) present.add('facebook')
  if (p.instagram) present.add('instagram')
  if (p.tiktok) present.add('tiktok')
  if (p.website) present.add('website')
  if (p.cardType !== 'table' && p.phone) present.add('connect')
  present.add('book_meeting')
  if (p.menuUrl) present.add('menu')
  if (p.googleReview) present.add('review')
  for (const key of Object.keys(clickMap)) present.add(key)
  clickRows.value = [...present]
    .map((key) => ({
      key,
      label: CLICK_LABELS[key] || (key.startsWith('share_') ? `Share · ${key.slice(6)}` : key),
      clicks: clickMap[key] || 0,
      count: clickMap[key] || 0
    }))
    .sort((a, b) => b.clicks - a.clicks || String(a.label).localeCompare(String(b.label)))
  const s = act.data.stats || {}
  stats.value = {
    visits: s.opens || 0,
    shares: s.shares || 0,
    clicks: s.clicks || 0,
    total: s.total || 0,
    checkIns: 0,
    feedback: 0
  }
}

async function load() {
  const id = profileId.value
  loading.value = true
  loadError.value = ''
  entry.value = null
  if (!id) {
    loading.value = false
    return
  }
  const res = await apiAdminGetProfile(id)
  if (!res.ok || !res.data?.profile) {
    loadError.value = res.error || 'Profile not found'
    loading.value = false
    return
  }
  applyProfile(res.data.profile)
  appContacts.value = res.data.contacts || []
  appNotes.value = res.data.notes || []
  await loadActivities()
  loading.value = false
}

function refreshActivity() {
  loadActivities()
}

async function toggleStatus() {
  if (!entry.value || saving.value) return
  saving.value = true
  saveError.value = ''
  const res = await apiAdminUpdateProfile(entry.value.id, {
    disabled: !entry.value.disabled
  })
  saving.value = false
  if (!res.ok || !res.data?.profile) {
    saveError.value = res.error || 'Could not update status'
    return
  }
  applyProfile(res.data.profile)
  toast.value = entry.value.disabled ? 'Profile disabled' : 'Profile enabled'
  setTimeout(() => { toast.value = '' }, 2000)
}

async function changeCardIndustry(card, industry) {
  const next = industry === 'auto_dealer' ? 'auto_dealer' : ''
  card.industry = next
  const res = await apiUpdateCardIndustry(card.serial, next)
  toast.value = res.ok ? 'Industry updated' : (res.error || 'Could not update industry')
  setTimeout(() => { toast.value = '' }, 2000)
}

async function saveManage(e) {
  e.preventDefault()
  if (!entry.value || saving.value) return
  saving.value = true
  savedMsg.value = ''
  saveError.value = ''
  const res = await apiAdminUpdateProfile(entry.value.id, {
    name: form.value.name,
    title: form.value.title,
    company: form.value.company,
    bio: form.value.bio,
    email: form.value.email,
    phone: form.value.phone,
    workCell: form.value.workCell,
    whatsapp: form.value.whatsapp,
    website: form.value.website,
    address: form.value.address,
    menuUrl: form.value.menuUrl,
    googleReview: form.value.googleReview,
    x: form.value.x,
    instagram: form.value.instagram,
    tiktok: form.value.tiktok,
    facebook: form.value.facebook,
    linkedin: form.value.linkedin,
    youtube: form.value.youtube,
    disabled: form.value.disabled
  })
  saving.value = false
  if (!res.ok || !res.data?.profile) {
    saveError.value = res.error || 'Could not save changes'
    return
  }
  applyProfile(res.data.profile)
  savedMsg.value = 'Changes saved'
  setTimeout(() => { savedMsg.value = '' }, 2000)
}

async function confirmDelete() {
  if (!entry.value || saving.value || !canConfirmDelete.value) return
  saving.value = true
  const res = await apiAdminDeleteProfile(entry.value.id)
  saving.value = false
  showDeleteConfirm.value = false
  deleteConfirmText.value = ''
  if (!res.ok) {
    saveError.value = res.error || 'Could not delete profile'
    return
  }
  router.replace('/admin')
}

function copySlugUrl(serial) {
  const card = linkedCards.value.find((c) => c.serial === serial)
  const url = cardPublicUrl(serial, undefined, { kind: card?.kind || (entry.value?.cardType === 'table' ? 'table' : 'personal') })
  navigator.clipboard?.writeText(url).then(
    () => {
      toast.value = 'Card URL copied'
      setTimeout(() => { toast.value = '' }, 2000)
    },
    () => {
      toast.value = url
      setTimeout(() => { toast.value = '' }, 2000)
    }
  )
}

watch(profileId, load)
onMounted(load)
</script>

<template>
  <div class="min-h-screen flex flex-col items-center overflow-x-hidden">
    <main class="w-full max-w-3xl min-h-screen flex flex-col relative z-10 px-5 pt-16 pb-36">
      <div v-if="loading" class="card-item-bg rounded-2xl p-6 text-center text-sm text-gray-400">
        Loading profile…
      </div>

      <div v-else-if="notFound" class="card-item-bg rounded-2xl p-6 text-center">
        <span class="material-symbols-outlined text-4xl text-gray-500">person_off</span>
        <p class="font-semibold mt-2">Profile not found</p>
        <p class="text-sm text-gray-400 mt-1">{{ loadError || 'It may have been deleted.' }}</p>
        <RouterLink to="/admin" class="inline-block mt-4 text-sm font-semibold underline underline-offset-2">
          Back to dashboard
        </RouterLink>
      </div>

      <template v-else>
        <header class="mb-6">
          <BrandMark size="sm" class="mb-3" />
          <RouterLink to="/admin" class="inline-flex items-center gap-1 text-xs font-semibold text-gray-400 hover:text-white mb-3">
            <span class="material-symbols-outlined text-[16px]">arrow_back</span>
            Dashboard
          </RouterLink>

          <div class="flex items-start gap-4">
            <img
              :src="profileThumb(entry)"
              alt=""
              class="w-16 h-16 object-cover shrink-0 bg-zinc-800"
              :class="entry.cardType === 'table' ? 'rounded-2xl' : 'rounded-full'"
            >
            <div class="min-w-0 flex-1">
              <div class="flex items-center gap-2 flex-wrap">
                <h1 class="text-2xl font-bold tracking-tight truncate">{{ profileLabel(entry) }}</h1>
                <span
                  class="text-[10px] font-semibold uppercase tracking-wide px-2 py-0.5 rounded-full"
                  :class="entry.disabled ? 'bg-amber-500/15 text-amber-300' : 'bg-emerald-500/15 text-emerald-300'"
                >
                  {{ entry.disabled ? 'Disabled' : 'Live' }}
                </span>
                <span
                  class="text-[10px] font-semibold uppercase tracking-wide px-2 py-0.5 rounded-full bg-zinc-500/20 text-gray-300"
                >
                  {{ entry.cardType === 'table' ? 'Business' : 'Personal' }}
                </span>
                <span
                  v-if="entry.local"
                  class="text-[10px] font-semibold uppercase tracking-wide px-2 py-0.5 rounded-full bg-sky-500/15 text-sky-300"
                >
                  This device
                </span>
              </div>
              <p class="text-sm text-gray-400 mt-1">{{ profileMeta(entry) }}</p>
              <p class="text-xs text-gray-500 mt-1">
                Created {{ formatDate(entry.createdAt) }} · Updated {{ formatDate(entry.updatedAt) }}
              </p>
              <p v-if="linkedCards.length" class="text-xs font-mono text-sky-300/90 mt-2">
                {{ linkedCards.length === 1 ? 'Card ID' : 'Card IDs' }}:
                {{ linkedCards.map((c) => c.serial).join(' · ') }}
              </p>
              <p v-else-if="entry.shareSlug" class="text-xs font-mono text-sky-300/90 mt-2">
                Card ID: {{ entry.shareSlug }}
              </p>
              <p v-else class="text-xs text-amber-300/80 mt-2">No card ID linked yet</p>
              <p v-if="entry.appSlug" class="text-xs mt-2">
                <a
                  class="text-sky-300 underline underline-offset-2"
                  :href="`https://app.tapnam.com/p/${encodeURIComponent(entry.appSlug)}`"
                  target="_blank"
                  rel="noopener"
                >
                  App profile {{ entry.appSlug }}
                </a>
              </p>
              <div class="flex flex-wrap gap-1 mt-2">
                <span class="text-[10px] uppercase tracking-wide px-2 py-0.5 rounded-full bg-white/10 text-gray-300">
                  Signed up: {{ entry.signupSource === 'event' ? 'Event' : entry.signupSource === 'app' ? 'App' : 'Web' }}
                </span>
                <span class="text-[10px] uppercase tracking-wide px-2 py-0.5 rounded-full bg-white/10 text-gray-300">
                  {{ linkedCards.length ? 'Digital card' : 'No card' }}
                </span>
                <span class="text-[10px] uppercase tracking-wide px-2 py-0.5 rounded-full bg-white/10 text-gray-300">
                  {{ entry.usesApp || entry.sources?.app ? 'Uses app' : 'No app use' }}
                </span>
              </div>
            </div>
          </div>
        </header>

        <!-- Associated card IDs -->
        <section class="mb-6">
          <div class="flex items-center justify-between gap-3 mb-3">
            <h2 class="text-sm font-semibold uppercase tracking-wide text-gray-400">Associated card IDs</h2>
            <RouterLink to="/admin/slugs" class="text-xs font-semibold text-gray-400 hover:text-white underline underline-offset-2">
              Manage all
            </RouterLink>
          </div>
          <ul v-if="linkedCards.length" class="space-y-2">
            <li
              v-for="c in linkedCards"
              :key="c.serial"
              class="card-item-bg rounded-2xl p-4 flex items-center gap-3"
            >
              <img
                :src="cardImageSrc(c)"
                :alt="kindLabel(c.kind)"
                class="w-14 h-14 rounded-lg object-contain bg-zinc-900/80 p-1 shrink-0 border border-zinc-700"
              >
              <div class="min-w-0 flex-1">
                <p class="text-sm font-mono font-semibold">{{ c.serial }}</p>
                <p class="text-[11px] text-gray-500 mt-0.5">{{ kindLabel(c.kind) }}</p>
                <select
                  :value="c.industry || ''"
                  class="mt-1 bg-transparent text-xs text-gray-300 border border-[var(--border)] rounded-full px-2 py-1 outline-none"
                  aria-label="Industry"
                  @change="changeCardIndustry(c, $event.target.value)"
                >
                  <option v-for="industry in INDUSTRY_OPTIONS" :key="industry.id || 'general'" :value="industry.id">
                    {{ industry.label }}
                  </option>
                </select>
              </div>
              <button
                type="button"
                class="text-xs font-semibold text-gray-300 hover:text-white shrink-0"
                @click="copySlugUrl(c.serial)"
              >
                Copy URL
              </button>
            </li>
          </ul>
          <div v-else class="card-item-bg rounded-2xl p-4 text-sm text-gray-400">
            No card ID linked to this profile yet.
          </div>
        </section>

        <!-- Quick stats -->
        <section class="grid grid-cols-2 sm:grid-cols-4 gap-3 mb-6">
          <div class="card-item-bg rounded-2xl p-3">
            <p class="text-[10px] uppercase tracking-wide text-gray-500">Visits</p>
            <p class="text-xl font-bold mt-0.5">{{ stats.visits }}</p>
          </div>
          <div class="card-item-bg rounded-2xl p-3">
            <p class="text-[10px] uppercase tracking-wide text-gray-500">Shares</p>
            <p class="text-xl font-bold mt-0.5">{{ stats.shares }}</p>
          </div>
          <div class="card-item-bg rounded-2xl p-3">
            <p class="text-[10px] uppercase tracking-wide text-gray-500">Link / button clicks</p>
            <p class="text-xl font-bold mt-0.5">{{ stats.clicks }}</p>
          </div>
          <div v-if="isBusiness" class="card-item-bg rounded-2xl p-3">
            <p class="text-[10px] uppercase tracking-wide text-gray-500">Check-ins / Feedback</p>
            <p class="text-xl font-bold mt-0.5">{{ stats.checkIns || 0 }} / {{ stats.feedback || 0 }}</p>
          </div>
          <div v-else class="card-item-bg rounded-2xl p-3">
            <p class="text-[10px] uppercase tracking-wide text-gray-500">Events logged</p>
            <p class="text-xl font-bold mt-0.5">{{ stats.total }}</p>
          </div>
        </section>

        <!-- Tabs -->
        <div class="flex gap-2 mb-5">
          <button
            type="button"
            class="px-4 py-2 rounded-full text-xs font-semibold border transition-colors"
            :class="tab === 'activity'
              ? 'bg-white text-black border-white'
              : 'border-[var(--border)] text-gray-400 hover:text-white'"
            @click="tab = 'activity'"
          >
            Engagement
          </button>
          <button
            type="button"
            class="px-4 py-2 rounded-full text-xs font-semibold border transition-colors"
            :class="tab === 'manage'
              ? 'bg-white text-black border-white'
              : 'border-[var(--border)] text-gray-400 hover:text-white'"
            @click="tab = 'manage'"
          >
            Manage
          </button>
        </div>

        <!-- Engagement -->
        <section v-if="tab === 'activity'" class="space-y-6 mb-8">
          <div>
            <div class="flex items-center justify-between mb-3">
              <h2 class="text-sm font-semibold uppercase tracking-wide text-gray-400">Clicks by link / button</h2>
              <button type="button" class="text-xs text-gray-500 hover:text-white" @click="refreshActivity">
                Refresh
              </button>
            </div>

            <ProfileButtonHits :buttons="clickRows" />
          </div>

          <div>
            <h2 class="text-sm font-semibold uppercase tracking-wide text-gray-400 mb-3">
              {{ isBusiness ? 'Recent activity' : 'Recent visits, shares & clicks' }}
            </h2>

            <div v-if="entry.appSlug || appContacts.length || appNotes.length" class="space-y-3 mb-6">
              <h2 class="text-sm font-semibold uppercase tracking-wide text-gray-400">App contacts and notes</h2>
              <p class="text-xs text-gray-500">{{ appContacts.length }} contacts · {{ appNotes.length }} notes</p>
              <ul v-if="appContacts.length" class="space-y-2">
                <li v-for="c in appContacts" :key="c.id" class="card-item-bg rounded-2xl p-3 text-sm">
                  <p class="font-semibold">{{ c.name || 'Contact' }}</p>
                  <p class="text-xs text-gray-400">{{ c.title || c.status || 'Saved contact' }}</p>
                </li>
              </ul>
              <ul v-if="appNotes.length" class="space-y-2">
                <li v-for="n in appNotes" :key="n.id" class="card-item-bg rounded-2xl p-3 text-sm">
                  <p class="font-semibold">{{ n.title || 'Note' }}</p>
                  <p class="text-xs text-gray-400">{{ n.status || 'note' }}</p>
                </li>
              </ul>
            </div>

            <div v-if="!activities.length" class="card-item-bg rounded-2xl p-5 text-sm text-gray-400">
              No activity recorded for this profile yet.
            </div>

            <ul v-else class="space-y-2">
              <li
                v-for="act in activities"
                :key="act.id"
                class="card-item-bg rounded-2xl p-4 flex gap-3"
              >
                <div class="w-10 h-10 rounded-full bg-white text-black flex items-center justify-center shrink-0 shadow-sm">
                  <span class="material-symbols-outlined text-[20px]">{{ activityIcon(act.type) }}</span>
                </div>
                <div class="min-w-0 flex-1">
                  <p class="text-sm font-semibold">{{ act.title }}</p>
                  <p v-if="act.detail" class="text-xs text-gray-400 mt-0.5 leading-relaxed">{{ act.detail }}</p>
                  <p class="text-[11px] text-gray-500 mt-1">{{ formatDate(act.at, true) }}</p>
                </div>
              </li>
            </ul>
          </div>
        </section>

        <!-- Manage -->
        <section v-else class="mb-8 space-y-5">
          <div class="card-item-bg rounded-2xl p-4 flex flex-wrap gap-2">
            <button
              type="button"
              class="px-4 py-2.5 rounded-full text-xs font-bold transition-colors"
              :class="entry.disabled ? 'bg-emerald-500 text-black' : 'bg-amber-400 text-black'"
              @click="toggleStatus"
            >
              {{ entry.disabled ? 'Enable profile' : 'Disable profile' }}
            </button>
            <RouterLink
              v-if="entry.local || entry.id === LOCAL_ID"
              :to="publicPathFor(entry)"
              class="px-4 py-2.5 rounded-full text-xs font-bold bg-white text-black no-underline"
            >
              Open public page
            </RouterLink>
            <RouterLink
              v-if="entry.local"
              to="/profile"
              class="px-4 py-2.5 rounded-full text-xs font-semibold border border-[var(--border)] text-gray-300 no-underline"
            >
              Full profile editor
            </RouterLink>
            <button
              type="button"
              class="px-4 py-2.5 rounded-full text-xs font-semibold border border-red-500/40 text-red-400"
              @click="showDeleteConfirm = true; deleteConfirmText = ''"
            >
              Delete profile
            </button>
          </div>

          <form class="space-y-4" @submit="saveManage">
            <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Type</label>
                <p class="field-shell w-full field-input !py-3 text-sm">
                  {{ form.cardType === 'table' ? 'Business' : 'Personal' }}
                  <span class="text-gray-500 text-xs"> · set when the card was generated</span>
                </p>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Name</label>
                <div class="field-shell">
                  <input v-model="form.name" type="text" class="field-input" placeholder="Full name">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Title / tagline</label>
                <div class="field-shell">
                  <input v-model="form.title" type="text" class="field-input" placeholder="Title">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Company / venue</label>
                <div class="field-shell">
                  <input v-model="form.company" type="text" class="field-input" placeholder="Company">
                </div>
              </div>
              <div>
                <div class="flex items-center justify-between mb-1.5">
                  <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400">Bio / About</label>
                  <span class="text-[10px] text-gray-500">{{ (form.bio || '').length }}/500</span>
                </div>
                <div class="field-shell !items-start !h-auto !py-2.5">
                  <textarea
                    v-model="form.bio"
                    rows="3"
                    maxlength="500"
                    class="field-input !h-auto resize-none"
                    placeholder="Short bio (saved as note on vCard)"
                  />
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Email</label>
                <div class="field-shell">
                  <input v-model="form.email" type="email" class="field-input" placeholder="email@example.com">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Phone</label>
                <div class="field-shell">
                  <input v-model="form.phone" type="tel" class="field-input" placeholder="+264…">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Work cell (optional)</label>
                <div class="field-shell">
                  <input v-model="form.workCell" type="tel" class="field-input" placeholder="+264…">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">WhatsApp</label>
                <div class="field-shell">
                  <input v-model="form.whatsapp" type="text" class="field-input" placeholder="Number or link">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Website</label>
                <div class="field-shell">
                  <input v-model="form.website" type="url" class="field-input" placeholder="https://">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Address</label>
                <div class="field-shell">
                  <input v-model="form.address" type="text" class="field-input" placeholder="Street address">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">X</label>
                <div class="field-shell">
                  <input v-model="form.x" type="text" class="field-input" placeholder="@handle or link">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Instagram</label>
                <div class="field-shell">
                  <input v-model="form.instagram" type="text" class="field-input" placeholder="@handle or link">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">TikTok</label>
                <div class="field-shell">
                  <input v-model="form.tiktok" type="text" class="field-input" placeholder="@handle or link">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Facebook</label>
                <div class="field-shell">
                  <input v-model="form.facebook" type="text" class="field-input" placeholder="@handle or link">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">LinkedIn</label>
                <div class="field-shell">
                  <input v-model="form.linkedin" type="text" class="field-input" placeholder="Profile link">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">YouTube</label>
                <div class="field-shell">
                  <input v-model="form.youtube" type="text" class="field-input" placeholder="@channel or link">
                </div>
              </div>
            </div>

            <template v-if="form.cardType === 'table'">
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Menu URL</label>
                <div class="field-shell">
                  <input v-model="form.menuUrl" type="url" class="field-input" placeholder="https://">
                </div>
              </div>
              <div>
                <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5">Google review URL</label>
                <div class="field-shell">
                  <input v-model="form.googleReview" type="url" class="field-input" placeholder="https://">
                </div>
              </div>
            </template>

            <p v-if="saveError" class="text-xs text-red-400">{{ saveError }}</p>
            <p v-if="savedMsg" class="text-xs text-emerald-400">{{ savedMsg }}</p>

            <button
              type="submit"
              class="w-full py-3.5 rounded-full bg-white text-black font-bold text-sm hover:bg-gray-200 transition-colors disabled:opacity-60"
              :disabled="saving"
            >
              {{ saving ? 'Saving…' : 'Save changes' }}
            </button>
          </form>
        </section>
      </template>
    </main>

    <div
      v-if="showDeleteConfirm"
      class="fixed inset-0 z-[100] flex items-center justify-center p-6"
    >
      <div class="absolute inset-0 bg-black/70" @click="showDeleteConfirm = false" />
      <div class="relative w-full max-w-sm card-item-bg rounded-3xl p-6 shadow-2xl">
        <h2 class="text-lg font-bold">Delete profile permanently?</h2>
        <p class="text-sm text-gray-400 mt-2">
          This permanently removes
          <strong class="text-white">{{ profileLabel(entry) }}</strong>
          and all profile data. Linked NFC cards will be unlinked but kept in inventory.
          This cannot be undone.
        </p>
        <label class="block mt-4">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Type DELETE to confirm</span>
          <input
            v-model="deleteConfirmText"
            type="text"
            class="field-input mt-1.5 w-full"
            placeholder="DELETE"
            autocomplete="off"
          >
        </label>
        <div class="flex gap-2 mt-5">
          <button
            type="button"
            class="flex-1 py-3 rounded-full border border-[var(--border)] text-sm font-semibold"
            @click="showDeleteConfirm = false; deleteConfirmText = ''"
          >
            Cancel
          </button>
          <button
            type="button"
            class="flex-1 py-3 rounded-full bg-red-500 text-white text-sm font-bold disabled:opacity-40"
            :disabled="!canConfirmDelete || saving"
            @click="confirmDelete"
          >
            {{ saving ? 'Deleting…' : 'Delete forever' }}
          </button>
        </div>
      </div>
    </div>

    <div
      v-if="toast"
      class="fixed left-1/2 -translate-x-1/2 bottom-28 z-[110] px-4 py-3 rounded-2xl bg-white text-black text-sm font-medium shadow-xl"
    >
      {{ toast }}
    </div>

    <AdminBottomNav />
  </div>
</template>
