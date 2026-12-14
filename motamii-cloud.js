// Motamii — couche de stockage cloud Supabase.
// Utilise uniquement l'URL et la clé publique configurées sur l'appareil.
// La sécurité réelle repose sur les politiques RLS et Storage du projet Supabase.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CONFIG_KEY = "motamii-supabase-public-config";
const BUCKET = "motamii-files";
let client = null;

export function getCloudClient() {
  if (client) return client;
  let config;
  try {
    config = JSON.parse(localStorage.getItem(CONFIG_KEY) || "{}");
  } catch {
    throw new Error("La configuration Motamii est illisible.");
  }
  if (!config.url || !config.key) {
    throw new Error("Configure d'abord Supabase depuis la page « Mon compte ».");
  }
  client = createClient(config.url, config.key, {
    auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true }
  });
  return client;
}

export async function getCloudUser() {
  const { data, error } = await getCloudClient().auth.getUser();
  if (error) throw error;
  if (!data.user) throw new Error("Connecte-toi à ton compte Motamii.");
  return data.user;
}

function safeFileName(name) {
  return String(name || "fichier").normalize("NFKC").replace(/[^a-zA-Z0-9._-]/g, "_").slice(0, 120) || "fichier";
}

export async function listCloudItems() {
  await getCloudUser();
  const { data, error } = await getCloudClient()
    .from("motamii_items")
    .select("id,kind,area,name,folder,mime_type,size_bytes,storage_path,note_content,created_at,updated_at")
    .order("created_at", { ascending: false });
  if (error) throw error;
  return data || [];
}

export async function addCloudNote({ name, folder, text, area = "ideas" }) {
  const user = await getCloudUser();
  const row = {
    user_id: user.id,
    kind: "note",
    area: area === "games" ? "games" : "ideas",
    name: String(name).slice(0, 180),
    folder: String(folder || "Général").slice(0, 40),
    note_content: String(text).slice(0, 5000)
  };
  const { data, error } = await getCloudClient()
    .from("motamii_items").insert(row)
    .select("id,kind,name,folder,note_content,created_at,updated_at").single();
  if (error) throw error;
  return data;
}

export async function addCloudFile({ file, name, folder, area = "games" }) {
  const user = await getCloudUser();
  const path = user.id + "/" + crypto.randomUUID() + "-" + safeFileName(name || file.name);
  const api = getCloudClient();
  const { error: uploadError } = await api.storage.from(BUCKET).upload(path, file, {
    contentType: file.type || "application/octet-stream",
    upsert: false
  });
  if (uploadError) throw uploadError;
  const row = {
    user_id: user.id,
    kind: "file",
    area: area === "ideas" ? "ideas" : "games",
    name: String(name || file.name).slice(0, 180),
    folder: String(folder || "Général").slice(0, 40),
    mime_type: file.type || "application/octet-stream",
    size_bytes: file.size,
    storage_path: path
  };
  const { data, error } = await api.from("motamii_items")
    .insert(row)
    .select("id,kind,name,folder,mime_type,size_bytes,storage_path,created_at,updated_at").single();
  if (error) {
    await api.storage.from(BUCKET).remove([path]);
    throw error;
  }
  return data;
}

export async function downloadCloudFile(item) {
  if (!item || item.kind !== "file" || !item.storage_path) {
    throw new Error("Ce fichier cloud est introuvable.");
  }
  await getCloudUser();
  const { data, error } = await getCloudClient().storage.from(BUCKET).download(item.storage_path);
  if (error) throw error;
  return data;
}

export async function updateCloudItem(itemId, changes) {
  await getCloudUser();
  const safe = {};
  if (typeof changes.name === "string") safe.name = changes.name.slice(0, 180);
  if (changes.area === "ideas" || changes.area === "games") safe.area = changes.area;
  if (typeof changes.folder === "string") safe.folder = changes.folder.slice(0, 40) || "Général";
  if (typeof changes.note_content === "string") safe.note_content = changes.note_content.slice(0, 5000);
  safe.updated_at = new Date().toISOString();
  const { data, error } = await getCloudClient().from("motamii_items")
    .update(safe).eq("id", itemId)
    .select("id,kind,name,folder,mime_type,size_bytes,storage_path,note_content,created_at,updated_at").single();
  if (error) throw error;
  return data;
}

export async function deleteCloudItem(item) {
  await getCloudUser();
  const api = getCloudClient();
  if (item.kind === "file" && item.storage_path) {
    const { error } = await api.storage.from(BUCKET).remove([item.storage_path]);
    if (error) throw error;
  }
  const { error } = await api.from("motamii_items").delete().eq("id", item.id);
  if (error) throw error;
}

export async function signOutCloud() {
  const { error } = await getCloudClient().auth.signOut();
  if (error) throw error;
}
