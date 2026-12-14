// Motamii — Cloudflare Worker pour le stockage privé R2.
// Secrets à configurer dans Cloudflare (jamais dans GitHub) : SUPABASE_ANON_KEY.
// Variables : SUPABASE_URL, ALLOWED_ORIGIN. Binding R2 : MOTAMII_BUCKET.
const json = (body, status = 200, origin = "*") => new Response(JSON.stringify(body), {
  status, headers: { "content-type": "application/json; charset=utf-8", "access-control-allow-origin": origin,
    "access-control-allow-methods": "GET,POST,DELETE,OPTIONS", "access-control-allow-headers": "authorization,content-type,x-motamii-key,x-motamii-item",
    "vary": "Origin", "cache-control": "no-store" }
});
function corsOrigin(request, env) {
  const origin = request.headers.get("Origin") || "";
  if (env.ALLOWED_ORIGIN && origin !== env.ALLOWED_ORIGIN) return null;
  return origin || env.ALLOWED_ORIGIN || "*";
}
async function authenticate(request, env) {
  const token = request.headers.get("Authorization") || "";
  if (!token.startsWith("Bearer ")) throw new Error("Connexion Motamii requise.");
  const response = await fetch(env.SUPABASE_URL.replace(/\/$/, "") + "/auth/v1/user", {
    headers: { apikey: env.SUPABASE_ANON_KEY, authorization: token }
  });
  if (!response.ok) throw new Error("Session invalide ou expirée.");
  const user = await response.json();
  if (!user?.id) throw new Error("Compte Motamii introuvable.");
  return { id: user.id, token };
}
function validKey(key, userId) {
  if (typeof key !== "string" || key.length > 700 || key.startsWith("/") || key.includes("\\") ||
      key.split("/").some(part => !part || part === "." || part === "..")) return false;
  return key.startsWith(userId + "/") && /^([a-f0-9-]{36})\/(ideas|games)\/[a-z]+\/[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+$/i.test(key);
}
async function sharedItem(itemId, auth, env) {
  if (!/^[0-9a-f-]{36}$/i.test(itemId || "")) return null;
  const url = new URL(env.SUPABASE_URL.replace(/\/$/, "") + "/rest/v1/motamii_items");
  url.searchParams.set("id", "eq." + itemId);
  url.searchParams.set("select", "id,user_id,kind,storage_path,deleted_at");
  const response = await fetch(url, { headers: { apikey: env.SUPABASE_ANON_KEY, authorization: auth.token } });
  if (!response.ok) throw new Error("Vérification des droits impossible.");
  const rows = await response.json();
  const item = rows?.[0];
  return item && item.kind === "file" && !item.deleted_at && item.storage_path ? item : null;
}
export default {
  async fetch(request, env) {
    const origin = corsOrigin(request, env);
    if (!origin) return json({ error: "Origine refusée." }, 403, "null");
    if (request.method === "OPTIONS") return new Response(null, { headers: {
      "access-control-allow-origin": origin, "access-control-allow-methods": "GET,POST,DELETE,OPTIONS",
      "access-control-allow-headers": "authorization,content-type,x-motamii-key,x-motamii-item",
      "access-control-max-age": "86400", vary: "Origin" } });
    try {
      if (!env.MOTAMII_BUCKET || !env.SUPABASE_URL || !env.SUPABASE_ANON_KEY) throw new Error("Configuration Worker incomplète.");
      const auth = await authenticate(request, env);
      const url = new URL(request.url);
      if (request.method === "POST" && url.pathname === "/objects") {
        const key = request.headers.get("x-motamii-key") || "";
        if (!validKey(key, auth.id)) return json({ error: "Chemin de fichier refusé." }, 403, origin);
        if (!request.body) return json({ error: "Fichier vide ou absent." }, 400, origin);
        await env.MOTAMII_BUCKET.put(key, request.body, { httpMetadata: { contentType: request.headers.get("content-type") || "application/octet-stream" } });
        return json({ ok: true, key }, 201, origin);
      }
      if (request.method === "GET" && url.pathname === "/objects") {
        const itemId = url.searchParams.get("item");
        const item = await sharedItem(itemId, auth, env);
        if (!item) return json({ error: "Fichier indisponible ou accès refusé." }, 404, origin);
        const object = await env.MOTAMII_BUCKET.get(item.storage_path);
        if (!object) return json({ error: "Fichier absent du stockage." }, 404, origin);
        const headers = new Headers();
        object.writeHttpMetadata(headers);
        headers.set("etag", object.httpEtag);
        headers.set("cache-control", "private, no-store");
        headers.set("content-disposition", "attachment");
        headers.set("access-control-allow-origin", origin);
        return new Response(object.body, { headers });
      }
      if (request.method === "DELETE" && url.pathname === "/objects") {
        const key = request.headers.get("x-motamii-key") || "";
        if (!validKey(key, auth.id)) return json({ error: "Suppression refusée." }, 403, origin);
        await env.MOTAMII_BUCKET.delete(key);
        return json({ ok: true }, 200, origin);
      }
      return json({ error: "Route inconnue." }, 404, origin);
    } catch (error) {
      return json({ error: error?.message || "Erreur de stockage." }, 401, origin);
    }
  }
};
