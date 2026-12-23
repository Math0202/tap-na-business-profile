<script setup>
import { computed, reactive, ref } from 'vue'

const props = defineProps({
  categories: { type: Array, default: () => [] },
  selected: { type: Array, default: () => [] }
})
const emit = defineEmits(['toggle', 'add'])

const query = ref('')
const expanded = reactive({})
const previewCount = 10

const visibleCategories = computed(() =>
  props.categories.filter((category) => {
    const id = String(category.id || '')
    const label = String(category.label || '').toLowerCase()
    return id !== 'cat_intent' && label !== 'looking for'
  })
)

const catalogLabels = computed(() => {
  const labels = new Set()
  for (const category of visibleCategories.value) {
    for (const label of category.items || []) labels.add(String(label).toLowerCase())
  }
  return labels
})

const trimmedQuery = computed(() => query.value.trim())

const exactMatch = computed(() => {
  const q = trimmedQuery.value.toLowerCase()
  if (!q) return false
  if (props.selected.some((label) => String(label).toLowerCase() === q)) return true
  return catalogLabels.value.has(q)
})

const canAddQuery = computed(() => Boolean(trimmedQuery.value) && !exactMatch.value)

const filtered = computed(() => {
  const q = trimmedQuery.value.toLowerCase()
  return visibleCategories.value
    .map((category) => ({
      ...category,
      items: (category.items || []).filter((label) =>
        !q ? true : String(label).toLowerCase().includes(q)
      )
    }))
    .filter((category) => category.items.length)
})

function categoryKey(category) {
  return category.id || category.label
}

function shownItems(category) {
  const items = category.items || []
  if (trimmedQuery.value || expanded[categoryKey(category)] || items.length <= previewCount) {
    return items
  }
  const preview = items.slice(0, previewCount)
  for (const label of items) {
    if (props.selected.includes(label) && !preview.includes(label)) preview.push(label)
  }
  return preview
}

function canExpand(category) {
  return !trimmedQuery.value && (category.items || []).length > previewCount
}

function toggleExpanded(category) {
  const key = categoryKey(category)
  expanded[key] = !expanded[key]
}

function addQuery() {
  const label = trimmedQuery.value
  if (!label) return
  emit('add', label)
  query.value = ''
}
</script>

<template>
  <div class="interest-picker">
    <input
      v-model="query"
      class="interest-search"
      type="search"
      placeholder="Search or add an interest"
      @keydown.enter.prevent="canAddQuery && addQuery()"
    />
    <button
      v-if="canAddQuery"
      class="btn secondary add-interest"
      type="button"
      @click="addQuery"
    >Add “{{ trimmedQuery }}”</button>
    <section class="selected-float">
      <h3>Selected interests</h3>
      <p v-if="!selected.length" class="interest-hint">Tap interests below to add them here.</p>
      <div v-else class="chips">
        <span
          v-for="label in selected"
          :key="label"
          class="chip on selected-chip"
        >
          {{ label }}
          <button
            type="button"
            class="chip-remove"
            :aria-label="'Remove ' + label"
            @click="emit('toggle', label)"
          >×</button>
        </span>
      </div>
    </section>
    <div class="interest-scroll">
      <section
        v-for="category in filtered"
        :key="categoryKey(category)"
        class="interest-group"
      >
        <div class="interest-group-head">
          <h3>{{ category.label }}</h3>
          <button
            v-if="canExpand(category)"
            class="view-all"
            type="button"
            @click="toggleExpanded(category)"
          >{{ expanded[categoryKey(category)] ? 'Show less' : 'View all' }}</button>
        </div>
        <p v-if="category.hint" class="interest-hint">{{ category.hint }}</p>
        <div class="chips">
          <button
            v-for="label in shownItems(category)"
            :key="label"
            type="button"
            class="chip"
            :class="{ on: selected.includes(label) }"
            @click="emit('toggle', label)"
          >{{ label }}</button>
        </div>
      </section>
    </div>
  </div>
</template>
