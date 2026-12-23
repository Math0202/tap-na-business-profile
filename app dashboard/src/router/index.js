import { createRouter, createWebHistory } from 'vue-router'

const routes = [
  { path: '/', redirect: '/signup' },
  { path: '/signup', component: () => import('../views/SignupView.vue') },
  { path: '/login', component: () => import('../views/LoginView.vue') },
  { path: '/invite/:token', component: () => import('../views/InviteView.vue') },
  { path: '/c/:slug', component: () => import('../views/BadgeCardView.vue') },
  { path: '/p/:slug', component: () => import('../views/PublicProfileView.vue') },
  { path: '/ops', component: () => import('../views/OpsView.vue') }
]

export default createRouter({
  history: createWebHistory(),
  routes
})
