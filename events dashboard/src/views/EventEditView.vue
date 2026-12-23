<script setup>
import { computed, onMounted, ref } from 'vue'
import { RouterLink, useRoute } from 'vue-router'
import { api, getSession } from '../lib/api'

const route = useRoute()
const id = computed(() => String(route.params.id || ''))
const data = ref(null)
const error = ref('')
const notice = ref('')
const session = getSession()
const participant = ref({ name: '', email: '', phone: '', role: 'delegate', title: '' })
const org = ref({ name: '', role: 'exhibitor', website: '' })
const rep = ref({ orgId: '', name: '', email: '', phone: '' })
const organizer = ref({ name: '', email: '' })
const product = ref({ name: '', company: '', category: '' })
const sessionForm = ref({ title: '', timeLabel: '', venue: '', speaker: '' })
const zone = ref({ name: '', hall: '', note: '' })
const importText = ref('')
const report = ref(null)

function parseImportRows(text) {
  return String(text || '')
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
    .map((line) => {
      const [name = '', email = '', phone = '', role = 'delegate', title = ''] = line.split(',').map((part) => part.trim())
      return { name, email, phone, role: role || 'delegate', title }
    })
    .filter((row) => row.email || row.phone)
}

async function load() {
  error.value = ''
  try {
    data.value = await api.event(id.value)
    report.value = (await api.report(id.value)).report
  } catch (err) {
    error.value = err.message
  }
}

async function save() {
  try {
    await api.saveEvent(id.value, {
      name: data.value.event.name,
      venue: data.value.event.venue,
      dateLabel: data.value.event.dateLabel,
      blurb: data.value.event.blurb,
      imageUrl: data.value.event.imageUrl,
      status: data.value.event.status
    })
    notice.value = 'Saved'
    await load()
  } catch (err) {
    error.value = err.message
  }
}

async function run(fn) {
  error.value = ''
  notice.value = ''
  try {
    const result = await fn()
    notice.value = result?.invite?.url || result?.inviteUrl || 'Saved'
    await load()
  } catch (err) {
    error.value = err.message
  }
}

onMounted(load)
</script>

<template>
  <main class="wrap" v-if="data">
    <p><RouterLink to="/admin">← Events</RouterLink></p>
    <h1>{{ data.event.name }}</h1>
    <p v-if="error" class="muted">{{ error }}</p>
    <p v-if="notice" class="muted">{{ notice }}</p>

    <div class="card" style="margin-bottom:16px;">
      <label>Name</label><input v-model="data.event.name" />
      <label>Venue</label><input v-model="data.event.venue" />
      <label>Dates</label><input v-model="data.event.dateLabel" />
      <label>Blurb</label><textarea v-model="data.event.blurb" rows="3" />
      <label>Image URL</label><input v-model="data.event.imageUrl" />
      <label>Status</label>
      <select v-model="data.event.status">
        <option>draft</option>
        <option>published</option>
        <option>archived</option>
      </select>
      <button class="btn block" style="margin-top:12px;" @click="save">Save event</button>
    </div>

    <div class="card" style="margin-bottom:16px;">
      <h3>Add participant</h3>
      <p class="muted">Existing accounts are linked, not duplicated. Email invite is sent. SMS stays deferred until a provider is configured.</p>
      <label>Name</label><input v-model="participant.name" />
      <label>Email</label><input v-model="participant.email" />
      <label>Phone</label><input v-model="participant.phone" />
      <label>Role</label>
      <select v-model="participant.role">
        <option>delegate</option>
        <option>speaker</option>
        <option>sponsor</option>
        <option>partner</option>
        <option>exhibitor</option>
      </select>
      <button class="btn" style="margin-top:12px;" @click="run(() => api.addParticipant(id, participant))">Invite participant</button>
      <label style="margin-top:16px;">Import CSV rows</label>
      <p class="muted">One person per line: name, email, phone, role, title</p>
      <textarea v-model="importText" rows="4" placeholder="Ada Lovelace, ada@example.com, +26481..., delegate, Engineer" />
      <button class="btn secondary" style="margin-top:12px;" @click="run(() => api.importParticipants(id, parseImportRows(importText)))">Import participants</button>
      <table style="margin-top:12px;">
        <tr v-for="row in data.attendees" :key="row.id">
          <td>{{ row.role }}</td>
          <td>{{ row.profile_id || 'pending profile' }}</td>
          <td>{{ row.profile_status }}</td>
        </tr>
      </table>
    </div>

    <div class="card" style="margin-bottom:16px;">
      <h3>Organizations</h3>
      <label>Name</label><input v-model="org.name" />
      <label>Role</label>
      <select v-model="org.role"><option>sponsor</option><option>partner</option><option>exhibitor</option></select>
      <button class="btn" style="margin-top:12px;" @click="run(() => api.addOrg(id, org))">Add organization</button>
      <p v-for="row in data.orgs" :key="row.id" class="muted">{{ row.role }} · {{ row.name }}</p>
      <h4>Representative</h4>
      <label>Organization</label>
      <select v-model="rep.orgId">
        <option value="">Select</option>
        <option v-for="row in data.orgs" :key="row.id" :value="row.id">{{ row.name }}</option>
      </select>
      <label>Name</label><input v-model="rep.name" />
      <label>Email</label><input v-model="rep.email" />
      <button class="btn" style="margin-top:12px;" @click="run(() => api.addRep(id, rep))">Invite representative</button>
    </div>

    <div v-if="session?.kind === 'staff'" class="card" style="margin-bottom:16px;">
      <h3>Invite organizer</h3>
      <label>Name</label><input v-model="organizer.name" />
      <label>Email</label><input v-model="organizer.email" />
      <button class="btn" style="margin-top:12px;" @click="run(() => api.addOrganizer(id, organizer))">Invite organizer</button>
    </div>

    <div class="card" style="margin-bottom:16px;">
      <h3>Catalog</h3>
      <label>Product</label><input v-model="product.name" />
      <label>Company</label><input v-model="product.company" />
      <button class="btn" style="margin-top:12px;" @click="run(() => api.addProduct(id, product))">Add product</button>
      <label>Session</label><input v-model="sessionForm.title" />
      <label>Time</label><input v-model="sessionForm.timeLabel" />
      <button class="btn" style="margin-top:12px;" @click="run(() => api.addSession(id, sessionForm))">Add session</button>
      <label>Floor zone</label><input v-model="zone.name" />
      <button class="btn" style="margin-top:12px;" @click="run(() => api.addZone(id, zone))">Add zone</button>
      <button class="btn secondary" style="margin-top:12px;" @click="run(() => api.issueBadges(id))">Issue unique badges</button>
      <p v-for="badge in data.badges" :key="badge.id" class="muted">{{ badge.url }}</p>
    </div>

    <div class="card" v-if="report">
      <h3>Report</h3>
      <p>Attendees: {{ report.attendees }}</p>
      <p>Invites: {{ report.invites }} · accepted {{ report.invitesAccepted }}</p>
      <p>Taps: {{ report.taps }}</p>
      <p>Connections pending {{ report.connectPending }} · accepted {{ report.connectAccepted }}</p>
    </div>
  </main>
  <main v-else class="wrap"><p class="muted">{{ error || 'Loading…' }}</p></main>
</template>
