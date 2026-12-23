import { createRouter, createWebHistory } from 'vue-router'
import { getSession } from '../lib/api'

const routes = [
  { path: '/login', name: 'login', component: () => import('../views/LoginView.vue') },
  { path: '/admin', name: 'admin', component: () => import('../views/EventsListView.vue') },
  { path: '/admin/events/:id', name: 'event', component: () => import('../views/EventEditView.vue') },
  { path: '/:pathMatch(.*)*', redirect: '/admin' }
]

const router = createRouter({
  history: createWebHistory(),
  routes
})

router.beforeEach((to) => {
  if (to.path === '/login') return true
  if (!getSession()?.token) return '/login'
  return true
})

export default router
