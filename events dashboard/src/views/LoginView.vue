<script setup>
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import { loginOrganizer, loginStaff } from '../lib/api'

const router = useRouter()
const email = ref('')
const password = ref('')
const mode = ref('staff')
const error = ref('')
const busy = ref(false)

async function submit() {
  error.value = ''
  busy.value = true
  try {
    if (mode.value === 'staff') await loginStaff(email.value, password.value)
    else await loginOrganizer(email.value, password.value)
    router.replace('/admin')
  } catch (err) {
    error.value = err.message || 'Login failed'
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <main class="wrap" style="max-width:420px;padding-top:80px;">
    <h1>Events admin</h1>
    <p class="muted">Staff and invited organizers manage events here. Cards and the current admin stay on their existing hosts.</p>
    <div class="card">
      <div class="row" style="margin-bottom:12px;">
        <button class="btn" :class="{ secondary: mode !== 'staff' }" type="button" @click="mode = 'staff'">Staff</button>
        <button class="btn" :class="{ secondary: mode !== 'organizer' }" type="button" @click="mode = 'organizer'">Organizer</button>
      </div>
      <label>Email</label>
      <input v-model="email" type="email" autocomplete="username" />
      <label>Password</label>
      <input v-model="password" type="password" autocomplete="current-password" />
      <p v-if="error" class="muted">{{ error }}</p>
      <button class="btn" style="margin-top:16px;" :disabled="busy" @click="submit">Sign in</button>
    </div>
  </main>
</template>
