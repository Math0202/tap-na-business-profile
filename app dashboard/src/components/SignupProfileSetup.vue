<script setup>
import { computed, ref } from 'vue'
import BrandIcon from './BrandIcon.vue'

const props = defineProps({
  form: { type: Object, required: true },
  bannerPreview: { type: String, default: '' },
  avatarPreview: { type: String, default: '' }
})
const emit = defineEmits(['pick-banner', 'pick-avatar'])

const opened = ref({})
const addFields = [
  { key: 'website', label: 'Website', icon: 'website' },
  { key: 'address', label: 'Physical address', icon: 'address' },
  { key: 'linkedin', label: 'LinkedIn', icon: 'linkedin' },
  { key: 'instagram', label: 'Instagram', icon: 'instagram' },
  { key: 'facebook', label: 'Facebook', icon: 'facebook' },
  { key: 'x', label: 'X', icon: 'x' },
  { key: 'youtube', label: 'YouTube', icon: 'youtube' },
  { key: 'tiktok', label: 'TikTok', icon: 'tiktok' }
]

function filled(key) {
  return String(props.form[key] || '').trim().length > 0
}

function shown(key) {
  return filled(key) || !!opened.value[key]
}

const emptyFields = computed(() => addFields.filter((field) => !shown(field.key)))

function openField(key) {
  opened.value = { ...opened.value, [key]: true }
}

function clearField(key) {
  props.form[key] = ''
  const next = { ...opened.value }
  delete next[key]
  opened.value = next
}

function incompleteOpenFields() {
  return addFields.filter((field) => shown(field.key) && !filled(field.key))
}

defineExpose({ incompleteOpenFields })
</script>

<template>
  <div class="signup-hero">
    <button type="button" class="signup-banner" @click="emit('pick-banner')">
      <img v-if="bannerPreview" :src="bannerPreview" alt="Banner preview" />
      <span v-else class="signup-banner-empty">Add banner</span>
      <span v-if="bannerPreview" class="signup-banner-change">Change banner</span>
    </button>
    <div class="signup-avatar-wrap">
      <button type="button" class="signup-avatar" @click="emit('pick-avatar')">
        <img v-if="avatarPreview" :src="avatarPreview" alt="Profile photo preview" />
        <span v-else>Photo</span>
      </button>
      <button type="button" class="btn secondary signup-photo-btn" @click="emit('pick-avatar')">
        {{ avatarPreview ? 'Change profile photo' : 'Add profile photo' }}
      </button>
    </div>
  </div>

  <div v-for="field in addFields" :key="field.key">
    <div v-if="shown(field.key)" class="add-field-open">
      <label>{{ field.label }}</label>
      <div class="add-field-row">
        <span class="add-field-icon"><BrandIcon :name="field.icon" /></span>
        <input v-model="form[field.key]" :placeholder="field.label" />
        <button type="button" class="btn secondary" @click="clearField(field.key)">Remove</button>
      </div>
    </div>
  </div>

  <div v-if="emptyFields.length" class="add-grid">
    <p class="add-label">Add</p>
    <button
      v-for="field in emptyFields"
      :key="'add-' + field.key"
      type="button"
      class="add-chip"
      @click="openField(field.key)"
    >
      <span class="add-chip-label">
        <BrandIcon :name="field.icon" />
        {{ field.label }}
      </span>
      <span>+</span>
    </button>
  </div>
</template>
