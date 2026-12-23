<script setup>
import { computed, ref } from 'vue'

const props = defineProps({
  categories: { type: Array, default: () => [] },
  selected: { type: Array, default: () => [] }
})
const emit = defineEmits(['toggle'])

const query = ref('')

const catalogLabels = computed(() => {
  const labels = new Set()
  for (const category of props.categories) {
    for (const label of category.items || []) labels.add(label)
  }
  return labels
})

const extras = computed(() =>
  props.selected.filter((label) => !catalogLabels.value.has(label))
)

const filtered = computed(() => {
  const q = query.value.trim().toLowerCase()
  return props.categories
    .map((category) => ({
      ...category,
      items: (category.items || []).filter((label) =>
        !q ? true : String(label).toLowerCase().includes(q)
      )
    }))
    .filter((category) => category.items.length)
})
</script>

<template>
  <div>
    <input
      v-model="query"
      class="interest-search"
      type="search"
      placeholder="Search interests"
    />
    <p class="selected-count">{{ selected.length }} selected</p>
    <section v-if="extras.length" class="interest-group">
      <h3>Your interests</h3>
      <div class="chips">
        <button
          v-for="label in extras"
          :key="label"
          type="button"
          class="chip"
          :class="{ on: selected.includes(label) }"
          @click="emit('toggle', label)"
        >{{ label }}</button>
      </div>
    </section>
    <section
      v-for="category in filtered"
      :key="category.id || category.label"
      class="interest-group"
    >
      <h3>{{ category.label }}</h3>
      <p v-if="category.hint" class="interest-hint">{{ category.hint }}</p>
      <div class="chips">
        <button
          v-for="label in category.items"
          :key="label"
          type="button"
          class="chip"
          :class="{ on: selected.includes(label) }"
          @click="emit('toggle', label)"
        >{{ label }}</button>
      </div>
    </section>
  </div>
</template>
