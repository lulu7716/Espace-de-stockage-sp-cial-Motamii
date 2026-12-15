// Motamii — couche cloud : Supabase uniquement dans la configuration sans paiement.
// R2 reste désactivé : ses dépassements de quota peuvent être facturés.
// Les politiques RLS restent l'autorité pour les métadonnées et les partages.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } from "./supabase-config.js";
const BUCKET = "motamii-files";

const WORKER_KEY = "motamii-cloudflare-worker-url";
const R2_ENABLED = false;

function getWorkerUrl() {
  // Garde-fou : aucun envoi R2 n’est autorisé dans la version strictement gratuite.
  if (!R2_ENABLED) {
    localStorage.removeItem(WORKER_KEY);
    return "";
  }
  const value = localStorage.getItem(WORKER_KEY) || "";
  if (!value) return "";
  try {
    const url = new URL(value);
    if (url.protocol !== "https:" || !url.hostname.endsWith(".workers.dev") || url.username || url.password || url.pathname !== "/" || url.search || url.hash) throw new Error();
    return value.replace(/\/$/, "");
  } catch {
    throw new Error("L’adresse du Worker Cloudflare enregistrée est invalide.");
  }
}

async function workerRequest(path, options = {}) {
  const base = getWorkerUrl();
  if (!base) throw new Error("Le Worker R2 n'est pas configuré sur cet appareil.");
  const { data, error } = await getCloudClient().auth.getSession();
  if (error) throw error;
  const token = data.session?.access_token;
  if (!token) throw new Error("Ta session a expiré. Reconnecte-toi.");
  const response = await fetch(base + path, {
    ...options,
    headers: { authorization: "Bearer " + token, ...(options.headers || {}) }
  });
  if (!response.ok) {
    let message = "Erreur du stockage R2 (" + response.status + ").";
    try { const body = await response.json(); if (body?.error) message = body.error; } catch {}
    throw new Error(message);
  }
  return response;
}

async function uploadR2Object(file, path, onProgress) {
  if (file.size <= 6 * 1024 * 1024) {
    let lastError;
    for (let attempt = 1; attempt <= 3; attempt++) {
      try {
        await workerRequest("/objects", { method: "POST", headers: {
          "x-motamii-key": path, "content-type": file.type || "application/octet-stream"
        }, body: file });
        if (onProgress) onProgress(file.size, file.size);
        return;
      } catch (error) {
        lastError = error;
        if (attempt < 3) await new Promise(resolve => setTimeout(resolve, attempt * 1200));
      }
    }
    throw new Error("Envoi R2 interrompu après 3 tentatives. Détail : " + (lastError?.message || "erreur réseau"));
  }

  let uploadId = null;
  let completed = false;
  try {
    const created = await workerRequest("/multipart?action=create", { method: "POST", headers: {
      "x-motamii-key": path, "content-type": file.type || "application/octet-stream"
    }});
    uploadId = (await created.json()).uploadId;
    if (!uploadId) throw new Error("Le stockage n'a pas créé la session d'envoi fractionné.");
    const parts = [];
    const count = Math.ceil(file.size / R2_PART_SIZE);
    for (let index = 0; index < count; index++) {
      const partNumber = index + 1;
      const startByte = index * R2_PART_SIZE;
      const chunk = file.slice(startByte, Math.min(startByte + R2_PART_SIZE, file.size));
      let result = null;
      let lastError = null;
      for (let attempt = 1; attempt <= 3; attempt++) {
        try {
          const response = await workerRequest("/multipart?action=part&uploadId=" + encodeURIComponent(uploadId) + "&partNumber=" + partNumber, {
            method: "PUT", headers: { "x-motamii-key": path, "content-type": "application/octet-stream" }, body: chunk
          });
          result = await response.json();
          break;
        } catch (error) {
          lastError = error;
          if (attempt < 3) await new Promise(resolve => setTimeout(resolve, attempt * 1500));
        }
      }
      if (!result?.etag) throw new Error("Partie " + partNumber + " non confirmée : " + (lastError?.message || "réponse incomplète"));
      parts.push({ partNumber, etag: result.etag, size: chunk.size });
      if (onProgress) onProgress(Math.min(startByte + chunk.size, file.size), file.size);
    }
    await workerRequest("/multipart?action=complete&uploadId=" + encodeURIComponent(uploadId) + "&partNumber=1", {
      method: "POST", headers: { "x-motamii-key": path, "content-type": "application/json" }, body: JSON.stringify({ parts })
    });
    completed = true;
  } finally {
    if (uploadId && !completed) {
      try {
        await workerRequest("/multipart?action=abort&uploadId=" + encodeURIComponent(uploadId) + "&partNumber=1", {
          method: "DELETE", headers: { "x-motamii-key": path }
        });
      } catch {}
    }
  }
}

async function deleteR2Orphan(path) {
  await workerRequest("/objects/orphan", { method: "DELETE", headers: { "x-motamii-key": path } });
}

async function fetchR2Blob(item) {
  const response = await workerRequest("/objects?item=" + encodeURIComponent(item.id));
  return response.blob();
}

let client = null;

export function getCloudClient() {
  if (client) return client;
  if (!SUPABASE_URL || !SUPABASE_PUBLISHABLE_KEY) {
    throw new Error("Le projet Supabase commun de Motamii n'est pas encore configuré par son propriétaire.");
  }
  let projectUrl;
  try { projectUrl = new URL(SUPABASE_URL); } catch { throw new Error("L'URL du projet Supabase Motamii est invalide."); }
  if (projectUrl.protocol !== "https:" || !projectUrl.hostname.endsWith(".supabase.co") || projectUrl.username || projectUrl.password || projectUrl.port) {
    throw new Error("L'URL du projet Supabase Motamii est refusée.");
  }
  if (SUPABASE_PUBLISHABLE_KEY.startsWith("sb_secret_")) {
    throw new Error("Clé secrète refusée : Motamii doit utiliser une clé publishable.");
  }
  client = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
  });
  return client;
}

export async function getCloudUser() {
  // La session est déjà conservée localement par Supabase : évite un aller-retour
  // réseau vers Auth pour chaque petite requête de la bibliothèque.
  // Les droits réels restent contrôlés côté serveur par le JWT et les règles RLS.
  const { data, error } = await getCloudClient().auth.getSession();
  if (error) throw error;
  if (!data.session?.user) throw new Error("Connecte-toi à ton compte Motamii.");
  return data.session.user;
}

function formatQuotaBytes(bytes) {
  const value = Number(bytes) || 0;
  if (value < 1024) return value + " octet(s)";
  const units = ["Kio","Mio","Gio"];
  let size = value / 1024, unit = 0;
  while (size >= 1024 && unit < units.length - 1) { size /= 1024; unit++; }
  return size.toFixed(1) + " " + units[unit];
}

function safeFileName(name) {
  return String(name || "fichier").normalize("NFKC").replace(/[^a-zA-Z0-9._-]/g, "_").slice(0, 120) || "fichier";
}

function safeCategory(value) {
  const allowed = ["game","scratch","image","audio","video","texture","document","archive","other"];
  return allowed.includes(value) ? value : "other";
}

export async function listCloudItems() {
  await getCloudUser();
  const { data, error } = await getCloudClient()
    .from("motamii_items")
    .select("id,user_id,kind,area,category,name,folder,mime_type,size_bytes,storage_path,storage_provider,note_content,created_at,updated_at,deleted_at")
    .is("deleted_at", null)
    .order("created_at", { ascending: false });
  if (error) throw error;
  return data || [];
}

export async function listCloudFolders() {
  const user = await getCloudUser();
  const { data, error } = await getCloudClient()
    .from("motamii_folders")
    .select("id,user_id,area,name,created_at")
    .eq("user_id", user.id)
    .order("name", { ascending: true });
  if (error) throw error;
  return data || [];
}

export async function createCloudFolder({ name, area = "games" }) {
  const user = await getCloudUser();
  const cleanName = String(name || "").normalize("NFC").trim();
  if (!cleanName || cleanName.length > 40) {
    throw new Error("Le nom du dossier doit contenir entre 1 et 40 caractères.");
  }
  const { data, error } = await getCloudClient()
    .from("motamii_folders")
    .insert({ user_id: user.id, area: area === "ideas" ? "ideas" : "games", name: cleanName })
    .select("id,user_id,area,name,created_at")
    .single();
  if (error) {
    if (error.code === "23505") throw new Error("Ce dossier existe déjà dans cet espace.");
    throw error;
  }
  return data;
}

export async function deleteCloudFolder(folder) {
  const user = await getCloudUser();
  const api = getCloudClient();
  if (!folder?.id || folder.user_id !== user.id || !["ideas", "games"].includes(folder.area)) {
    throw new Error("Suppression refusée : ce dossier n'appartient pas à ton compte.");
  }
  const { data: current, error: readError } = await api.from("motamii_folders")
    .select("id,user_id,area,name")
    .eq("id", folder.id).eq("user_id", user.id).single();
  if (readError) throw readError;

  // Les éléments, y compris ceux de la corbeille, restent dans le compte et passent dans Général.
  const { error: moveError } = await api.from("motamii_items")
    .update({ folder: "Général", updated_at: new Date().toISOString() })
    .eq("user_id", user.id).eq("area", current.area).eq("folder", current.name);
  if (moveError) throw new Error("Le contenu n'a pas pu être déplacé dans Général. Le dossier est conservé. Détail : " + moveError.message);

  const { error: deleteError } = await api.from("motamii_folders")
    .delete().eq("id", current.id).eq("user_id", user.id);
  if (deleteError) throw new Error("Le contenu est maintenant dans Général, mais le dossier n'a pas pu être supprimé. Actualise puis réessaie. Détail : " + deleteError.message);
}

export async function listTrashItems() {
  const user = await getCloudUser();
  const { data, error } = await getCloudClient()
    .from("motamii_items")
    .select("id,user_id,kind,area,category,name,folder,mime_type,size_bytes,storage_path,storage_provider,note_content,created_at,updated_at,deleted_at")
    .eq("user_id", user.id)
    .not("deleted_at", "is", null)
    .order("deleted_at", { ascending: false });
  if (error) throw error;
  return data || [];
}

export async function getCloudStorageUsage() {
  await getCloudUser();
  const { data, error } = await getCloudClient().rpc("motamii_storage_usage");
  if (error) {
    throw new Error("La protection du quota Motamii n'est pas encore installée dans Supabase. Aucun envoi cloud n'est autorisé tant que cette protection n'est pas active. Détail : " + error.message);
  }
  const usage = Array.isArray(data) ? data[0] : data;
  const used = Number(usage?.used_bytes);
  const limit = Number(usage?.limit_bytes);
  const available = Number(usage?.available_bytes);
  if (
    !usage ||
    !Number.isSafeInteger(used) ||
    !Number.isSafeInteger(limit) ||
    !Number.isSafeInteger(available) ||
    used < 0 ||
    limit !== 734003200 ||
    available !== Math.max(0, limit - used)
  ) {
    throw new Error("Le quota partagé est incomplet ou incohérent. Par sécurité, aucun envoi cloud n'est autorisé.");
  }
  return { used_bytes: used, limit_bytes: limit, available_bytes: available };
}

export async function addCloudNote({ name, folder, text, area = "ideas", category = "other" }) {
  const user = await getCloudUser();
  const row = {
    user_id: user.id,
    kind: "note",
    area: area === "games" ? "games" : "ideas",
    category: safeCategory(category),
    name: String(name).slice(0, 180),
    folder: String(folder || "Général").slice(0, 40),
    note_content: String(text).slice(0, 50000)
  };
  const { data, error } = await getCloudClient()
    .from("motamii_items").insert(row)
    .select("id,kind,area,category,name,folder,note_content,created_at,updated_at").single();
  if (error) throw error;
  return data;
}

async function uploadCloudObject(api, file, path, onProgress, originalName = file.name) {
  const contentType = file.type || "application/octet-stream";
  if (file.size <= 6 * 1024 * 1024) {
    // Le chemin contient un UUID neuf pour chaque ajout : upsert permet de retenter proprement
    // si le serveur a reçu le fichier mais que la réponse réseau s’est perdue.
    let lastError;
    for (let attempt = 1; attempt <= 3; attempt++) {
      const { error } = await api.storage.from(BUCKET).upload(path, file, { contentType, upsert: true });
      if (!error) {
        if (onProgress) onProgress(file.size, file.size);
        return path;
      }
      lastError = error;
      if (String(error?.message || "").includes("MOTAMII_STORAGE_LIMIT")) {
        throw new Error("Stockage Motamii plein : l'envoi a été bloqué par la protection commune. Supprime définitivement un ancien fichier dans la corbeille, puis réessaie.");
      }
      if (String(error?.message || "").includes("MOTAMII_STORAGE_SIZE_UNKNOWN")) {
        throw new Error("Envoi bloqué par sécurité : Motamii ne peut pas vérifier la taille de tous les fichiers déjà stockés. Aucun nouvel envoi n'est autorisé tant que le stockage n'a pas été vérifié.");
      }
      if (attempt < 3) await new Promise(resolve => setTimeout(resolve, attempt * 1200));
    }
    throw new Error("Envoi interrompu après 3 tentatives. Réessaie avec le même fichier. Détail : " + (lastError?.message || "erreur réseau"));
  }
  const { data: sessionData, error: sessionError } = await api.auth.getSession();
  if (sessionError) throw sessionError;
  const session = sessionData.session;
  if (!session?.access_token) throw new Error("Ta session a expiré. Reconnecte-toi.");
  const projectUrl = new URL(SUPABASE_URL);
  const projectRef = projectUrl.hostname.split(".")[0];
  if (!projectRef || !projectUrl.hostname.endsWith(".supabase.co")) {
    throw new Error("L'adresse Supabase doit être l'URL standard du projet pour l'envoi des gros fichiers.");
  }
  const { Upload } = await import("https://esm.sh/tus-js-client@4.3.1");
  let storedPath = path;
  try {
    await new Promise(async (resolve, reject) => {
      const upload = new Upload(file, {
        endpoint: "https://" + projectRef + ".storage.supabase.co/storage/v1/upload/resumable",
        retryDelays: [0, 3000, 5000, 10000, 20000],
        headers: { authorization: "Bearer " + session.access_token, apikey: SUPABASE_PUBLISHABLE_KEY },
        metadata: { bucketName: BUCKET, objectName: path, contentType, cacheControl: "3600" },
        uploadDataDuringCreation: true,
        removeFingerprintOnSuccess: true,
        chunkSize: 6 * 1024 * 1024,
        onError: reject,
        onProgress: (sent, total) => { if (onProgress) onProgress(sent, total); },
        onSuccess: resolve
      });
      try {
        const previous = await upload.findPreviousUploads();
        const previousPath = previous.find(entry => {
          const candidate = entry.metadata?.objectName;
          return typeof candidate === "string"
            && entry.metadata?.bucketName === BUCKET
            && entry.size === file.size
            && candidate.startsWith(path.slice(0, path.lastIndexOf("/") + 1))
            && candidate.endsWith("-" + safeFileName(originalName));
        });
        if (previousPath) {
          storedPath = previousPath.metadata.objectName;
          upload.resumeFromPreviousUpload(previousPath);
        }
        upload.start();
      } catch (error) { reject(error); }
    });
  } catch (error) {
    const detail = String(error?.message || error || "");
    if (detail.includes("MOTAMII_STORAGE_LIMIT")) {
      throw new Error("Stockage Motamii plein : l'envoi du gros fichier a été bloqué par la protection commune. Supprime définitivement un ancien fichier dans la corbeille, puis réessaie.");
    }
    if (detail.includes("MOTAMII_STORAGE_SIZE_UNKNOWN")) {
      throw new Error("Envoi bloqué par sécurité : Motamii ne peut pas vérifier la taille de tous les fichiers déjà stockés. Aucun nouvel envoi n'est autorisé tant que le stockage n'a pas été vérifié.");
    }
    throw error;
  }
  return storedPath;
}

export async function addCloudFile({ file, name, folder, area = "games", category = "other", onProgress }) {
  const user = await getCloudUser();
  if (!(file instanceof File) || !Number.isSafeInteger(file.size) || file.size <= 0) {
    throw new Error("Fichier invalide ou vide : aucun envoi n'a été lancé.");
  }
  const quota = await getCloudStorageUsage();
  if (file.size > quota.available_bytes) {
    throw new Error("Stockage Motamii presque plein ou plein. Il reste " + formatQuotaBytes(quota.available_bytes) + " ; ce fichier demande " + formatQuotaBytes(file.size) + ". Supprime définitivement un ancien fichier dans la corbeille pour libérer de la place, puis réessaie.");
  }
  // Arborescence cloud : compte / espace / catégorie / dossier / fichier unique.
  // Le premier segment reste toujours l’UUID du compte pour respecter les règles RLS/Storage.
  const safeFolder = safeFileName(folder || "General").slice(0, 40) || "General";
  const path = [user.id, area === "ideas" ? "ideas" : "games", safeCategory(category), safeFolder, crypto.randomUUID() + "-" + safeFileName(name || file.name)].join("/");
  const api = getCloudClient();
  const useR2 = Boolean(getWorkerUrl());
  let storedPath;
  if (useR2) {
    try {
      await uploadR2Object(file, path, onProgress);
      storedPath = path;
    } catch (error) {
      try { await deleteR2Orphan(path); } catch {}
      throw error;
    }
  } else {
    storedPath = await uploadCloudObject(api, file, path, onProgress, name || file.name);
  }
  const row = {
    user_id: user.id,
    kind: "file",
    area: area === "ideas" ? "ideas" : "games",
    category: safeCategory(category),
    name: String(name || file.name).slice(0, 180),
    folder: String(folder || "Général").slice(0, 40),
    mime_type: file.type || "application/octet-stream",
    size_bytes: file.size,
    storage_path: storedPath,
    storage_provider: useR2 ? "r2" : "supabase"
  };
  const { data, error } = await api.from("motamii_items")
    .insert(row)
    .select("id,kind,area,category,name,folder,mime_type,size_bytes,storage_path,storage_provider,created_at,updated_at").single();
  if (error) {
    const cleanup = useR2 ? await deleteR2Orphan(storedPath).then(() => ({ error: null })).catch(cleanupError => ({ error: cleanupError })) : await api.storage.from(BUCKET).remove([storedPath]);
    if (cleanup.error) {
      throw new Error("La fiche du fichier n'a pas pu être enregistrée. Le fichier envoyé peut rester temporairement dans le stockage ; conserve le nom et contacte l'adulte responsable avant de réessayer. Détail : " + error.message);
    }
    throw error;
  }
  return data;
}

export async function getCloudFileUrl(item, download = false) {
  if (!item || item.kind !== "file" || !item.storage_path) {
    throw new Error("Ce fichier cloud est introuvable.");
  }
  await getCloudUser();
  if (item.storage_provider === "r2") {
    const response = await workerRequest("/download-token?item=" + encodeURIComponent(item.id) + "&inline=" + (download ? "0" : "1"));
    const result = await response.json();
    if (!result?.url) throw new Error("Lien temporaire de téléchargement indisponible.");
    return result.url;
  }
  const options = download ? { download: String(item.name || "fichier").slice(0, 180) } : {};
  const { data, error } = await getCloudClient().storage.from(BUCKET)
    .createSignedUrl(item.storage_path, 600, options);
  if (error) throw error;
  if (!data?.signedUrl) throw new Error("Lien temporaire du fichier indisponible.");
  return data.signedUrl;
}

export async function downloadCloudFile(item) {
  if (!item || item.kind !== "file" || !item.storage_path) {
    throw new Error("Ce fichier cloud est introuvable.");
  }
  await getCloudUser();
  if (item.storage_provider === "r2") {
    const blob = await fetchR2Blob(item);
    if (Number.isFinite(Number(item.size_bytes)) && blob.size !== Number(item.size_bytes)) throw new Error("La taille reçue ne correspond pas à la fiche du fichier. Réessaie et vérifie l’original.");
    return blob;
  }
  const { data, error } = await getCloudClient().storage.from(BUCKET).download(item.storage_path);
  if (error) throw error;
  if (Number.isFinite(Number(item.size_bytes)) && data.size !== Number(item.size_bytes)) {
    throw new Error("La taille reçue ne correspond pas à la fiche du fichier. La copie n'a pas été téléchargée ; réessaie et vérifie l'original.");
  }
  return data;
}

export async function updateCloudItem(itemId, changes) {
  await getCloudUser();
  const safe = {};
  if (typeof changes.name === "string") safe.name = changes.name.slice(0, 180);
  if (changes.area === "ideas" || changes.area === "games") safe.area = changes.area;
  if (typeof changes.category === "string") safe.category = safeCategory(changes.category);
  if (typeof changes.folder === "string") safe.folder = changes.folder.slice(0, 40) || "Général";
  if (typeof changes.note_content === "string") safe.note_content = changes.note_content.slice(0, 5000);
  safe.updated_at = new Date().toISOString();
  const { data, error } = await getCloudClient().from("motamii_items")
    .update(safe).eq("id", itemId)
    .select("id,kind,area,category,name,folder,mime_type,size_bytes,storage_path,storage_provider,note_content,created_at,updated_at").single();
  if (error) throw error;
  return data;
}

export async function deleteCloudItem(item) {
  const user = await getCloudUser();
  if (!item || !item.id || item.user_id !== user.id || item.deleted_at) {
    throw new Error("Mise à la corbeille refusée : cet élément n'appartient pas à ton compte ou s'y trouve déjà.");
  }
  const { data, error } = await getCloudClient().from("motamii_items")
    .update({ deleted_at: new Date().toISOString(), updated_at: new Date().toISOString() })
    .eq("id", item.id).eq("user_id", user.id).is("deleted_at", null)
    .select("id").single();
  if (error) throw error;
  if (!data) throw new Error("Élément introuvable. Actualise la bibliothèque.");
}

export async function restoreCloudItem(item) {
  const user = await getCloudUser();
  if (!item || !item.id || item.user_id !== user.id || !item.deleted_at) {
    throw new Error("Restauration refusée : cet élément n'est pas dans ta corbeille.");
  }
  const { data, error } = await getCloudClient().from("motamii_items")
    .update({ deleted_at: null, updated_at: new Date().toISOString() })
    .eq("id", item.id).eq("user_id", user.id).not("deleted_at", "is", null)
    .select("id").single();
  if (error) throw error;
  if (!data) throw new Error("Élément introuvable dans la corbeille. Actualise la page.");
}

export async function permanentlyDeleteCloudItem(item) {
  const user = await getCloudUser();
  const api = getCloudClient();
  if (!item || !item.id || item.user_id !== user.id || !item.deleted_at) {
    throw new Error("Suppression définitive refusée : place d'abord l'élément dans la corbeille.");
  }

  // Relit la fiche côté serveur : ne se fie pas aux données potentiellement anciennes de l'écran.
  const { data: current, error: readError } = await api.from("motamii_items")
    .select("id,user_id,kind,storage_path,storage_provider,deleted_at")
    .eq("id", item.id).eq("user_id", user.id)
    .not("deleted_at", "is", null).single();
  if (readError) throw readError;

  // Supprime d'abord le binaire. Si le stockage refuse, la fiche et ses partages restent intacts.
  if (current.kind === "file" && current.storage_path) {
    const storageError = current.storage_provider === "r2"
      ? await workerRequest("/objects", { method: "DELETE", headers: { "x-motamii-item": current.id } }).then(() => null).catch(error => error)
      : (await api.storage.from(BUCKET).remove([current.storage_path])).error;
    if (storageError) {
      throw new Error("Le fichier est toujours dans la corbeille : le stockage n'a pas confirmé sa suppression. Réessaie plus tard. Détail : " + storageError.message);
    }
  }

  // La ligne n'est supprimée qu'après le succès du stockage, pour éviter de perdre les partages
  // si la suppression du fichier échoue.
  const { data, error } = await api.from("motamii_items")
    .delete().eq("id", current.id).eq("user_id", user.id)
    .not("deleted_at", "is", null).select("id").single();
  if (error) {
    throw new Error("Le fichier a été retiré du stockage, mais sa fiche est encore dans la corbeille. Actualise puis relance la suppression définitive. Détail : " + error.message);
  }
  if (!data) throw new Error("La fiche n'a pas été supprimée. Actualise la corbeille puis réessaie.");
}

export async function getMyShareCode() {
  await getCloudUser();
  const { data, error } = await getCloudClient().rpc("motamii_my_share_code");
  if (error) throw error;
  return data;
}

export async function shareCloudItem(itemId, shareCode) {
  await getCloudUser();
  const code = String(shareCode || "").trim();
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(code)) {
    throw new Error("Le code doit être un code Motamii complet.");
  }
  const { error } = await getCloudClient().rpc("motamii_share_item", { p_item_id: itemId, p_share_code: code });
  if (error) throw error;
}

export async function listIncomingShares() {
  const user = await getCloudUser();
  const { data, error } = await getCloudClient().from("motamii_shares")
    .select("id,created_at,item:motamii_items!inner(id,user_id,kind,area,category,name,folder,mime_type,size_bytes,storage_path,storage_provider,note_content,created_at)")
    .eq("recipient_id", user.id)
    .order("created_at", { ascending: false });
  if (error) throw error;
  return (data || []).filter(share => share.item).map(share => ({ ...share.item, share_id: share.id, shared_at: share.created_at }));
}

export async function listOutgoingShares() {
  const user = await getCloudUser();
  const { data, error } = await getCloudClient().from("motamii_shares")
    .select("id,created_at,recipient_id,item:motamii_items!inner(id,name,kind)")
    .eq("owner_id", user.id)
    .order("created_at", { ascending: false });
  if (error) throw error;
  return data || [];
}

export async function revokeCloudShare(shareId) {
  await getCloudUser();
  const { error } = await getCloudClient().from("motamii_shares").delete().eq("id", shareId);
  if (error) throw error;
}

export async function signOutCloud() {
  const { error } = await getCloudClient().auth.signOut();
  if (error) throw error;
}
