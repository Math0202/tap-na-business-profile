<script setup>
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import {
  getCardTapAction,
  extractSerialFromScan,
  kindLabel,
  cardImageSrc,
  linkCardToProfile,
  hydrateLinkedCardsFromApi
} from '../lib/cardLinkStore'
import {
  setViewedProfile,
  loadProfile,
  saveProfile,
  hashPassword,
  markLoggedIn,
  logout
} from '../lib/profileStore'
import { apiResolveAppProfile, apiResolveCard, apiLogCardOpen, apiSignup, setApiToken } from '../lib/api'
import { isAppProfileSlug, routeProfileSlug } from '../lib/profilePaths'
import { LOCAL_ID } from '../lib/adminStore'
import { hideFloatingChrome } from '../lib/uiChrome'
import { singleBusinessDestinationHref } from '../lib/businessLinks'
import { personalTypeLabel, normalizePersonalType, DEFAULT_PERSONAL_TYPE } from '../lib/teamRoles'
import {
  isConnectTeamPersonalType,
  normalizeMeetingTool,
  validateTeamIntegrations
} from '../lib/teamIntegrations'
import BusinessView from './BusinessView.vue'
import MyCardView from './MyCardView.vue'
import JoinTeamPopup from '../components/JoinTeamPopup.vue'
import TeamIntegrationsFields from '../components/TeamIntegrationsFields.vue'

const route = useRoute()
const router = useRouter()

// mode: '' (loading) | 'linked' | 'unlinked' | 'disabled' | 'missing'
const mode = ref('')
const cardKind = ref('personal')
const personalType = ref(DEFAULT_PERSONAL_TYPE)
const linkedType = ref('personal')
const pendingTeamInvite = ref(null)
const isDesignatedLead = ref(false)
const teamHasCalendarDefault = ref(false)
const joinTeamOpen = ref(false)

const firstName = ref('')
const surname = ref('')
const email = ref('')
const company = ref('')
const jobTitle = ref('')
const phone = ref('')
const showPresetContact = ref(false)
const password = ref('')
const confirmPassword = ref('')
const meetingTool = ref('')
const usesCrm = ref(false)
const crmProvider = ref('')
const crmOther = ref('')
const error = ref('')
const submitting = ref(false)

const serial = computed(() => {
  const fromParam = routeProfileSlug(route)
  return extractSerialFromScan(String(fromParam || '')) || String(fromParam || '')
})

const isAppProfileRoute = computed(() => String(route.path || '').startsWith('/p/'))

const isPersonalCard = computed(() => cardKind.value === 'personal')

const showTeamIntegrations = computed(
  () => isPersonalCard.value && isConnectTeamPersonalType(personalType.value)
)

function applyTeamIntegrationDefaults(src) {
  if (!src || typeof src !== 'object') return
  const tool = normalizeMeetingTool(src.meetingTool || src.meeting_tool)
  if (tool) {
    meetingTool.value = tool
    teamHasCalendarDefault.value = true
  }
  if (src.usesCrm === true || src.uses_crm === true) {
    usesCrm.value = true
    crmProvider.value = String(src.crmProvider || src.crm_provider || '').trim()
    crmOther.value = String(src.crmOther || src.crm_other || '').trim()
  }
}

const claimCardImage = computed(() =>
  cardImageSrc({
    kind: cardKind.value,
    personalType: isPersonalCard.value ? personalType.value : ''
  })
)

const claimTypeLabel = computed(() => {
  if (isPersonalCard.value) return personalTypeLabel(personalType.value)
  return kindLabel('table')
})

/** Claiming a card always starts a fresh account for that slug — kick any other session out. */
function forceClaimLogout() {
  logout()
  setApiToken('')
}

function splitContactName(full) {
  const parts = String(full || '').trim().split(/\s+/).filter(Boolean)
  if (!parts.length) return { first: '', surname: '' }
  if (parts.length === 1) return { first: parts[0], surname: '' }
  return { first: parts[0], surname: parts.slice(1).join(' ') }
}

function applyClaimPreset(preset) {
  if (!preset || typeof preset !== 'object') return
  const split = splitContactName(preset.name)
  if (split.first) firstName.value = split.first
  if (split.surname) surname.value = split.surname
  const presetEmail = String(preset.email || '').trim()
  const presetCompany = String(preset.company || '').trim()
  const presetTitle = String(preset.title || '').trim()
  const presetPhone = String(preset.phone || '').trim()
  if (presetEmail) email.value = presetEmail
  if (presetCompany) company.value = presetCompany
  if (presetTitle) jobTitle.value = presetTitle
  if (presetPhone) phone.value = presetPhone
  showPresetContact.value = !!(presetCompany || presetTitle || presetPhone)
}

/** Business cards with exactly one configured destination skip the profile grid. */
function redirectIfSingleBusinessDestination(profile) {
  if (!profile || profile.cardType === 'personal') return false
  const forceFull =
    String(route.query.full || '') === '1' || String(route.query.profile || '') === '1'
  if (forceFull) return false
  const href = singleBusinessDestinationHref(profile)
  if (!href) return false
  if (href.startsWith('/') && !href.startsWith('//')) {
    router.replace(href)
  } else {
    window.location.replace(href)
  }
  return true
}

async function createProfile(e) {
  e.preventDefault()
  error.value = ''
  forceClaimLogout()

  const given = firstName.value.trim()
  const family = surname.value.trim()
  const loginEmail = email.value.trim().toLowerCase()
  const fullName = [given, family].filter(Boolean).join(' ')

  if (isPersonalCard.value) {
    if (!given) {
      error.value = 'Enter your name.'
      return
    }
    if (!family) {
      error.value = 'Enter your surname.'
      return
    }
  }

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(loginEmail)) {
    error.value = 'Enter a valid email address.'
    return
  }
  if (password.value.length < 6) {
    error.value = 'Password must be at least 6 characters.'
    return
  }
  if (password.value !== confirmPassword.value) {
    error.value = 'Passwords do not match.'
    return
  }

  let integrations = null
  if (showTeamIntegrations.value) {
    const check = validateTeamIntegrations({
      meetingTool: meetingTool.value,
      usesCrm: usesCrm.value,
      crmProvider: crmProvider.value,
      crmOther: crmOther.value
    })
    const joiningMember = !!pendingTeamInvite.value && !isDesignatedLead.value
    if (!check.ok) {
      if (!joiningMember && !teamHasCalendarDefault.value) {
        error.value = check.error
        return
      }
    } else {
      integrations = check.value
    }
  }

  submitting.value = true
  try {
    const cardType = isPersonalCard.value ? 'personal' : 'table'
    const passwordHash = hashPassword(password.value)
    const response = await apiSignup({
      email: loginEmail,
      loginEmail,
      passwordHash,
      cardType,
      slug: serial.value,
      name: fullName || loginEmail,
      company: company.value.trim(),
      title: jobTitle.value.trim(),
      phone: phone.value.trim(),
      ...(integrations || {})
    })

    if (!response.ok || !response.data?.profile?.id) {
      error.value = response.error || 'Could not create your profile. Please try again.'
      return
    }

    const profile = response.data.profile
    linkCardToProfile(serial.value, {
      profileId: LOCAL_ID,
      profileName: fullName || loginEmail,
      personalType: personalType.value
    })

    // Log into THIS card's new account (never keep a previous session)
    saveProfile({
      cardType,
      name: profile.name || fullName,
      title: profile.title || jobTitle.value.trim(),
      company: profile.company || company.value.trim(),
      phone: profile.phone || phone.value.trim(),
      email: profile.email || loginEmail,
      whatsapp: '',
      linkedin: '',
      youtube: '',
      x: '',
      instagram: '',
      tiktok: '',
      website: '',
      address: '',
      menuUrl: '',
      googleReview: '',
      checkInUrl: '',
      feedbackUrl: '',
      avatar: profile.avatar || '',
      logo: profile.logo || '',
      banner: profile.banner || '',
      video: '',
      loginEmail,
      loginPhone: profile.phone || phone.value.trim(),
      passwordHash,
      remoteProfileId: profile.id,
      shareSlug: serial.value,
      personalType: personalType.value || ''
    })
    if (response.data.token) setApiToken(response.data.token)
    markLoggedIn()
    if (profile.id && Array.isArray(profile.cards) && profile.cards.length) {
      hydrateLinkedCardsFromApi(profile.id, profile.cards)
    }
    if (response.data.pendingTeamInvite) {
      pendingTeamInvite.value = response.data.pendingTeamInvite
      joinTeamOpen.value = true
      return
    }
    router.replace('/profile')
  } finally {
    submitting.value = false
  }
}

function onJoinTeamDone() {
  joinTeamOpen.value = false
  router.replace('/profile')
}

function onJoinTeamClose() {
  joinTeamOpen.value = false
  router.replace('/profile')
}

function setClaimChrome(active) {
  hideFloatingChrome.value = !!active
  document.body.classList.toggle('card-claim-ui', !!active)
}

onMounted(async () => {
  // Hide nav/FAB immediately while resolving — claim & loading must not show chrome
  setClaimChrome(true)
  const via = String(route.query.via || '').toLowerCase()

  const remote = isAppProfileRoute.value || isAppProfileSlug(serial.value)
    ? await apiResolveAppProfile(serial.value)
    : await apiResolveCard(serial.value)
  if (remote?.ok && remote.card) {
    const alias = String(remote.redirectSlug || '').trim()
    if (alias && alias !== serial.value) {
      const query = {}
      if (via) query.via = via
      router.replace({ path: `/c/${alias}`, query })
      return
    }
    const openSlug = String(remote.profile?.cardShareSlug || remote.card.slug || serial.value).trim()
    if (openSlug && openSlug.length === 6) apiLogCardOpen(openSlug, via).catch?.(() => {})
    const isPersonal =
      remote.profile?.cardType === 'personal' ||
      remote.card?.kind === 'personal' ||
      !!remote.card?.personalType ||
      !!remote.profile?.personalType
    cardKind.value = isPersonal ? 'personal' : 'table'
    personalType.value =
      isPersonal
        ? normalizePersonalType(remote.card.personalType || remote.card.personal_type || remote.profile?.personalType || DEFAULT_PERSONAL_TYPE)
        : ''
    if (remote.pendingTeamInvite) pendingTeamInvite.value = remote.pendingTeamInvite
    isDesignatedLead.value = !!remote.isDesignatedLead
    applyTeamIntegrationDefaults(remote.teamIntegrations || remote.pendingTeamInvite)
    if (remote.card.status !== 'linked' || remote.profile?.isClaimed === false) {
      applyClaimPreset(remote.preset)
    }

    if (remote.card?.status === 'disabled' || remote.profile?.disabled) {
      mode.value = 'disabled'
      setClaimChrome(true)
      return
    }

    if (remote.card.status === 'linked' && remote.profile && remote.profile.isClaimed !== false) {
      linkedType.value = isPersonal ? 'personal' : 'table'
      const mine = loadProfile()
      const isMine =
        remote.profile.id && (mine.remoteProfileId === remote.profile.id || mine.id === remote.profile.id)
      const standSlug = String(remote.profile.standinCover?.shareSlug || '').trim()
      if (
        !isMine &&
        String(route.query.stood || '') !== '1' &&
        remote.profile.standinActive &&
        standSlug &&
        standSlug !== String(serial.value || '').trim()
      ) {
        const query = { stood: '1' }
        if (via) query.via = via
        if (isAppProfileRoute.value) {
          window.location.replace(
            `https://tapnam.com/c/${encodeURIComponent(standSlug)}?stood=1${via ? `&via=${encodeURIComponent(via)}` : ''}`
          )
          return
        }
        router.replace({ path: `/c/${standSlug}`, query })
        return
      }
      const profileToView = isMine
        ? {
            ...remote.profile,
            ...mine,
            cardType: linkedType.value,
            industry: remote.profile.industry || mine.industry || '',
            vehicleFinance: remote.profile.vehicleFinance || mine.vehicleFinance,
            banner: mine.banner || remote.profile.banner,
            bio: mine.bio || remote.profile.bio,
            shareSlug: remote.card.slug || serial.value,
            standinActive: !!remote.profile.standinActive,
            standinCover: remote.profile.standinCover || null,
            standinNote: remote.profile.standinNote || '',
            bookingProfileId: remote.profile.bookingProfileId || remote.profile.id || ''
          }
        : {
            ...remote.profile,
            cardType: linkedType.value,
            shareSlug: remote.card.slug || serial.value,
            standinActive: !!remote.profile.standinActive,
            standinCover: remote.profile.standinCover || null,
            standinNote: remote.profile.standinNote || '',
            bookingProfileId: remote.profile.bookingProfileId || remote.profile.id || ''
          }
      setViewedProfile(profileToView)
      try {
        if (remote.profile.id && (mine.remoteProfileId === remote.profile.id || !mine.remoteProfileId)) {
          const patch = {}
          if (!mine.shareSlug) patch.shareSlug = remote.card.slug || serial.value
          if (remote.profile.personalType || personalType.value) {
            patch.personalType = remote.profile.personalType || personalType.value
          }
          if (remote.profile.industry) patch.industry = remote.profile.industry
          if (remote.profile.vehicleFinance) patch.vehicleFinance = remote.profile.vehicleFinance
          if (remote.profile.cardType && mine.cardType !== remote.profile.cardType) {
            patch.cardType = remote.profile.cardType === 'table' ? 'table' : 'personal'
          }
          if (Object.keys(patch).length) saveProfile(patch)
        }
      } catch {
        /* ignore */
      }
      if (redirectIfSingleBusinessDestination(remote.profile)) {
        mode.value = 'redirect'
        setClaimChrome(false)
        return
      }
      mode.value = 'linked'
      setClaimChrome(false)
      return
    }

    // App QR profiles are already claimed accounts — never show card-claim UI.
    if (isAppProfileRoute.value || isAppProfileSlug(serial.value)) {
      mode.value = remote.profile ? 'linked' : 'missing'
      if (mode.value === 'linked') {
        linkedType.value = isPersonal ? 'personal' : 'table'
        setViewedProfile({
          ...remote.profile,
          cardType: linkedType.value,
          shareSlug: remote.card.slug || serial.value
        })
      }
      setClaimChrome(mode.value !== 'linked')
      return
    }

    // Unlinked: never claim onto a currently logged-in account
    forceClaimLogout()
    mode.value = 'unlinked'
    setClaimChrome(true)
    return
  }

  if (isAppProfileRoute.value || isAppProfileSlug(serial.value)) {
    mode.value = 'missing'
    setClaimChrome(true)
    return
  }

  const action = getCardTapAction(serial.value)
  const isPersonalOffline =
    action.card?.kind === 'personal' ||
    loadProfile().cardType === 'personal' ||
    !!action.card?.personalType
  cardKind.value = isPersonalOffline ? 'personal' : 'table'
  personalType.value =
    isPersonalOffline
      ? normalizePersonalType(action.card?.personalType || action.card?.personal_type || DEFAULT_PERSONAL_TYPE)
      : ''
  if (action.ok && action.status === 'linked') {
    const mine = loadProfile()
    linkedType.value = isPersonalOffline ? 'personal' : 'table'
    setViewedProfile({ ...mine, cardType: linkedType.value, shareSlug: serial.value })
    if (redirectIfSingleBusinessDestination({ ...mine, cardType: linkedType.value })) {
      mode.value = 'redirect'
      setClaimChrome(false)
      return
    }
    mode.value = 'linked'
    setClaimChrome(false)
    return
  }
  if (action.status === 'unlinked') {
    forceClaimLogout()
    mode.value = 'unlinked'
    setClaimChrome(true)
    return
  }
  mode.value = 'missing'
  setClaimChrome(true)
})

onUnmounted(() => setClaimChrome(false))
</script>

<template>
  <div v-if="!mode" class="min-h-screen flex flex-col items-center overflow-x-hidden" aria-busy="true" aria-label="Loading profile">
    <div class="w-full h-40 bg-zinc-800/80 animate-pulse" aria-hidden="true" />
    <main class="w-full max-w-md flex-1 flex flex-col relative z-10 pb-20 -mt-10">
      <section class="px-6">
        <div class="flex items-end gap-4">
          <div class="w-36 h-36 rounded-full shrink-0 border-[3px] border-zinc-700 bg-zinc-800 animate-pulse" />
          <div class="pb-2 flex-1 min-w-0 space-y-2">
            <div class="h-5 w-40 max-w-full rounded-md bg-zinc-800 animate-pulse" />
            <div class="h-3.5 w-28 max-w-full rounded-md bg-zinc-800/80 animate-pulse" />
            <div class="h-3 w-24 max-w-full rounded-md bg-zinc-800/60 animate-pulse" />
            <div class="mt-2 flex items-center gap-2">
              <div class="w-9 h-9 rounded-full bg-zinc-800 animate-pulse" />
              <div class="w-9 h-9 rounded-full bg-zinc-800 animate-pulse" />
              <div class="w-9 h-9 rounded-full bg-zinc-800 animate-pulse" />
            </div>
          </div>
        </div>
      </section>

      <div class="page-sheet flex-1 mt-6 px-6 pt-6 space-y-3">
        <div
          v-for="n in 5"
          :key="n"
          class="card-item-bg rounded-2xl flex items-center p-4"
        >
          <div class="w-12 h-12 rounded-full bg-zinc-700/80 animate-pulse mr-4 shrink-0" />
          <div class="h-3.5 rounded-md bg-zinc-700/60 animate-pulse" :class="n % 2 ? 'w-24' : 'w-32'" />
        </div>
        <div class="pt-4 pb-2">
          <div class="w-full h-12 rounded-full bg-zinc-700/70 animate-pulse" />
        </div>
      </div>
    </main>
  </div>

  <!-- Linked & active: render the owner's profile in place (never redirect) -->
  <BusinessView v-else-if="mode === 'linked' && linkedType === 'table'" />
  <MyCardView v-else-if="mode === 'linked'" />
  <div
    v-else-if="mode === 'redirect'"
    class="min-h-screen flex flex-col items-center justify-center px-5"
    aria-busy="true"
    aria-label="Opening link"
  >
    <span class="material-symbols-outlined text-4xl text-gray-500 animate-pulse">open_in_new</span>
    <p class="text-sm text-gray-400 mt-3">Opening…</p>
  </div>

  <!-- Not found / disabled / claim -->
  <div v-else class="min-h-screen flex flex-col items-center justify-center px-5">
    <div class="w-full max-w-md card-item-bg rounded-3xl p-6 text-center space-y-4">
      <template v-if="mode === 'missing' || mode === 'disabled'">
        <div class="w-14 h-14 mx-auto rounded-full bg-white/10 flex items-center justify-center">
          <span class="material-symbols-outlined text-[28px]">
            {{ mode === 'disabled' ? 'lock' : 'search_off' }}
          </span>
        </div>
        <div v-if="mode === 'missing'">
          <h1 class="text-xl font-bold">Profile not found</h1>
          <p class="text-sm text-gray-400 mt-2">
            This card code doesn’t match any profile. Check the code and try again.
          </p>
        </div>
        <div v-else>
          <h1 class="text-xl font-bold">Card Deactivated</h1>
          <p class="text-sm text-gray-400 mt-2">
            This card has been temporarily deactivated and is not available right now.
          </p>
        </div>
      </template>

      <template v-else>
        <h1 class="text-2xl font-bold tracking-tight">Claim card</h1>

        <div class="mx-auto w-full max-w-[220px] rounded-2xl bg-zinc-900/80 px-3 py-4 flex items-center justify-center">
          <img
            :src="claimCardImage"
            :alt="claimTypeLabel + ' NFC card'"
            class="w-full h-auto object-contain drop-shadow-xl"
          >
        </div>

        <p class="text-sm font-semibold text-gray-200">{{ claimTypeLabel }}</p>

        <form class="text-left space-y-3" @submit="createProfile">
          <div v-if="isPersonalCard" class="grid grid-cols-2 gap-3">
            <div>
              <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5" for="claim-first">
                Name
              </label>
              <div class="field-shell">
                <span class="material-symbols-outlined text-gray-400 text-[20px]">person</span>
                <input
                  id="claim-first"
                  v-model="firstName"
                  type="text"
                  class="field-input"
                  placeholder="First name"
                  autocomplete="given-name"
                  required
                >
              </div>
            </div>
            <div>
              <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5" for="claim-surname">
                Surname
              </label>
              <div class="field-shell">
                <span class="material-symbols-outlined text-gray-400 text-[20px]">badge</span>
                <input
                  id="claim-surname"
                  v-model="surname"
                  type="text"
                  class="field-input"
                  placeholder="Last name"
                  autocomplete="family-name"
                  required
                >
              </div>
            </div>
          </div>

          <div v-if="showPresetContact">
            <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5" for="claim-company">
              Company
            </label>
            <div class="field-shell">
              <span class="material-symbols-outlined text-gray-400 text-[20px]">apartment</span>
              <input
                id="claim-company"
                v-model="company"
                type="text"
                class="field-input"
                placeholder="Company"
                autocomplete="organization"
              >
            </div>
          </div>
          <div v-if="showPresetContact">
            <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5" for="claim-title">
              Job title
            </label>
            <div class="field-shell">
              <span class="material-symbols-outlined text-gray-400 text-[20px]">work</span>
              <input
                id="claim-title"
                v-model="jobTitle"
                type="text"
                class="field-input"
                placeholder="Job title"
                autocomplete="organization-title"
              >
            </div>
          </div>
          <div v-if="showPresetContact">
            <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5" for="claim-phone">
              Phone
            </label>
            <div class="field-shell">
              <span class="material-symbols-outlined text-gray-400 text-[20px]">call</span>
              <input
                id="claim-phone"
                v-model="phone"
                type="tel"
                class="field-input"
                placeholder="Phone"
                autocomplete="tel"
              >
            </div>
          </div>

          <div>
            <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5" for="claim-email">
              Email
            </label>
            <div class="field-shell">
              <span class="material-symbols-outlined text-gray-400 text-[20px]">mail</span>
              <input
                id="claim-email"
                v-model="email"
                type="email"
                class="field-input"
                placeholder="you@example.com"
                autocomplete="email"
                required
              >
            </div>
          </div>
          <div>
            <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5" for="claim-password">
              Password
            </label>
            <div class="field-shell">
              <span class="material-symbols-outlined text-gray-400 text-[20px]">lock</span>
              <input
                id="claim-password"
                v-model="password"
                type="password"
                class="field-input"
                placeholder="Minimum 6 characters"
                autocomplete="new-password"
                minlength="6"
                required
              >
            </div>
          </div>
          <div>
            <label class="block text-xs font-semibold uppercase tracking-wide text-gray-400 mb-1.5" for="claim-confirm">
              Confirm password
            </label>
            <div class="field-shell">
              <span class="material-symbols-outlined text-gray-400 text-[20px]">lock</span>
              <input
                id="claim-confirm"
                v-model="confirmPassword"
                type="password"
                class="field-input"
                placeholder="Repeat password"
                autocomplete="new-password"
                required
              >
            </div>
          </div>
          <div v-if="showTeamIntegrations" class="pt-2">
            <TeamIntegrationsFields
              :meeting-tool="meetingTool"
              :uses-crm="usesCrm"
              :crm-provider="crmProvider"
              :crm-other="crmOther"
              :disabled="submitting"
              @update:meetingTool="meetingTool = $event"
              @update:usesCrm="usesCrm = $event"
              @update:crmProvider="crmProvider = $event"
              @update:crmOther="crmOther = $event"
            />
          </div>
          <p class="text-xs text-red-400 min-h-[1rem]">{{ error }}</p>
          <button
            type="submit"
            class="claim-cta w-full py-4 rounded-2xl bg-white text-black text-base font-bold tracking-wide shadow-lg hover:bg-gray-100 active:scale-[0.98] transition disabled:opacity-50"
            :disabled="submitting"
          >
            {{ submitting ? 'Claiming card…' : 'Claim this card' }}
          </button>
        </form>
      </template>

      <p
        v-if="mode === 'unlinked' && pendingTeamInvite"
        class="text-xs text-emerald-400/90 text-center leading-relaxed"
      >
        After claiming, you'll be invited to join {{ pendingTeamInvite.teamName }} as
        {{ personalTypeLabel(pendingTeamInvite.role) }}.
      </p>
    </div>
  </div>

  <JoinTeamPopup
    :open="joinTeamOpen"
    :invite="pendingTeamInvite"
    @close="onJoinTeamClose"
    @done="onJoinTeamDone"
  />
</template>
