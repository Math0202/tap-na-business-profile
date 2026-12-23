<script setup>
import { computed, onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import InterestPicker from '../components/InterestPicker.vue'
import { api, setToken } from '../lib/api'

const route = useRoute()
const token = String(route.params.token || '')
const invite = ref(null)
const event = ref(null)
const error = ref('')
const notice = ref('')
const step = ref(1)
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
  x: ''
})
const categories = ref([])
const selected = ref([])
const custom = ref('')

const presets = computed(() => {
  const labels = []
  for (const category of categories.value) {
    for (const label of category.items || []) labels.push(label)
  }
  return labels
})

function toggle(label) {
  if (selected.value.includes(label)) selected.value = selected.value.filter((x) => x !== label)
  else selected.value = [...selected.value, label]
}

function addCustom() {
  const label = custom.value.trim()
  if (!label) return
  if (!selected.value.includes(label)) selected.value = [...selected.value, label]
  custom.value = ''
}

onMounted(async () => {
  try {
    const [inviteData, catalog] = await Promise.all([
      api.invite(token),
      api.interestCatalog()
    ])
    invite.value = inviteData.invite
    event.value = inviteData.event
    categories.value = Array.isArray(catalog.categories) ? catalog.categories : []
    form.value.email = inviteData.invite.email || ''
    form.value.phone = inviteData.invite.phone || ''
    form.value.name = inviteData.invite.name || ''
    form.value.role = inviteData.invite.title || inviteData.invite.role || ''
    form.value.company = inviteData.invite.company || ''
  } catch (err) {
    error.value = err.message
  }
})

async function complete() {
  error.value = ''
  try {
    const data = await api.completeInvite(token, {
      ...form.value,
      interests: selected.value.map((label) => ({
        label,
        source: presets.value.includes(label) ? 'preset' : 'custom'
      }))
    })
    if (data.token) setToken(data.token)
    await api.saveInterests(selected.value.map((label) => ({
      label,
      source: presets.value.includes(label) ? 'preset' : 'custom'
    })))
    notice.value = 'Profile saved. You are registered for this event.'
  } catch (err) {
    if (err.data?.needsLogin) {
      error.value = err.data.error
    } else {
      error.value = err.message
    }
  }
}

async function decline() {
  try {
    await api.declineInvite(token)
    notice.value = 'Invite deleted.'
  } catch (err) {
    error.value = err.message
  }
}
</script>

<template>
  <main class="wrap">
    <h1>Event invite</h1>
    <p v-if="event" class="muted">{{ event.name }} · {{ event.dateLabel }}</p>
    <p v-if="invite?.existingAccount" class="muted">This email already has a tap-na account. Sign in, then complete the invite.</p>
    <p v-if="invite?.conflictReason" class="muted">{{ invite.conflictReason }}. An admin will review this invite.</p>
    <p v-if="error" class="muted">{{ error }}</p>
    <p v-if="notice" class="muted">{{ notice }}</p>
    <div class="card" v-if="invite && !notice">
      <template v-if="invite.existingAccount">
        <p>Sign in with the existing account, then tap complete.</p>
        <p><a href="/login">Sign in</a></p>
        <button class="btn block" @click="complete">Join with current session</button>
      </template>
      <template v-else>
        <div v-if="step === 1">
          <h2>Account</h2>
          <label>Name</label><input v-model="form.name" />
          <label>Role</label><input v-model="form.role" />
          <label>Company</label><input v-model="form.company" />
          <label>Phone</label><input v-model="form.phone" />
          <label>Email</label><input v-model="form.email" />
          <label>Password</label><input v-model="form.password" type="password" />
          <button class="btn block" style="margin-top:16px;" @click="step = 2">Continue</button>
        </div>
        <div v-else-if="step === 2">
          <h2>Profile setup</h2>
          <label>Banner URL</label><input v-model="form.banner" />
          <label>Profile picture URL</label><input v-model="form.avatar" />
          <label>Website</label><input v-model="form.website" />
          <label>LinkedIn</label><input v-model="form.linkedin" />
          <label>Instagram</label><input v-model="form.instagram" />
          <label>Facebook</label><input v-model="form.facebook" />
          <label>X</label><input v-model="form.x" />
          <label>Physical address</label><input v-model="form.address" />
          <div class="row" style="margin-top:16px;">
            <button class="btn secondary" @click="step = 1">Back</button>
            <button class="btn" @click="step = 3">Continue</button>
          </div>
        </div>
        <div v-else>
          <h2>Interests</h2>
          <p class="muted">Pick industries, what you are looking for, and a few icebreakers for event matchmaking.</p>
          <InterestPicker :categories="categories" :selected="selected" @toggle="toggle" />
          <label>Add your own</label>
          <div class="row">
            <input v-model="custom" />
            <button class="btn secondary" type="button" @click="addCustom">Add</button>
          </div>
          <button class="btn block" style="margin-top:16px;" @click="complete">Complete profile</button>
        </div>
      </template>
      <button class="btn secondary" style="margin-top:12px;" @click="decline">Delete this profile invite</button>
    </div>
  </main>
</template>
