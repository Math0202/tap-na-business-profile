<script setup>
import { onMounted, ref } from 'vue'
import { RouterLink, useRouter } from 'vue-router'
import { api, getSession, setSession } from '../lib/api'

const router = useRouter()
const events = ref([])
const error = ref('')
const name = ref('')
const venue = ref('')
const dateLabel = ref('')
const session = getSession()

async function load() {
  error.value = ''
  try {
    await api.session()
    const data = await api.events()
    events.value = data.events || []
  } catch (err) {
    error.value = err.message
  }
}

async function createEvent() {
  try {
    const data = await api.createEvent({
      name: name.value,
      venue: venue.value,
      dateLabel: dateLabel.value,
      status: 'draft'
    })
    name.value = ''
    venue.value = ''
    dateLabel.value = ''
    router.push(`/admin/events/${data.event.id}`)
  } catch (err) {
    error.value = err.message
  }
}

function logout() {
  setSession(null)
  router.replace('/login')
}

onMounted(load)
</script>

<template>
  <main class="wrap">
    <div class="row" style="justify-content:space-between;">
      <div>
        <h1>Events</h1>
        <p class="muted">Invite only. Organizers and event admins manage their events here. Attendees see events in the Tap-na app.</p>
      </div>
      <button class="btn secondary" @click="logout">Logout</button>
    </div>
    <p v-if="error" class="muted">{{ error }}</p>
    <div v-if="session?.kind === 'staff'" class="card" style="margin-bottom:16px;">
      <h3>Create event</h3>
      <p class="muted">Create events here or from the Super admin Events tab. Organizer access stays invite only.</p>
      <label>Name</label>
      <input v-model="name" />
      <label>Venue</label>
      <input v-model="venue" />
      <label>Dates</label>
      <input v-model="dateLabel" placeholder="12-14 Mar 2026" />
      <button class="btn block" style="margin-top:12px;" @click="createEvent">Create</button>
    </div>
    <div class="card">
      <table>
        <thead>
          <tr><th>Event</th><th>Venue</th><th>Status</th></tr>
        </thead>
        <tbody>
          <tr v-for="event in events" :key="event.id">
            <td><RouterLink :to="`/admin/events/${event.id}`">{{ event.name }}</RouterLink></td>
            <td>{{ event.venue }} · {{ event.dateLabel }}</td>
            <td>{{ event.status }}</td>
          </tr>
        </tbody>
      </table>
    </div>
  </main>
</template>
