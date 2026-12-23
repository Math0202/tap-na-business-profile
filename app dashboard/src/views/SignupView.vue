<script setup>
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import CountryPhoneField from '../components/CountryPhoneField.vue'
import InterestPicker from '../components/InterestPicker.vue'
import SignupProfileSetup from '../components/SignupProfileSetup.vue'
import { api, setToken } from '../lib/api'
import { DEFAULT_COUNTRY, splitPhone } from '../lib/countryDialCodes'
import { accountError, applySignupMedia, maybeEnrichSignup, previewUrl } from '../lib/signupMedia'

const router = useRouter()
const step = ref(1)
const error = ref('')
const status = ref('')
const saving = ref(false)
const form = ref({
  name: '',
  role: '',
  company: '',
  phone: '',
  email: '',
  password: '',
  banner: '',
  avatar: '',
  website: '',
  address: '',
  linkedin: '',
  instagram: '',
  facebook: '',
  x: '',
  youtube: '',
  tiktok: ''
})
const categories = ref([])
const selected = ref([])
const bannerFile = ref(null)
const avatarFile = ref(null)
const bannerPreview = ref('')
const avatarPreview = ref('')
const bannerInput = ref(null)
const avatarInput = ref(null)
const profileSetup = ref(null)
const enrich = ref({ photo: '', logo: '', banner: '' })
const usePhoto = ref(true)
const useLogoBanner = ref(true)

const presets = computed(() => {
  const labels = []
  for (const category of categories.value) {
    for (const label of category.items || []) labels.push(label)
  }
  return labels
})

onMounted(async () => {
  try {
    const data = await api.interestCatalog()
    categories.value = Array.isArray(data.categories) ? data.categories : []
  } catch (err) {
    error.value = err.message
  }
})

function toggle(label) {
  if (selected.value.includes(label)) selected.value = selected.value.filter((x) => x !== label)
  else selected.value = [...selected.value, label]
}

function addInterest(label) {
  const value = String(label || '').trim()
  if (!value) return
  if (!selected.value.includes(value)) selected.value = [...selected.value, value]
}

watch(step, (value) => {
  document.documentElement.classList.toggle('interests-lock', value === 3)
}, { immediate: true })

onUnmounted(() => {
  document.documentElement.classList.remove('interests-lock')
  if (bannerPreview.value) URL.revokeObjectURL(bannerPreview.value)
  if (avatarPreview.value) URL.revokeObjectURL(avatarPreview.value)
})

function onBanner(event) {
  const file = event.target.files && event.target.files[0]
  event.target.value = ''
  if (!file) return
  if (bannerPreview.value) URL.revokeObjectURL(bannerPreview.value)
  bannerFile.value = file
  bannerPreview.value = previewUrl(file)
}

function continueFromAccount() {
  error.value = accountError(form.value)
  if (error.value) return
  step.value = 2
}

function continueFromProfile() {
  const missing = profileSetup.value?.incompleteOpenFields?.() || []
  if (missing.length) {
    error.value = 'Fill in each added field, or remove it, before continuing.'
    return
  }
  error.value = ''
  step.value = 3
}

function onAvatar(event) {
  const file = event.target.files && event.target.files[0]
  event.target.value = ''
  if (!file) return
  if (avatarPreview.value) URL.revokeObjectURL(avatarPreview.value)
  avatarFile.value = file
  avatarPreview.value = previewUrl(file)
}

async function finish() {
  const accountIssue = accountError(form.value)
  if (accountIssue) {
    error.value = accountIssue
    step.value = 1
    return
  }
  const missing = profileSetup.value?.incompleteOpenFields?.() || []
  if (missing.length) {
    error.value = 'Fill in each added field, or remove it, before continuing.'
    step.value = 2
    return
  }
  if (!selected.value.length) {
    error.value = 'Choose at least one interest to continue.'
    return
  }
  error.value = ''
  status.value = 'Creating your profile…'
  saving.value = true
  try {
    const data = await api.signup({
      ...form.value,
      banner: '',
      avatar: '',
      interests: selected.value.map((label) => ({
        label,
        source: presets.value.includes(label) ? 'preset' : 'custom'
      }))
    })
    setToken(data.token)
    status.value = 'Saving photos and links…'
    const media = await applySignupMedia({
      avatarFile: avatarFile.value,
      bannerFile: bannerFile.value,
      form: form.value
    })
    if (!media.avatar || !media.banner) {
      status.value = 'Looking up your photo and company logo…'
      const found = await maybeEnrichSignup({
        avatar: media.avatar,
        banner: media.banner,
        country: splitPhone(form.value.phone).country.iso2 || DEFAULT_COUNTRY.iso2
      })
      enrich.value = {
        photo: media.avatar ? '' : String(found.photo || ''),
        logo: media.banner ? '' : String(found.logo || found.banner || ''),
        banner: media.banner ? '' : String(found.banner || found.logo || '')
      }
      if (enrich.value.photo || enrich.value.banner) {
        step.value = 4
        status.value = ''
        saving.value = false
        return
      }
    }
    router.replace('/login')
  } catch (err) {
    error.value = err.message
    status.value = ''
  } finally {
    saving.value = false
  }
}

async function confirmEnrich() {
  error.value = ''
  saving.value = true
  try {
    const patch = {}
    if (usePhoto.value && enrich.value.photo) patch.avatar = enrich.value.photo
    if (useLogoBanner.value && enrich.value.banner) {
      patch.banner = enrich.value.banner
      if (enrich.value.logo) patch.logo = enrich.value.logo
    }
    if (Object.keys(patch).length) await api.updateMe(patch)
    router.replace('/login')
  } catch (err) {
    error.value = err.message
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <main class="wrap" :class="{ 'wrap-lock': step === 3 }">
    <template v-if="step !== 3">
      <h1>Create your tap-na profile</h1>
    </template>
    <p v-if="error && step !== 3" class="muted">{{ error }}</p>
    <div class="card" :class="{ 'card-lock': step === 3 }">
      <template v-if="step === 1">
        <h2>Account</h2>
        <label>Name</label><input v-model="form.name" />
        <label>Role</label><input v-model="form.role" />
        <label>Company</label><input v-model="form.company" />
        <label>Phone</label>
        <CountryPhoneField v-model="form.phone" />
        <label>Email</label><input v-model="form.email" type="email" />
        <label>Password</label><input v-model="form.password" type="password" />
        <button class="btn block" style="margin-top:16px;" @click="continueFromAccount">Continue</button>
      </template>
      <template v-else-if="step === 2">
        <h2>Profile setup</h2>
        <SignupProfileSetup
          ref="profileSetup"
          :form="form"
          :banner-preview="bannerPreview"
          :avatar-preview="avatarPreview"
          @pick-banner="bannerInput?.click()"
          @pick-avatar="avatarInput?.click()"
        />
        <input ref="bannerInput" type="file" accept="image/*" hidden @change="onBanner" />
        <input ref="avatarInput" type="file" accept="image/*" hidden @change="onAvatar" />
        <div class="row" style="margin-top:16px;">
          <button class="btn secondary" @click="step = 1">Back</button>
          <button class="btn" style="flex:1;" @click="continueFromProfile">Continue</button>
        </div>
      </template>
      <template v-else-if="step === 3">
        <h2>Interests</h2>
        <InterestPicker
          :categories="categories"
          :selected="selected"
          @toggle="toggle"
          @add="addInterest"
        />
        <p v-if="status" class="muted">{{ status }}</p>
        <p v-if="error" class="muted">{{ error }}</p>
        <div class="row interest-actions">
          <button class="btn secondary" :disabled="saving" @click="step = 2">Back</button>
          <button class="btn" style="flex:1;" :disabled="saving" @click="finish">
            {{ saving ? 'Saving…' : 'Finish' }}
          </button>
        </div>
      </template>
      <template v-else>
        <h2>Confirm profile media</h2>
        <p class="muted">We found a photo and/or company logo you can use on your profile.</p>
        <div v-if="enrich.photo" class="enrich-card">
          <img :src="enrich.photo" alt="Suggested profile photo" />
          <label class="row" style="margin-top:8px;">
            <input v-model="usePhoto" type="checkbox" style="width:auto;" />
            Use this profile photo
          </label>
        </div>
        <div v-if="enrich.banner" class="enrich-card" style="margin-top:12px;">
          <img class="enrich-banner" :src="enrich.banner" alt="Suggested company logo banner" />
          <label class="row">
            <input v-model="useLogoBanner" type="checkbox" style="width:auto;" />
            Use the company logo as the profile banner
          </label>
        </div>
        <p v-if="error" class="muted">{{ error }}</p>
        <div class="row" style="margin-top:16px;">
          <button class="btn secondary" :disabled="saving" @click="router.replace('/login')">Skip</button>
          <button class="btn" style="flex:1;" :disabled="saving" @click="confirmEnrich">
            {{ saving ? 'Saving…' : 'Confirm' }}
          </button>
        </div>
      </template>
    </div>
  </main>
</template>
