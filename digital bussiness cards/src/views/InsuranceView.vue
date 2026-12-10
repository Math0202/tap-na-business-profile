<script setup>
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute, RouterLink } from 'vue-router'
import { apiLogCardEvent, apiResolveCard, apiSubmitInsuranceQuote } from '../lib/api'
import { isLoggedIn, isTableBusiness, loadProfile, setViewedProfile } from '../lib/profileStore'
import { personalPagePath } from '../lib/profilePaths'
import {
  INSURANCE_CATEGORIES,
  INSURANCE_FALLBACK_LOGO,
  findInsuranceProduct,
  insuranceEnabled,
  insuranceProductsForCategory
} from '../lib/insurance'

const route = useRoute()
const loading = ref(true)
const submitting = ref(false)
const submitted = ref(false)
const errorNote = ref('')
const profile = ref(null)

const categoryId = ref('personal')
const productId = ref('five_star_plus')
const firstName = ref('')
const surname = ref('')
const email = ref('')
const phone = ref('')
const idNumber = ref('')
const employer = ref('')
const occupation = ref('')
const message = ref('')

const slug = computed(() => String(route.params.serial || profile.value?.shareSlug || '').trim())
const available = computed(() => insuranceEnabled(profile.value) || insuranceEnabled({ shareSlug: slug.value }))
const isOwner = computed(() => {
  if (!isLoggedIn() || !profile.value) return false
  const mine = loadProfile()
  const myId = String(mine.remoteProfileId || '').trim()
  const theirId = String(profile.value.remoteProfileId || profile.value.id || '').trim()
  if (myId && theirId && myId === theirId) return true
  const mySlug = String(mine.shareSlug || '').trim().toLowerCase()
  return !!(mySlug && slug.value && mySlug === slug.value.toLowerCase())
})
const showPage = computed(() => available.value)
const backTo = computed(() => {
  if (!slug.value) return isTableBusiness(profile.value) ? '/business' : '/me'
  return personalPagePath(slug.value)
})

const categoryProducts = computed(() => insuranceProductsForCategory(categoryId.value))
const selectedProduct = computed(() => findInsuranceProduct(productId.value))
const productLogo = computed(
  () => selectedProduct.value?.logo || INSURANCE_FALLBACK_LOGO
)
const logoOnDark = computed(() => selectedProduct.value?.logoOnDark === true)
const profileId = computed(() =>
  String(profile.value?.remoteProfileId || profile.value?.id || '').trim()
)

watch(categoryId, (next) => {
  const list = insuranceProductsForCategory(next)
  if (!list.some((p) => p.id === productId.value)) {
    productId.value = list[0]?.id || ''
  }
})

function resetForm() {
  firstName.value = ''
  surname.value = ''
  email.value = ''
  phone.value = ''
  idNumber.value = ''
  employer.value = ''
  occupation.value = ''
  message.value = ''
  submitted.value = false
  errorNote.value = ''
}

async function load() {
  loading.value = true
  errorNote.value = ''
  submitted.value = false
  const code = String(route.params.serial || '').trim()
  try {
    if (!code) {
      const mine = loadProfile()
      profile.value = mine
      return
    }
    const remote = await apiResolveCard(code)
    if (!remote?.profile) {
      profile.value = { shareSlug: code }
      return
    }
    const next = { ...remote.profile, shareSlug: remote.card?.slug || code }
    profile.value = next
    setViewedProfile(next)
  } catch {
    profile.value = { shareSlug: code }
  } finally {
    loading.value = false
  }
}

let insuranceVisitLogged = false

function logInsurance(action) {
  const code = slug.value
  if (!code || isOwner.value) return
  apiLogCardEvent(code, action, '').catch?.(() => {})
}

watch(
  () => [loading.value, available.value, slug.value, isOwner.value],
  () => {
    if (loading.value || !available.value || !slug.value || isOwner.value) return
    if (insuranceVisitLogged) return
    insuranceVisitLogged = true
    logInsurance('click:insurance')
  }
)

watch(
  () => route.params.serial,
  () => {
    insuranceVisitLogged = false
    resetForm()
    load()
  }
)

async function submitQuote() {
  if (submitting.value || !available.value) return
  errorNote.value = ''
  const product = selectedProduct.value
  if (!product) {
    errorNote.value = 'Select a product for your quote.'
    return
  }
  const payload = {
    category: categoryId.value,
    productId: product.id,
    productLabel: product.label,
    firstName: firstName.value.trim(),
    surname: surname.value.trim(),
    email: email.value.trim(),
    phone: phone.value.trim(),
    idNumber: idNumber.value.trim(),
    employer: employer.value.trim(),
    occupation: occupation.value.trim(),
    message: message.value.trim()
  }
  if (!payload.firstName) {
    errorNote.value = 'First name is required.'
    return
  }
  if (!payload.surname) {
    errorNote.value = 'Surname is required.'
    return
  }
  if (!payload.email) {
    errorNote.value = 'Email address is required.'
    return
  }
  if (!payload.phone) {
    errorNote.value = 'Phone number is required.'
    return
  }
  if (!payload.message) {
    errorNote.value = 'Please write a message.'
    return
  }
  if (!profileId.value) {
    errorNote.value = 'This card is not available for quotes right now.'
    return
  }
  submitting.value = true
  try {
    const res = await apiSubmitInsuranceQuote(profileId.value, payload)
    if (!res?.ok) {
      errorNote.value = res?.error || 'Could not send your quote request.'
      return
    }
    submitted.value = true
    logInsurance('click:insurance_quote')
  } catch {
    errorNote.value = 'Could not send your quote request.'
  } finally {
    submitting.value = false
  }
}

onMounted(load)
</script>

<template>
  <main class="w-full max-w-md min-h-screen mx-auto flex flex-col relative px-5 pt-6 pb-32">
    <RouterLink :to="backTo" class="inline-flex items-center gap-1 text-xs font-semibold text-gray-400 hover:text-white mb-4 no-underline">
      <span class="material-symbols-outlined text-[16px]">arrow_back</span>
      Profile
    </RouterLink>

    <p v-if="loading" class="text-sm text-gray-400">Loading insurance…</p>

    <template v-else-if="!showPage">
      <h1 class="text-2xl font-bold tracking-tight">Insurance</h1>
      <p class="text-sm text-gray-400 mt-2">Insurance quotes are not available on this card.</p>
    </template>

    <template v-else>
      <img
        src="/msti/msi.png"
        alt="Momentum Short-Term Insurance"
        class="w-full rounded-2xl object-cover max-h-48"
      >

      <h1 class="text-2xl font-bold tracking-tight mt-5">Get a quote</h1>
      <p class="text-sm text-gray-400 mt-2">
        Simply complete the form below to receive a quote for Momentum Short-Term Insurance.
      </p>

      <div
        class="mt-5 rounded-2xl px-4 py-5 flex items-center justify-center min-h-[96px]"
        :class="logoOnDark ? 'bg-[#c8102e]' : 'card-item-bg'"
      >
        <img
          :src="productLogo"
          :alt="selectedProduct?.label || 'Momentum product'"
          class="max-h-16 max-w-[220px] w-auto object-contain"
        >
      </div>

      <form class="mt-6 space-y-3" @submit.prevent="submitQuote">
        <label class="block min-w-0">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Product category *</span>
          <select v-model="categoryId" class="finance-input mt-1" required>
            <option v-for="cat in INSURANCE_CATEGORIES" :key="cat.id" :value="cat.id">
              {{ cat.label }}
            </option>
          </select>
        </label>

        <label class="block min-w-0">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Select a product for your quote *</span>
          <select v-model="productId" class="finance-input mt-1" required>
            <option v-for="item in categoryProducts" :key="item.id" :value="item.id">
              {{ item.label }}
            </option>
          </select>
        </label>

        <div class="grid grid-cols-2 gap-3">
          <label class="block min-w-0">
            <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">First Name *</span>
            <input v-model="firstName" type="text" autocomplete="given-name" class="finance-input mt-1" required>
          </label>
          <label class="block min-w-0">
            <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Surname *</span>
            <input v-model="surname" type="text" autocomplete="family-name" class="finance-input mt-1" required>
          </label>
        </div>

        <label class="block min-w-0">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Email address *</span>
          <input v-model="email" type="email" autocomplete="email" class="finance-input mt-1" required>
        </label>

        <label class="block min-w-0">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Phone number *</span>
          <input v-model="phone" type="tel" autocomplete="tel" class="finance-input mt-1" required>
        </label>

        <label class="block min-w-0">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">ID number</span>
          <input v-model="idNumber" type="text" autocomplete="off" class="finance-input mt-1">
        </label>

        <label class="block min-w-0">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Employer</span>
          <input v-model="employer" type="text" autocomplete="organization" class="finance-input mt-1">
        </label>

        <label class="block min-w-0">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Occupation</span>
          <input v-model="occupation" type="text" autocomplete="organization-title" class="finance-input mt-1">
        </label>

        <label class="block min-w-0">
          <span class="text-xs font-semibold uppercase tracking-wide text-gray-400">Write a message *</span>
          <textarea v-model="message" rows="4" class="finance-input mt-1" required></textarea>
        </label>

        <p v-if="submitted" class="text-sm text-emerald-400 text-center">
          Thank you. Your quote request has been sent. We will be in touch.
        </p>
        <p v-else-if="errorNote" class="text-sm text-rose-400 text-center">{{ errorNote }}</p>

        <button
          v-if="!submitted"
          type="submit"
          class="w-full py-3 rounded-full bg-white text-black text-sm font-bold disabled:opacity-50"
          :disabled="submitting"
        >
          {{ submitting ? 'Sending…' : 'Submit' }}
        </button>
        <button
          v-else
          type="button"
          class="w-full py-3 rounded-full border border-[var(--border-strong)] text-sm font-bold"
          @click="resetForm"
        >
          Send another quote
        </button>
      </form>
    </template>

    <div class="mt-10 flex justify-center">
      <img
        src="/msti/MSTI-Logo-Primary.png"
        alt="Momentum Short-Term Insurance"
        class="h-8 w-auto object-contain"
      >
    </div>
  </main>
</template>
