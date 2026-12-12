<script setup>
import { onMounted, ref } from 'vue'
import {
  apiApplyBrandKit,
  apiGetBrandKit,
  apiImportBrandKit,
  apiPatchBrandTheme,
  ensureApiSession
} from '../lib/api'

const emit = defineEmits(['applied', 'theme'])

const domainInput = ref('')
const domain = ref('')
const status = ref('idle')
const kit = ref(null)
const theme = ref({ accent: '#18181b', onAccent: '#ffffff' })
const cdnLogo = ref('')
const error = ref('')
const applying = ref(false)
let run = null

onMounted(async () => {
  await ensureApiSession()
  try {
    const res = await apiGetBrandKit()
    const body = res?.data || res
    if (res?.ok && body?.kit) {
      kit.value = body.kit
      domain.value = body.domain || body.kit.domain || ''
      domainInput.value = domain.value
      theme.value = body.theme || theme.value
      status.value = 'ready'
      emit('theme', theme.value)
    }
  } catch {
    /* ignore */
  }
})

async function importBrand(event) {
  event?.preventDefault?.()
  const next = domainInput.value.trim().toLowerCase().replace(/^https?:\/\//, '').replace(/\/.*$/, '')
  if (!next.includes('.')) {
    error.value = 'Enter a domain like company.com'
    return
  }
  run?.abort?.()
  run = new AbortController()
  domain.value = next
  status.value = 'loading'
  error.value = ''
  kit.value = null
  cdnLogo.value = ''
  try {
    await ensureApiSession()
    let deadline = 0
    let retryAfter = 0
    do {
      if (retryAfter > 0) {
        await wait(retryAfter, run.signal)
      }
      const res = await apiImportBrandKit(next)
      if (run.signal.aborted) return
      const body = res?.data || res || {}
      if (body.status === 'pending') {
        status.value = 'pending'
        deadline ||= Date.now() + (Number(body.expiresIn) || 120) * 1000
        retryAfter = Number(body.retryAfter) || 30
        continue
      }
      if (body.status === 'ready' && body.kit) {
        kit.value = body.kit
        theme.value = body.theme || pickTheme(body.kit)
        status.value = 'ready'
        emit('theme', theme.value)
        return
      }
      status.value = body.status === 'not_found' ? 'not_found' : 'error'
      cdnLogo.value = body.cdnLogo || ''
      error.value = body.error || res?.error || ''
      return
    } while (Date.now() + retryAfter * 1000 < deadline)
    status.value = 'error'
  } catch (err) {
    if (!run.signal.aborted) {
      status.value = 'error'
      error.value = err?.message || 'Import failed'
    }
  }
}

function wait(seconds, signal) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(resolve, seconds * 1000)
    signal.addEventListener('abort', () => {
      clearTimeout(timer)
      reject(signal.reason)
    })
  })
}

function pickTheme(nextKit) {
  return nextKit?.theme || { accent: '#18181b', onAccent: '#ffffff' }
}

async function applyKit() {
  applying.value = true
  error.value = ''
  try {
    await ensureApiSession()
    const res = await apiApplyBrandKit({ overwriteBio: false })
    const body = res?.data || res
    if (!res?.ok) throw new Error(res?.error || 'Could not apply brand kit')
    emit('applied', body)
    if (body?.theme) {
      theme.value = body.theme
      emit('theme', body.theme)
    }
  } catch (err) {
    error.value = err?.message || 'Apply failed'
  } finally {
    applying.value = false
  }
}

async function pickColor(hex) {
  try {
    await ensureApiSession()
    const res = await apiPatchBrandTheme(hex)
    const body = res?.data || res
    if (body?.theme) {
      theme.value = body.theme
      emit('theme', body.theme)
    }
  } catch (err) {
    error.value = err?.message || 'Could not save accent'
  }
}

async function clearAccent() {
  await pickColor(null)
}
</script>

<template>
  <section class="rounded-2xl border border-[var(--border)] bg-[var(--bg-elevated)] p-4 space-y-3">
    <div>
      <h3 class="text-sm font-semibold text-[var(--text)]">Brand kit</h3>
      <p class="text-xs text-[var(--text-muted)] mt-0.5">
        Import logo, wordmark, banner, colors, and a short about from your company domain.
      </p>
    </div>

    <form class="flex gap-2" @submit="importBrand">
      <input
        v-model="domainInput"
        type="text"
        class="field-input flex-1 !h-11 rounded-xl px-3 bg-[var(--field-bg)] border border-[var(--border)]"
        placeholder="company.com"
        aria-label="Company domain"
      >
      <button
        type="submit"
        class="rounded-xl px-4 text-sm font-semibold bg-[var(--brand-accent,#fff)] text-[var(--brand-on-accent,#111)]"
      >
        Import
      </button>
    </form>

    <div
      v-if="status === 'loading' || status === 'pending'"
      class="h-36 animate-pulse rounded-xl bg-[var(--card)]"
      aria-hidden="true"
    />

    <div
      v-if="status === 'not_found' || status === 'error'"
      class="flex items-center gap-3 rounded-xl border border-[var(--border)] p-3"
    >
      <img
        v-if="cdnLogo"
        :src="cdnLogo"
        :alt="`${domain} logo`"
        class="h-10 w-10 rounded-lg object-contain bg-white"
        width="40"
        height="40"
      >
      <div class="text-sm text-[var(--text-secondary)]">
        <p>No full brand kit for {{ domain || 'this domain' }}. Using the Logo.dev CDN logo and default theme.</p>
        <p v-if="error" class="text-xs text-red-300 mt-1">{{ error }}</p>
      </div>
    </div>

    <div v-if="status === 'ready' && kit" class="space-y-3 rounded-xl border border-[var(--border)] p-3">
      <div class="flex items-start justify-between gap-3">
        <div class="min-w-0">
          <p class="text-sm font-semibold truncate">{{ kit.name }}</p>
          <p class="text-xs text-[var(--text-muted)] truncate">{{ kit.domain }}</p>
        </div>
        <button
          type="button"
          class="shrink-0 rounded-full px-3 h-8 text-xs font-semibold bg-[var(--brand-accent,#fff)] text-[var(--brand-on-accent,#111)] disabled:opacity-50"
          :disabled="applying"
          @click="applyKit"
        >
          {{ applying ? 'Applying…' : 'Apply to card' }}
        </button>
      </div>

      <p v-if="kit.about" class="text-sm text-[var(--text-secondary)] leading-relaxed">
        {{ kit.about }}
      </p>

      <div class="grid grid-cols-2 gap-3">
        <div class="flex h-20 items-center justify-center rounded-lg bg-white ring-1 ring-black/5">
          <img
            v-if="kit.logo?.url"
            :src="kit.logo.url"
            :alt="`${kit.name} logo`"
            class="h-10 w-10 object-contain"
          >
        </div>
        <div
          v-if="kit.brandmark?.url"
          class="flex h-20 items-center justify-center rounded-lg bg-white px-3 ring-1 ring-black/5"
        >
          <img
            :src="kit.brandmark.url"
            :alt="`${kit.name} wordmark`"
            class="h-6 w-auto max-w-full object-contain"
          >
        </div>
      </div>

      <img
        v-if="kit.banners?.[0]?.url"
        :src="kit.banners[0].url"
        :alt="`${kit.name} banner`"
        class="aspect-[1.91/1] w-full rounded-lg object-cover"
      >

      <div class="flex gap-2 flex-wrap items-center">
        <button
          v-for="hex in kit.colors || []"
          :key="hex"
          type="button"
          class="h-8 w-8 rounded-md ring-1 ring-inset ring-black/10"
          :style="{ backgroundColor: hex }"
          :title="hex"
          @click="pickColor(hex)"
        />
        <button type="button" class="text-[11px] text-[var(--text-muted)] underline" @click="clearAccent">
          Reset accent
        </button>
      </div>
      <p class="text-[11px] text-[var(--text-muted)]">
        Accent {{ theme.accent }} · tap a color to override (your pick wins over the brand kit).
      </p>
    </div>
  </section>
</template>
