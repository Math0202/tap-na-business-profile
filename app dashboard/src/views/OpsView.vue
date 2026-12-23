<script setup>
import { ref } from 'vue'
import { api, setToken } from '../lib/api'

const email = ref('')
const password = ref('')
const error = ref('')
const data = ref(null)

async function load() {
  error.value = ''
  try {
    const login = await api.staffLogin(email.value, password.value)
    setToken(login.accessToken)
    data.value = await api.activity()
  } catch (err) {
    error.value = err.message
  }
}
</script>

<template>
  <main class="wrap" style="max-width:900px;">
    <h1>App activity</h1>
    <p class="muted">Usage, user logs, and event activity. Current card admin stays on admin.tapnam.com.</p>
    <div class="card" v-if="!data">
      <label>Staff email</label><input v-model="email" />
      <label>Password</label><input v-model="password" type="password" />
      <p v-if="error" class="muted">{{ error }}</p>
      <button class="btn" style="margin-top:12px;" @click="load">Load logs</button>
    </div>
    <div v-else>
      <div class="card" style="margin-bottom:12px;">
        <h3>App logs</h3>
        <p v-for="row in data.appActivity" :key="row.id" class="muted">{{ row.created_at }} · {{ row.action }} · {{ row.detail }}</p>
      </div>
      <div class="card">
        <h3>Event logs</h3>
        <p v-for="row in data.eventActivity" :key="row.id" class="muted">{{ row.created_at }} · {{ row.action }} · {{ row.detail }}</p>
      </div>
    </div>
  </main>
</template>
