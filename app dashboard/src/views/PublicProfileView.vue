<script setup>
import { computed, onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import { api } from '../lib/api'

const route = useRoute()
const slug = String(route.params.slug || '')
const profile = ref(null)
const error = ref('')

const links = computed(() => {
  const row = profile.value
  if (!row) return []
  return [
    ['Website', row.website],
    ['LinkedIn', row.linkedin],
    ['Instagram', row.instagram],
    ['Facebook', row.facebook],
    ['X', row.x],
    ['YouTube', row.youtube],
    ['TikTok', row.tiktok],
    ['WhatsApp', row.whatsapp],
    ['Phone', row.phone],
    ['Email', row.email]
  ].filter((item) => String(item[1] || '').trim())
})

onMounted(async () => {
  try {
    const data = await api.publicProfile(slug)
    profile.value = data.profile
  } catch (err) {
    error.value = err.message
  }
})
</script>

<template>
  <main class="wrap">
    <p class="muted">Digital business card</p>
    <p v-if="error" class="muted">{{ error }}</p>
    <div class="card" v-if="profile">
      <img
        v-if="profile.banner"
        class="profile-banner"
        :src="profile.banner"
        alt=""
      />
      <img
        v-if="profile.avatar"
        class="profile-avatar"
        :src="profile.avatar"
        alt=""
      />
      <h1>{{ profile.name || 'tap-na profile' }}</h1>
      <p>{{ profile.title }}<span v-if="profile.title && profile.company"> · </span>{{ profile.company }}</p>
      <p v-if="profile.bio" class="muted">{{ profile.bio }}</p>
      <p v-if="profile.address" class="muted">{{ profile.address }}</p>
      <p v-for="item in links" :key="item[0]">
        <a :href="item[1].startsWith('http') || item[1].includes('@') || item[1].startsWith('+') ? (item[0] === 'Email' ? `mailto:${item[1]}` : item[0] === 'Phone' || item[0] === 'WhatsApp' ? `tel:${item[1]}` : item[1]) : `https://${item[1]}`">{{ item[0] }}</a>
      </p>
      <p v-if="profile.cardProfileUrl">
        <a class="btn block" :href="profile.cardProfileUrl" style="margin-top:16px;text-decoration:none;">Open NFC card profile</a>
      </p>
    </div>
  </main>
</template>
