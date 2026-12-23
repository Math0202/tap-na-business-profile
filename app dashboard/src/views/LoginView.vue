<script setup>
import { ref } from 'vue'
import { api, setToken } from '../lib/api'

const identifier = ref('')
const password = ref('')
const error = ref('')
const done = ref(false)

async function submit() {
  error.value = ''
  try {
    const data = await api.login(identifier.value, password.value)
    setToken(data.token)
    done.value = true
  } catch (err) {
    error.value = err.message
  }
}
</script>

<template>
  <main class="wrap">
    <h1>Sign in</h1>
    <div class="card">
      <label>Email or phone</label>
      <input v-model="identifier" />
      <label>Password</label>
      <input v-model="password" type="password" />
      <p v-if="error" class="muted">{{ error }}</p>
      <p v-if="done" class="muted">Signed in. Open the Tap-na app to continue.</p>
      <button class="btn" style="margin-top:16px;" @click="submit">Sign in</button>
    </div>
  </main>
</template>
