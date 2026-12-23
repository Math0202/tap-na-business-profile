<script setup>
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import InterestPicker from '../components/InterestPicker.vue'
import { api, setToken } from '../lib/api'

const router = useRouter()
const step = ref(1)
const error = ref('')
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
})

async function finish() {
  error.value = ''
  try {
    const data = await api.signup({
      ...form.value,
      interests: selected.value.map((label) => ({
        label,
        source: presets.value.includes(label) ? 'preset' : 'custom'
      }))
    })
    setToken(data.token)
    router.replace('/login')
  } catch (err) {
    error.value = err.message
  }
}
</script>

<template>
  <main class="wrap" :class="{ 'wrap-lock': step === 3 }">
    <template v-if="step !== 3">
      <h1>Create your tap-na profile</h1>
      <p class="muted">This app signup does not change NFC card claiming on tapnam.com.</p>
    </template>
    <div class="card" :class="{ 'card-lock': step === 3 }">
      <template v-if="step === 1">
        <h2>Account</h2>
        <label>Name</label><input v-model="form.name" />
        <label>Role</label><input v-model="form.role" />
        <label>Company</label><input v-model="form.company" />
        <label>Phone</label><input v-model="form.phone" />
        <label>Email</label><input v-model="form.email" type="email" />
        <label>Password</label><input v-model="form.password" type="password" />
        <button class="btn block" style="margin-top:16px;" @click="step = 2">Continue</button>
      </template>
      <template v-else-if="step === 2">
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
          <button class="btn" style="flex:1;" @click="step = 3">Continue</button>
        </div>
      </template>
      <template v-else>
        <h2>Interests</h2>
        <InterestPicker
          :categories="categories"
          :selected="selected"
          @toggle="toggle"
          @add="addInterest"
        />
        <p v-if="error" class="muted">{{ error }}</p>
        <div class="row interest-actions">
          <button class="btn secondary" @click="step = 2">Back</button>
          <button class="btn" style="flex:1;" @click="finish">Finish</button>
        </div>
      </template>
    </div>
  </main>
</template>
