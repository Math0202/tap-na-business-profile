export default {
  async fetch(request, env) {
    const q = new URL(request.url).searchParams.get("q") || "Tangeni Matheus Tap Namibia linkedin"
    if (!env.AI?.websearch) return Response.json({ ok: false, error: "no binding" })
    const attempts = []
    for (const provider of ["ceramic", "exa", "linkup"]) {
      const response = await env.AI.websearch({ gatewayId: "default", query: q, provider, limit: 5 })
      const status = response.status
      const payload = await response.json()
      const items = payload?.items || payload?.result?.items || []
      attempts.push({ provider, status, count: items.length, sample: items[0]?.url || null })
      if (response.ok && items.length) return Response.json({ ok: true, provider, items, attempts })
    }
    return Response.json({ ok: false, attempts })
  }
}
