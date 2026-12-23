<script setup>
import { computed, ref, watch } from 'vue'
import {
  DEFAULT_COUNTRY,
  composePhone,
  searchCountryDialCodes,
  splitPhone
} from '../lib/countryDialCodes'

const props = defineProps({
  modelValue: { type: String, default: '' }
})
const emit = defineEmits(['update:modelValue'])

const country = ref(DEFAULT_COUNTRY)
const local = ref('')
const open = ref(false)
const query = ref('')
const results = computed(() => searchCountryDialCodes(query.value))

function applyIncoming(value) {
  const split = splitPhone(value)
  country.value = split.country || DEFAULT_COUNTRY
  local.value = split.local
}

applyIncoming(props.modelValue)

watch(
  () => props.modelValue,
  (value) => {
    if (composePhone(country.value.dialCode, local.value) === String(value || '')) return
    applyIncoming(value)
  }
)

function emitPhone() {
  emit('update:modelValue', composePhone(country.value.dialCode, local.value))
}

function pick(next) {
  country.value = next
  open.value = false
  query.value = ''
  emitPhone()
}

function onLocal(event) {
  local.value = String(event.target.value || '').replace(/\D/g, '')
  emitPhone()
}
</script>

<template>
  <div class="phone-row">
    <button type="button" class="country-btn" @click="open = !open">
      <span>{{ country.flag }}</span>
      <strong>{{ country.dialCode }}</strong>
      <span class="muted">▾</span>
    </button>
    <input
      :value="local"
      inputmode="numeric"
      autocomplete="tel-national"
      placeholder="81 234 5678"
      @input="onLocal"
    />
  </div>
  <div v-if="open" class="country-menu">
    <input v-model="query" placeholder="Search country or code" />
    <button
      v-for="item in results"
      :key="item.iso2 + item.dialCode"
      type="button"
      class="country-option"
      :class="{ on: item.iso2 === country.iso2 }"
      @click="pick(item)"
    >
      <span>{{ item.flag }} {{ item.name }}</span>
      <strong>{{ item.dialCode }}</strong>
    </button>
  </div>
</template>
