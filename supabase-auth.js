import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  SUPABASE_URL,
  SUPABASE_PUBLISHABLE_KEY,
  ALLOW_SIGN_UP
} from "./supabase-config.js";

const configured = Boolean(SUPABASE_URL && SUPABASE_PUBLISHABLE_KEY);
export const supabase = configured
  ? createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true
      }
    })
  : null;

export function isSupabaseConfigured() {
  return configured;
}

function requireClient() {
  if (!supabase) {
    throw new Error(
      "Supabase n'est pas encore configuré. Complète supabase-config.js localement."
    );
  }
  return supabase;
}

export async function getCurrentUser() {
  const client = requireClient();
  const { data, error } = await client.auth.getUser();
  if (error) throw error;
  return data.user;
}

export async function signIn(email, password) {
  const client = requireClient();
  const { data, error } = await client.auth.signInWithPassword({
    email: email.trim(),
    password
  });
  if (error) throw error;
  return data.user;
}

export async function signUp(email, password) {
  if (!ALLOW_SIGN_UP) {
    throw new Error(
      "La création de comptes est désactivée pour le moment."
    );
  }
  const client = requireClient();
  const { data, error } = await client.auth.signUp({
    email: email.trim(),
    password
  });
  if (error) throw error;
  return data;
}

export async function signOut() {
  const client = requireClient();
  const { error } = await client.auth.signOut();
  if (error) throw error;
}

export function onAuthStateChange(callback) {
  const client = requireClient();
  const { data } = client.auth.onAuthStateChange((event, session) => {
    callback({ event, user: session?.user ?? null });
  });
  return () => data.subscription.unsubscribe();
}
