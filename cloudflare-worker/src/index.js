// Motamii — passerelle privée Cloudflare R2.
// Variables Worker : SUPABASE_URL, SUPABASE_ANON_KEY, ALLOWED_ORIGIN.
// Binding R2 : MOTAMII_BUCKET. Aucun secret R2 n'est exposé au navigateur.
const PART_SIZE = 8 * 1024 * 1024;
const MAX_PARTS = 10000;
class HttpError extends Error { constructor(message, status = 400) { super(message); this.status = status; } }
function reply(body, status, origin) {
  return new Response(JSON.stringify(body), { status, headers: {
    "content-type": "application/json; charset=utf-8", "x-content-type-options": "nosniff", "access-control-allow-origin": origin,
    "access-control-allow-methods": "GET,POST,PUT,DELETE,OPTIONS",
    "access-control-allow-headers": "authorization,content-type,x-motamii-key,x-motamii-item",
    "access-control-expose-headers": "etag,content-length", "vary": "Origin", "cache-control": "no-store"
  }});
}
function corsOrigin(request, env) {
  const origin = request.headers.get("Origin") || "";
  if (!env.ALLOWED_ORIGIN || !origin || origin !== env.ALLOWED_ORIGIN) return null;
  return origin;
}
async function authenticate(request, env) {
  const token = request.headers.get("Authorization") || "";
  if (!token.startsWith("Bearer ")) throw new HttpError("Connexion Motamii requise.", 401);
  const response = await fetch(env.SUPABASE_URL.replace(/\/$/, "") + "/auth/v1/user", {
    headers: { apikey: env.SUPABASE_ANON_KEY, authorization: token }
  });
  if (!response.ok) throw new HttpError("Session invalide ou expirée.", 401);
  const user = await response.json();
  if (!user?.id) throw new HttpError("Compte Motamii introuvable.", 401);
  return { id: user.id, token };
}
function validKey(key, userId) {
  return typeof key === "string" && key.length <= 700 && !key.startsWith("/") && !key.includes("\\") &&
    !key.split("/").some(part => !part || part === "." || part === "..") &&
    key.startsWith(userId + "/") &&
    /^([a-f0-9-]{36})\/(ideas|games)\/[a-z]+\/[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+$/i.test(key);
}
async function readItem(itemId, auth, env) {
  if (!/^[0-9a-f-]{36}$/i.test(itemId || "")) return null;
  const url = new URL(env.SUPABASE_URL.replace(/\/$/, "") + "/rest/v1/motamii_items");
  url.searchParams.set("id", "eq." + itemId);
  url.searchParams.set("select", "id,user_id,kind,name,storage_path,storage_provider,deleted_at");
  const response = await fetch(url, { headers: { apikey: env.SUPABASE_ANON_KEY, authorization: auth.token } });
  if (!response.ok) throw new HttpError("Vérification des droits impossible.", 502);
  return (await response.json())?.[0] || null;
}
function assertUploadKey(key, auth) {
  if (!validKey(key, auth.id)) throw new HttpError("Chemin de fichier refusé.", 403);
}
function assertUploadId(uploadId) {
  if (typeof uploadId !== "string" || uploadId.length < 8 || uploadId.length > 200 ||
      !/^[A-Za-z0-9_-]+$/.test(uploadId)) {
    throw new HttpError("Identifiant d'envoi fractionné invalide.");
  }
}
function assertMultipart(uploadId, partNumber) {
  assertUploadId(uploadId);
  if (!Number.isInteger(partNumber) || partNumber < 1 || partNumber > MAX_PARTS) {
    throw new HttpError("Numéro de partie invalide.");
  }
}

function limitStream(stream, maxBytes) {
  let total = 0;
  return stream.pipeThrough(new TransformStream({
    transform(chunk, controller) {
      total += chunk.byteLength;
      if (total > maxBytes) throw new HttpError("Fichier trop volumineux pour un envoi simple. Utilise le transfert fractionné.", 413);
      controller.enqueue(chunk);
    }
  }));
}

async function readLimitedBody(request, maxBytes) {
  if (!request.body) throw new HttpError("Partie absente.");
  const declared = request.headers.get("content-length");
  if (declared !== null && (!/^\d+$/.test(declared) || Number(declared) > maxBytes)) {
    throw new HttpError("Taille de partie invalide : maximum 8 Mio par envoi.");
  }
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel();
        throw new HttpError("Taille de partie invalide : maximum 8 Mio par envoi.");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  if (!total) throw new HttpError("Partie vide.");
  const result = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { result.set(chunk, offset); offset += chunk.byteLength; }
  return result.buffer;
}

function cleanFilename(value) {
  return String(value || "fichier").normalize("NFKC").replace(/[\u0000-\u001f\u007f"\\/]/g, "_").slice(0, 120) || "fichier";
}
function asciiFilename(value) {
  return cleanFilename(value).normalize("NFKD").replace(/[\u0300-\u036f]/g, "").replace(/[^A-Za-z0-9._ -]/g, "_").slice(0, 120) || "fichier";
}
function encodeBase64Url(bytes) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}
function decodeBase64Url(value) {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
  const binary = atob(normalized + "=".repeat((4 - normalized.length % 4) % 4));
  return Uint8Array.from(binary, char => char.charCodeAt(0));
}
async function downloadSigningKey(secret, usages) {
  return crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, usages);
}
async function createDownloadToken(payload, secret) {
  const encoded = encodeBase64Url(new TextEncoder().encode(JSON.stringify(payload)));
  const key = await downloadSigningKey(secret, ["sign"]);
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(encoded));
  return encoded + "." + encodeBase64Url(new Uint8Array(signature));
}
async function verifyDownloadToken(token, secret) {
  if (typeof token !== "string" || token.length > 3000) throw new HttpError("Lien de téléchargement invalide.", 403);
  const pieces = token.split(".");
  if (pieces.length !== 2) throw new HttpError("Lien de téléchargement invalide.", 403);
  let payload;
  let signature;
  try {
    payload = JSON.parse(new TextDecoder().decode(decodeBase64Url(pieces[0])));
    signature = decodeBase64Url(pieces[1]);
  } catch {
    throw new HttpError("Lien de téléchargement invalide.", 403);
  }
  const key = await downloadSigningKey(secret, ["verify"]);
  const valid = await crypto.subtle.verify("HMAC", key, signature, new TextEncoder().encode(pieces[0]));
  const now = Math.floor(Date.now() / 1000);
  if (!valid || !payload || !Number.isInteger(payload.exp) || payload.exp < now || payload.exp > now + 180 ||
      typeof payload.ownerId !== "string" || typeof payload.key !== "string" || !validKey(payload.key, payload.ownerId)) {
    throw new HttpError("Lien expiré ou invalide. Relance le téléchargement depuis Motamii.", 403);
  }
  return payload;
}

export default {
  async fetch(request, env) {
    const requestUrl = new URL(request.url);
    const origin = corsOrigin(request, env) || (
      request.method === "GET" && requestUrl.pathname === "/download" && !request.headers.get("Origin")
        ? env.ALLOWED_ORIGIN : null
    );
    if (!origin) return new Response("Origine refusée ou ALLOWED_ORIGIN non configurée.", { status: 403 });
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: {
      "access-control-allow-origin": origin, "access-control-allow-methods": "GET,POST,PUT,DELETE,OPTIONS",
      "access-control-allow-headers": "authorization,content-type,x-motamii-key,x-motamii-item",
      "access-control-max-age": "86400", vary: "Origin"
    }});
    try {
      if (!env.MOTAMII_BUCKET || !env.SUPABASE_URL || !env.SUPABASE_ANON_KEY || !env.ALLOWED_ORIGIN || !env.DOWNLOAD_SIGNING_SECRET || env.DOWNLOAD_SIGNING_SECRET.length < 32) {
        throw new HttpError("Configuration Worker incomplète.", 503);
      }
      const url = requestUrl;
      if (url.pathname === "/download" && request.method === "GET") {
        const payload = await verifyDownloadToken(url.searchParams.get("token"), env.DOWNLOAD_SIGNING_SECRET);
        const rangeHeader = request.headers.get("range");
        let range = null;
        let totalSize = null;
        let status = 200;
        if (rangeHeader) {
          const match = /^bytes=(\d*)-(\d*)$/.exec(rangeHeader);
          if (!match || (!match[1] && !match[2])) {
            return new Response(null, { status: 416, headers: { "content-range": "bytes */*", "cache-control": "no-store" } });
          }
          const total = await env.MOTAMII_BUCKET.head(payload.key);
          if (!total) throw new HttpError("Fichier absent du stockage.", 404);
          const size = total.size;
          totalSize = size;
          let start = match[1] ? Number(match[1]) : Math.max(0, size - Number(match[2]));
          let end = match[2] && match[1] ? Number(match[2]) : size - 1;
          if (!match[1] && Number(match[2]) === 0) start = size;
          if (!Number.isSafeInteger(start) || !Number.isSafeInteger(end) || start < 0 || start >= size || end < start) {
            return new Response(null, { status: 416, headers: { "content-range": "bytes */" + size, "cache-control": "no-store" } });
          }
          end = Math.min(end, size - 1);
          range = { offset: start, length: end - start + 1 };
          status = 206;
        }
        const object = await env.MOTAMII_BUCKET.get(payload.key, range ? { range } : undefined);
        if (!object) throw new HttpError("Fichier absent du stockage.", 404);
        const headers = new Headers();
        object.writeHttpMetadata(headers);
        headers.set("etag", object.httpEtag);
        headers.set("content-length", String(range ? range.length : object.size));
        headers.set("accept-ranges", "bytes");
        if (range) headers.set("content-range", "bytes " + range.offset + "-" + (range.offset + range.length - 1) + "/" + totalSize);
        headers.set("cache-control", "private, no-store");
        const filename = cleanFilename(payload.filename);
        const fallbackFilename = asciiFilename(filename);
        const safeInlineTypes = new Set(["image/png", "image/jpeg", "image/gif", "image/webp", "image/avif"]);
        const storedType = (headers.get("content-type") || "").split(";")[0].trim().toLowerCase();
        const allowInline = payload.inline === true && safeInlineTypes.has(storedType);
        headers.set("content-type", allowInline ? storedType : "application/octet-stream");
        headers.set("x-content-type-options", "nosniff");
        const disposition = allowInline ? "inline" : "attachment";
        headers.set("content-disposition", disposition + '; filename="' + fallbackFilename + '"; filename*=UTF-8\\'\\'' + encodeURIComponent(filename));
        headers.set("access-control-allow-origin", origin);
        headers.set("vary", "Origin");
        return new Response(object.body, { status, headers });
      }
      const auth = await authenticate(request, env);
      if (url.pathname === "/download-token" && request.method === "GET") {
        const item = await readItem(url.searchParams.get("item"), auth, env);
        if (!item || item.kind !== "file" || item.storage_provider !== "r2" || item.deleted_at ||
            !validKey(item.storage_path, item.user_id)) {
          throw new HttpError("Fichier indisponible ou accès refusé.", 404);
        }
        const payload = {
          ownerId: item.user_id,
          itemId: item.id,
          key: item.storage_path,
          filename: cleanFilename(item.name),
          inline: url.searchParams.get("inline") === "1",
          exp: Math.floor(Date.now() / 1000) + 120
        };
        const token = await createDownloadToken(payload, env.DOWNLOAD_SIGNING_SECRET);
        return reply({ url: new URL("/download?token=" + encodeURIComponent(token), request.url).toString(), expiresIn: 120 }, 200, origin);
      }
      if (url.pathname === "/objects" && request.method === "POST") {
        const key = request.headers.get("x-motamii-key") || "";
        assertUploadKey(key, auth);
        if (!request.body) throw new HttpError("Fichier absent.");
        const declaredSize = request.headers.get("content-length");
        if (declaredSize !== null && (!/^\\d+$/.test(declaredSize) || Number(declaredSize) > 6 * 1024 * 1024)) {
          throw new HttpError("Fichier trop volumineux pour un envoi simple. Utilise le transfert fractionné.", 413);
        }
        const object = await env.MOTAMII_BUCKET.put(key, limitStream(request.body, 6 * 1024 * 1024), {
          httpMetadata: { contentType: request.headers.get("content-type") || "application/octet-stream" }
        });
        return reply({ ok: true, key, etag: object.httpEtag }, 201, origin);
      }
      if (url.pathname === "/objects" && request.method === "GET") {
        const item = await readItem(url.searchParams.get("item"), auth, env);
        if (!item || item.kind !== "file" || item.storage_provider !== "r2" || item.deleted_at || !validKey(item.storage_path, item.user_id)) {
          throw new HttpError("Fichier indisponible ou accès refusé.", 404);
        }
        const object = await env.MOTAMII_BUCKET.get(item.storage_path);
        if (!object) throw new HttpError("Fichier absent du stockage.", 404);
        const headers = new Headers();
        headers.set("content-type", "application/octet-stream");
        headers.set("x-content-type-options", "nosniff");
        headers.set("etag", object.httpEtag);
        headers.set("cache-control", "private, no-store");
        headers.set("content-disposition", "attachment");
        headers.set("access-control-allow-origin", origin);
        return new Response(object.body, { headers });
      }
      if (url.pathname === "/objects/orphan" && request.method === "DELETE") {
        const key = request.headers.get("x-motamii-key") || "";
        assertUploadKey(key, auth);
        const checkUrl = new URL(env.SUPABASE_URL.replace(/\/$/, "") + "/rest/v1/motamii_items");
        checkUrl.searchParams.set("select", "id");
        checkUrl.searchParams.set("user_id", "eq." + auth.id);
        checkUrl.searchParams.set("storage_path", "eq." + key);
        checkUrl.searchParams.set("limit", "1");
        const check = await fetch(checkUrl, { headers: { apikey: env.SUPABASE_ANON_KEY, authorization: auth.token } });
        if (!check.ok) throw new HttpError("Vérification du fichier temporaire impossible.", 502);
        const linkedRows = await check.json();
        if (Array.isArray(linkedRows) && linkedRows.length) throw new HttpError("Suppression refusée : ce fichier est déjà associé à un élément Motamii.", 409);
        await env.MOTAMII_BUCKET.delete(key);
        return reply({ ok: true }, 200, origin);
      }
      if (url.pathname === "/objects" && request.method === "DELETE") {
        const item = await readItem(request.headers.get("x-motamii-item"), auth, env);
        if (!item || item.user_id !== auth.id || item.kind !== "file" || item.storage_provider !== "r2" || !item.deleted_at) {
          throw new HttpError("Suppression définitive refusée : élément absent de ta corbeille.", 403);
        }
        if (!validKey(item.storage_path, auth.id)) throw new HttpError("Chemin de stockage invalide.", 409);
        await env.MOTAMII_BUCKET.delete(item.storage_path);
        return reply({ ok: true }, 200, origin);
      }
      if (url.pathname === "/multipart") {
        const action = url.searchParams.get("action");
        const key = request.headers.get("x-motamii-key") || "";
        assertUploadKey(key, auth);
        const uploadId = url.searchParams.get("uploadId");
        if (request.method === "POST" && action === "create") {
          const upload = await env.MOTAMII_BUCKET.createMultipartUpload(key, {
            httpMetadata: { contentType: request.headers.get("content-type") || "application/octet-stream" }
          });
          return reply({ uploadId: upload.uploadId, partSize: PART_SIZE }, 201, origin);
        }
        assertUploadId(uploadId);
        if (request.method === "PUT" && action === "part") {
          const partNumber = Number(url.searchParams.get("partNumber"));
          assertMultipart(uploadId, partNumber);
          const bytes = await readLimitedBody(request, PART_SIZE);
          const upload = env.MOTAMII_BUCKET.resumeMultipartUpload(key, uploadId);
          const result = await upload.uploadPart(partNumber, bytes);
          return reply(result, 200, origin);
        }
        if (request.method === "POST" && action === "complete") {
          const upload = env.MOTAMII_BUCKET.resumeMultipartUpload(key, uploadId);
          const body = JSON.parse(new TextDecoder().decode(await readLimitedBody(request, 2 * 1024 * 1024)));
          if (!Array.isArray(body.parts) || !body.parts.length || body.parts.length > MAX_PARTS) {
            throw new HttpError("Liste de parties invalide.");
          }
          const submitted = body.parts;
          if (submitted.some((p, i) => !Number.isInteger(Number(p.partNumber)) || Number(p.partNumber) !== i + 1 || typeof p.etag !== "string" || !p.etag || p.etag.length > 200 || !Number.isInteger(Number(p.size)) || Number(p.size) < 1 || Number(p.size) > PART_SIZE || (i < submitted.length - 1 && Number(p.size) < 5 * 1024 * 1024))) {
            throw new HttpError("Les parties doivent être complètes et respecter la taille minimale R2 de 5 Mio, sauf la dernière.");
          }
          const parts = submitted.map(p => ({ partNumber: Number(p.partNumber), etag: p.etag }));
          const object = await upload.complete(parts);
          return reply({ ok: true, key, etag: object.httpEtag }, 200, origin);
        }
        if (request.method === "DELETE" && action === "abort") {
          await upload.abort();
          return reply({ ok: true }, 200, origin);
        }
      }
      throw new HttpError("Route inconnue.", 404);
    } catch (error) {
      const status = Number.isInteger(error?.status) ? error.status : 500;
      return reply({ error: error?.message || "Erreur de stockage." }, status, origin);
    }
  }
};
