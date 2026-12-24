/**
 * tap-na-app — app.tapnam.com for event badges, app signup, and app activity.
 * App QR profile scans at /p/:slug reuse the tapnam.com profile SPA.
 */
const APP_PACKAGE = 'com.tapna.app'
const APP_SHA256 = [
  '8D:6C:90:C1:21:C0:3B:74:D9:EB:11:F0:50:67:65:04:27:F2:47:1E:E6:4E:07:8B:95:DB:5A:99:D0:B5:6B:0E'
]
const TAPNAM_ORIGIN = 'https://tapnam.com'

function isAppProfilePath(pathname) {
  return /^\/p\/[^/]+/.test(pathname)
}

function isProfileAssetPath(pathname) {
  return pathname.startsWith('/__profile/')
}

function profileReferer(request) {
  const referer = String(request.headers.get('Referer') || '')
  return referer.includes('/p/') || referer.includes('/__profile/')
}

function shouldServeTapnamAsset(url, request) {
  if (isProfileAssetPath(url.pathname)) return true
  if (!profileReferer(request)) return false
  return (
    url.pathname.startsWith('/assets/') ||
    url.pathname.startsWith('/images/') ||
    url.pathname.startsWith('/msti/') ||
    url.pathname === '/favicon.png' ||
    url.pathname === '/favicon.ico' ||
    url.pathname === '/profile_image.png' ||
    url.pathname === '/tap-na_logo.png' ||
    url.pathname === '/profile-sw.js'
  )
}

function rewriteProfileHtml(html) {
  return String(html || '').replace(
    /\b(href|src|content)="\/(?!\/|__profile\/)/g,
    '$1="/__profile/'
  )
}

async function serveTapnamProfile(request) {
  const url = new URL(request.url)
  const upstreamPath = isProfileAssetPath(url.pathname)
    ? url.pathname.slice('/__profile'.length) || '/'
    : url.pathname
  const upstream = new URL(upstreamPath + url.search, TAPNAM_ORIGIN)
  const headers = new Headers()
  const ua = request.headers.get('User-Agent')
  if (ua) headers.set('User-Agent', ua)
  const accept = request.headers.get('Accept')
  if (accept) headers.set('Accept', accept)
  const res = await fetch(upstream.toString(), {
    method: 'GET',
    headers,
    redirect: 'follow'
  })
  const type = res.headers.get('Content-Type') || ''
  if (type.includes('text/html')) {
    const html = rewriteProfileHtml(await res.text())
    return new Response(html, {
      status: res.status,
      headers: {
        'Content-Type': 'text/html; charset=utf-8',
        'Cache-Control': 'no-store'
      }
    })
  }
  if (type.includes('text/css')) {
    const css = String(await res.text()).replace(/url\(\/(?!\/|__profile\/)/g, 'url(/__profile/')
    return new Response(css, {
      status: res.status,
      headers: {
        'Content-Type': type,
        'Cache-Control': res.headers.get('Cache-Control') || 'public, max-age=60'
      }
    })
  }
  const out = new Headers(res.headers)
  out.set('Cache-Control', res.headers.get('Cache-Control') || 'public, max-age=60')
  return new Response(res.body, { status: res.status, headers: out })
}

async function logAppProfileOpen(url) {
  const match = url.pathname.match(/^\/p\/([^/]+)/)
  const slug = decodeURIComponent(match?.[1] || '').trim()
  if (!slug || slug.length < 12) return
  const via = String(url.searchParams.get('via') || '').trim().toLowerCase()
  try {
    await fetch('https://tapnam.com/api/app/qr-open', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ slug, via })
    })
  } catch {
    /* tracking must not block the profile page */
  }
}

export default {
  async fetch(request, env, ctx) {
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

    if (
      (request.method === 'GET' || request.method === 'HEAD') &&
      (isAppProfilePath(url.pathname) || shouldServeTapnamAsset(url, request))
    ) {
      if (request.method === 'GET' && isAppProfilePath(url.pathname) && ctx?.waitUntil) {
        ctx.waitUntil(logAppProfileOpen(url))
      }
      return serveTapnamProfile(request)
    }

    return env.ASSETS.fetch(request)
  }
}
