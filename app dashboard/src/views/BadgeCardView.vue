<script setup>
import { onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import { api, getToken } from '../lib/api'

const route = useRoute()
const slug = String(route.params.slug || '')
const card = ref(null)
const event = ref(null)
const error = ref('')
const notice = ref('')

onMounted(async () => {
  try {
    const data = await api.badge(slug)
    card.value = data.card
    event.value = data.event
    if (getToken()) {
      const scan = await api.scanBadge(slug)
      card.value = scan.card
      notice.value = scan.card?.personalHidden
        ? 'Added to your leads. Personal details stay hidden until they accept.'
        : 'Connected.'
    }
  } catch (err) {
    error.value = err.message
  }
})
</script>

<template>
  <main class="wrap">
    <p class="muted">Event badge · digital business card</p>
    <p v-if="error" class="muted">{{ error }}</p>
    <div class="card" v-if="card">
      <h1>{{ card.name || 'tap-na badge' }}</h1>
      <p>{{ card.title }} · {{ card.company }}</p>
      <p class="muted">{{ event?.name }}</p>
      <p v-if="card.personalHidden" class="muted">Phone and email stay hidden until this person accepts your connect request.</p>
      <p v-else>{{ card.phone }} {{ card.email }}</p>
      <p v-if="notice" class="muted">{{ notice }}</p>
      <p v-if="!getToken()"><a class="btn block" href="/login" style="margin-top:16px;text-decoration:none;">Login to add this lead</a></p>
    </div>
  </main>
</template>
