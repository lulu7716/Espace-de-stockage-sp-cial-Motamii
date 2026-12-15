import { createSupabaseContext } from "npm:@supabase/server@1";

const BUCKET = "motamii-files";
const MAX_FILE_BYTES = 50 * 1024 * 1024;
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Max-Age": "86400",
  "Content-Type": "application/json; charset=utf-8",
};

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: corsHeaders });
}

function fail(message: string, status = 400) {
  return json({ error: message }, status);
}

function safeText(value: unknown, max: number) {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

function isUuid(value: string) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value);
}

function safeFileName(value: string) {
  return value.normalize("NFKC").replace(/[^a-zA-Z0-9._-]/g, "_").slice(0, 120) || "fichier";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });

  const { data: ctx, error: authError } = await createSupabaseContext(req, { auth: "user" });
  if (authError || !ctx?.userClaims?.sub || !ctx.supabase) {
    return fail("Connexion Motamii requise. Envoie un jeton utilisateur valide.", 401);
  }

  const supabase = ctx.supabase;
  const userId = ctx.userClaims.sub as string;
  const url = new URL(req.url);
  const parts = url.pathname.split("/").filter(Boolean);
  const route = parts.slice(parts.indexOf("motamii-api") + 1);
  const method = req.method;

  try {
    if (method === "GET" && route.join("/") === "v1/me") {
      return json({ id: userId, email: ctx.userClaims.email ?? null });
    }

    if (method === "GET" && route.join("/") === "v1/items") {
      const { data, error } = await supabase
        .from("motamii_items")
        .select("id,user_id,kind,area,category,name,folder,mime_type,size_bytes,note_content,created_at,updated_at,deleted_at")
        .is("deleted_at", null)
        .order("created_at", { ascending: false })
        .limit(500);
      if (error) throw error;
      return json({ items: data ?? [] });
    }

    if (method === "GET" && route.join("/") === "v1/folders") {
      const { data, error } = await supabase
        .from("motamii_folders")
        .select("id,area,name,created_at")
        .eq("user_id", userId)
        .order("name", { ascending: true })
        .limit(200);
      if (error) throw error;
      return json({ folders: data ?? [] });
    }

    if (method === "GET" && route.join("/") === "v1/quota") {
      const { data, error } = await supabase.rpc("motamii_storage_usage");
      if (error) throw error;
      return json({ quota: Array.isArray(data) ? data[0] : data });
    }

    if (method === "POST" && route.join("/") === "v1/notes") {
      const body = await req.json();
      const name = safeText(body?.name, 180);
      const noteContent = typeof body?.content === "string" ? body.content.slice(0, 50000) : "";
      const area = body?.area === "games" ? "games" : "ideas";
      const category = ["game","scratch","image","audio","video","texture","document","archive","other"].includes(body?.category) ? body.category : "other";
      const folder = safeText(body?.folder, 40) || "Général";
      if (!name || !noteContent) return fail("Le nom et le contenu de la note sont obligatoires.");
      const { data, error } = await supabase
        .from("motamii_items")
        .insert({ user_id: userId, kind: "note", area, category, name, folder, note_content: noteContent })
        .select("id,kind,area,category,name,folder,note_content,created_at,updated_at")
        .single();
      if (error) throw error;
      return json({ item: data }, 201);
    }

    if (method === "POST" && route.join("/") === "v1/folders") {
      const body = await req.json();
      const name = safeText(body?.name, 40);
      const area = body?.area === "ideas" ? "ideas" : "games";
      if (!name) return fail("Le nom du dossier est obligatoire.");
      const { data, error } = await supabase
        .from("motamii_folders")
        .insert({ user_id: userId, area, name })
        .select("id,area,name,created_at")
        .single();
      if (error) {
        if (error.code === "23505") return fail("Ce dossier existe déjà.", 409);
        throw error;
      }
      return json({ folder: data }, 201);
    }

    if (method === "POST" && route.join("/") === "v1/files/register") {
      const body = await req.json();
      const name = safeText(body?.name, 180);
      const folder = safeText(body?.folder, 40) || "Général";
      const path = safeText(body?.storage_path, 240);
      const area = body?.area === "games" ? "games" : "ideas";
      const category = ["game","scratch","image","audio","video","texture","document","archive","other"].includes(body?.category) ? body.category : "other";
      const mimeType = safeText(body?.mime_type, 120) || "application/octet-stream";
      const sizeBytes = Number(body?.size_bytes);
      if (!name || !path || !Number.isSafeInteger(sizeBytes) || sizeBytes < 0 || sizeBytes > MAX_FILE_BYTES) {
        return fail("Métadonnées de fichier invalides (taille maximale : 50 Mio).");
      }
      const prefix = userId + "/";
      if (!path.startsWith(prefix) || path.slice(prefix.length).includes("/")) {
        return fail("Le chemin du fichier doit être directement dans ton dossier utilisateur.", 403);
      }
      const objectName = path.slice(prefix.length);
      const { data: objects, error: listError } = await supabase.storage
        .from(BUCKET)
        .list(userId, { search: objectName, limit: 10 });
      if (listError) throw listError;
      const object = (objects ?? []).find((entry: any) => entry.name === objectName);
      if (!object) return fail("Fichier introuvable dans le stockage privé.", 404);
      const actualSize = Number(object.metadata?.size);
      if (!Number.isSafeInteger(actualSize) || actualSize !== sizeBytes) {
        return fail("La taille annoncée ne correspond pas au fichier stocké.", 409);
      }
      const { data, error } = await supabase
        .from("motamii_items")
        .insert({
          user_id: userId, kind: "file", area, category, name, folder,
          mime_type: mimeType, size_bytes: sizeBytes, storage_path: path,
          storage_provider: "supabase"
        })
        .select("id,kind,area,category,name,folder,mime_type,size_bytes,created_at")
        .single();
      if (error) throw error;
      return json({ item: data }, 201);
    }

    if (method === "GET" && route.length === 4 && route[0] === "v1" && route[1] === "items" && route[3] === "download") {
      const itemId = route[2];
      if (!isUuid(itemId)) return fail("Identifiant invalide.");
      const { data: item, error } = await supabase
        .from("motamii_items")
        .select("id,kind,storage_path,storage_provider,deleted_at")
        .eq("id", itemId)
        .is("deleted_at", null)
        .maybeSingle();
      if (error) throw error;
      if (!item || item.kind !== "file" || !item.storage_path || item.storage_provider !== "supabase") {
        return fail("Fichier introuvable ou non disponible.", 404);
      }
      const { data, error: signedError } = await supabase.storage
        .from(BUCKET)
        .createSignedUrl(item.storage_path, 60);
      if (signedError) throw signedError;
      return json({ url: data.signedUrl, expires_in: 60 });
    }

    if (method === "POST" && route.length === 4 && route[0] === "v1" && route[1] === "items" && route[3] === "trash") {
      const itemId = route[2];
      if (!isUuid(itemId)) return fail("Identifiant invalide.");
      const { data, error } = await supabase
        .from("motamii_items")
        .update({ deleted_at: new Date().toISOString(), updated_at: new Date().toISOString() })
        .eq("id", itemId)
        .is("deleted_at", null)
        .select("id,deleted_at")
        .maybeSingle();
      if (error) throw error;
      if (!data) return fail("Élément introuvable ou tu n'as pas le droit de le déplacer.", 404);
      return json({ item: data });
    }

    return fail("Route inconnue. Consulte API_MOTAMII.md pour les routes disponibles.", 404);
  } catch (error) {
    console.error("Motamii API error:", error);
    return fail(error instanceof Error ? error.message : "Erreur interne de l'API.", 500);
  }
});
