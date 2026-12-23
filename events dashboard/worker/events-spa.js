/**
 * tap-na-events — admin SPA for events.tapnam.com only.
 * /api is proxied to tapnam.com so Authorization is kept.
 */
export default {
  async fetch(request, env) {
    const url = new URL(request.url)
    const host = url.hostname.toLowerCase()

    if (host && host !== 'events.tapnam.com' && !host.endsWith('.workers.dev')) {
      const next = new URL(request.url)
      next.protocol = 'https:'
      next.hostname = 'events.tapnam.com'
      return Response.redirect(next.toString(), 302)
    }

    if (url.pathname === '/' || url.pathname === '') {
      const next = new URL(request.url)
      next.pathname = '/admin'
      return Response.redirect(next.toString(), 302)
    }

    if (url.pathname.startsWith('/api/')) {
      const next = new URL(request.url)
      next.protocol = 'https:'
      next.hostname = 'tapnam.com'
      const init = {
        method: request.method,
        headers: request.headers,
        redirect: 'follow'
      }
      if (request.method !== 'GET' && request.method !== 'HEAD') {
        init.body = request.body
      }
      return fetch(next.toString(), init)
    }

    return env.ASSETS.fetch(request)
  }
}
