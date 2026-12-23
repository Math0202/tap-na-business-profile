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
    <h1>Login</h1>
    <p class="muted">Sign in to open event badges and invites.</p>
    <label>Email or phone</label>
    <input v-model="identifier" autocomplete="username" />
    <label>Password</label>
    <input v-model="password" type="password" autocomplete="current-password" />
    <p v-if="error" class="muted">{{ error }}</p>
    <p v-if="done" class="muted">Signed in. Open the Tap-na app to continue.</p>
    <button class="btn block" style="margin-top:16px;" @click="submit">Login</button>
    <a class="btn secondary block" href="/signup" style="margin-top:12px;text-decoration:none;">Sign-up</a>
  </main>
</template>

