/**
 * tap-na-app — app.tapnam.com for event badges, app signup, and app activity.
 * Existing tapnam.com/c/{slug} web profiles are not served here.
 */
const APP_PACKAGE = 'com.tapna.app'
const APP_SHA256 = [
  '8D:6C:90:C1:21:C0:3B:74:D9:EB:11:F0:50:67:65:04:27:F2:47:1E:E6:4E:07:8B:95:DB:5A:99:D0:B5:6B:0E'
]

export default {
  async fetch(request, env) {
    const url = new URL(request.url)
    const host = url.hostname.toLowerCase()

    if (host && host !== 'app.tapnam.com' && !host.endsWith('.workers.dev')) {
      const next = new URL(request.url)
      next.protocol = 'https:'
      next.hostname = 'app.tapnam.com'
      return Response.redirect(next.toString(), 302)
    }

    if (url.pathname === '/.well-known/assetlinks.json') {
      return Response.json(
        APP_SHA256.length
          ? [
              {
                relation: ['delegate_permission/common.handle_all_urls'],
                target: {
                  namespace: 'android_app',
                  package_name: APP_PACKAGE,
                  sha256_cert_fingerprints: APP_SHA256
                }
              }
            ]
          : []
      )
    }

    if (url.pathname === '/.well-known/apple-app-site-association') {
      return Response.json({
        applinks: {
          apps: [],
          details: [
            {
              appID: 'TEAMID.com.tapna.app',
              paths: ['/c/*', '/p/*', '/invite/*']
            }
          ]
        }
      })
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
