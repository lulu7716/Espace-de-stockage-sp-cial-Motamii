-- Motamii — préparation du stockage cloud Supabase
-- À exécuter dans le SQL Editor du projet Supabase.
-- Le bucket reste privé et chaque utilisateur ne voit que ses propres éléments.

create table if not exists public.motamii_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('file', 'note')),
  area text not null default 'games' check (area in ('ideas', 'games')),
  name text not null,
  folder text not null default 'Général',
  mime_type text,
  size_bytes bigint,
  storage_path text,
  note_content text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint motamii_item_content_check check (
    (kind = 'file' and storage_path is not null and note_content is null)
    or
    (kind = 'note' and storage_path is null and note_content is not null)
  ),
  constraint motamii_item_size_check check (size_bytes is null or size_bytes >= 0)
);

create index if not exists motamii_items_user_created_idx
  on public.motamii_items (user_id, created_at desc);

-- Fournisseur du binaire : les lignes existantes restent sur Supabase pendant la migration progressive.
alter table public.motamii_items add column if not exists storage_provider text not null default 'supabase';
alter table public.motamii_items drop constraint if exists motamii_items_storage_provider_check;
alter table public.motamii_items add constraint motamii_items_storage_provider_check check (storage_provider in ('supabase', 'r2'));

-- Corbeille Motamii : la suppression normale conserve l'élément pendant sa période de rétention.
alter table public.motamii_items add column if not exists deleted_at timestamptz;
create index if not exists motamii_items_trash_idx
  on public.motamii_items (user_id, deleted_at)
  where deleted_at is not null;


alter table public.motamii_items enable row level security;

drop policy if exists "Users can read their own Motamii items" on public.motamii_items;
create policy "Users can read their own Motamii items"
  on public.motamii_items for select
  to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Users can add their own Motamii items" on public.motamii_items;
create policy "Users can add their own Motamii items"
  on public.motamii_items for insert
  to authenticated
  with check (
    (select auth.uid()) = user_id
    and (kind = 'note' or (kind = 'file' and (storage.foldername(storage_path))[1] = (select auth.uid())::text))
  );

drop policy if exists "Users can update their own Motamii items" on public.motamii_items;
create policy "Users can update their own Motamii items"
  on public.motamii_items for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check (
    (select auth.uid()) = user_id
    and (kind = 'note' or (kind = 'file' and (storage.foldername(storage_path))[1] = (select auth.uid())::text))
  );

drop policy if exists "Users can delete their own Motamii items" on public.motamii_items;
create policy "Users can delete their own Motamii items"
  on public.motamii_items for delete
  to authenticated
  using ((select auth.uid()) = user_id);

-- Bucket privé : les fichiers ne sont pas publiquement accessibles.
insert into storage.buckets (id, name, public)
values ('motamii-files', 'motamii-files', false)
on conflict (id) do update set public = false;

drop policy if exists "Users can read their own Motamii files" on storage.objects;
create policy "Users can read their own Motamii files"
  on storage.objects for select
  to authenticated
  using (
    bucket_id = 'motamii-files'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "Users can upload their own Motamii files" on storage.objects;
create policy "Users can upload their own Motamii files"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'motamii-files'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "Users can update their own Motamii files" on storage.objects;
create policy "Users can update their own Motamii files"
  on storage.objects for update
  to authenticated
  using (
    bucket_id = 'motamii-files'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'motamii-files'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "Users can delete their own Motamii files" on storage.objects;
create policy "Users can delete their own Motamii files"
  on storage.objects for delete
  to authenticated
  using (
    bucket_id = 'motamii-files'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );


-- Migration sans perte pour les projets Motamii déjà créés.
alter table public.motamii_items add column if not exists area text not null default 'games';
alter table public.motamii_items drop constraint if exists motamii_items_area_check;
alter table public.motamii_items add constraint motamii_items_area_check check (area in ('ideas', 'games'));


-- Catégories de bibliothèque : migration sans perte.
alter table public.motamii_items add column if not exists category text not null default 'other';
alter table public.motamii_items drop constraint if exists motamii_items_category_check;
alter table public.motamii_items add constraint motamii_items_category_check check (category in ('game','scratch','image','audio','video','texture','document','archive','other'));

-- Index de navigation créé après l'ajout des colonnes nécessaires.
create index if not exists motamii_items_library_browse_idx
  on public.motamii_items (user_id, area, category, folder, created_at desc)
  where deleted_at is null;

-- Renforcement supplémentaire : privilèges SQL et index de bibliothèque.
alter table public.motamii_items enable row level security;
alter table public.motamii_items force row level security;
revoke all on table public.motamii_items from anon;
grant select, insert, update, delete on table public.motamii_items to authenticated;
create index if not exists motamii_items_user_area_category_idx
  on public.motamii_items (user_id, area, category, created_at desc);

-- Partage privé par code d'invitation : aucune URL publique de fichier.
create table if not exists public.motamii_profiles (user_id uuid primary key references auth.users(id) on delete cascade, share_code uuid not null unique default gen_random_uuid(), created_at timestamptz not null default now());
alter table public.motamii_profiles enable row level security;
alter table public.motamii_profiles force row level security;
drop policy if exists "Users can read their own Motamii profile" on public.motamii_profiles;
create policy "Users can read their own Motamii profile" on public.motamii_profiles for select to authenticated using ((select auth.uid()) = user_id);
revoke all on public.motamii_profiles from anon, authenticated;
grant select on public.motamii_profiles to authenticated;
insert into public.motamii_profiles (user_id) select id from auth.users on conflict (user_id) do nothing;
create or replace function public.motamii_create_profile() returns trigger language plpgsql security definer set search_path = public, pg_temp as $$ begin insert into public.motamii_profiles (user_id) values (new.id) on conflict (user_id) do nothing; return new; end; $$;
drop trigger if exists motamii_auth_profile on auth.users;
create trigger motamii_auth_profile after insert on auth.users for each row execute function public.motamii_create_profile();
create table if not exists public.motamii_shares (id uuid primary key default gen_random_uuid(), item_id uuid not null references public.motamii_items(id) on delete cascade, owner_id uuid not null references auth.users(id) on delete cascade, recipient_id uuid not null references auth.users(id) on delete cascade, created_at timestamptz not null default now(), unique (item_id, recipient_id), constraint motamii_share_not_self check (owner_id <> recipient_id));
create index if not exists motamii_shares_recipient_idx on public.motamii_shares (recipient_id, created_at desc);
create index if not exists motamii_shares_owner_idx on public.motamii_shares (owner_id, created_at desc);
alter table public.motamii_shares enable row level security;
alter table public.motamii_shares force row level security;
drop policy if exists "Users can view their Motamii shares" on public.motamii_shares;
create policy "Users can view their Motamii shares" on public.motamii_shares for select to authenticated using ((select auth.uid()) = owner_id or (select auth.uid()) = recipient_id);
drop policy if exists "Owners can revoke their Motamii shares" on public.motamii_shares;
create policy "Owners can revoke their Motamii shares" on public.motamii_shares for delete to authenticated using ((select auth.uid()) = owner_id);
revoke all on public.motamii_shares from anon, authenticated;
grant select, delete on public.motamii_shares to authenticated;
drop policy if exists "Recipients can read items shared with them" on public.motamii_items;
create policy "Recipients can read items shared with them" on public.motamii_items for select to authenticated using (deleted_at is null and exists (select 1 from public.motamii_shares s where s.item_id = motamii_items.id and s.recipient_id = (select auth.uid())));
create or replace function public.motamii_my_share_code() returns uuid language sql stable security definer set search_path = public, pg_temp as $$ select share_code from public.motamii_profiles where user_id = (select auth.uid()); $$;
revoke all on function public.motamii_my_share_code() from public, anon;
grant execute on function public.motamii_my_share_code() to authenticated;
create or replace function public.motamii_share_item(p_item_id uuid, p_share_code uuid) returns void language plpgsql security definer set search_path = public, pg_temp as $$ declare v_owner uuid; v_recipient uuid; begin if auth.uid() is null then raise exception 'Connexion requise.'; end if; select user_id into v_owner from public.motamii_items where id = p_item_id and deleted_at is null; if v_owner is null or v_owner <> auth.uid() then raise exception 'Tu ne peux partager que tes propres éléments.'; end if; select user_id into v_recipient from public.motamii_profiles where share_code = p_share_code; if v_recipient is null then raise exception 'Code Motamii introuvable.'; end if; if v_recipient = auth.uid() then raise exception 'Tu ne peux pas partager avec ton propre compte.'; end if; insert into public.motamii_shares (item_id, owner_id, recipient_id) values (p_item_id, auth.uid(), v_recipient) on conflict (item_id, recipient_id) do nothing; end; $$;
revoke all on function public.motamii_share_item(uuid, uuid) from public, anon;
grant execute on function public.motamii_share_item(uuid, uuid) to authenticated;
drop policy if exists "Recipients can download shared Motamii files" on storage.objects;
create policy "Recipients can download shared Motamii files" on storage.objects for select to authenticated using (
  bucket_id = 'motamii-files'
  and exists (
    select 1
    from public.motamii_items i
    join public.motamii_shares s on s.item_id = i.id
    where i.storage_path = storage.objects.name
      and i.kind = 'file'
      and i.deleted_at is null
      and s.owner_id = i.user_id
      and s.recipient_id = (select auth.uid())
      and (storage.foldername(storage.objects.name))[1] = i.user_id::text
  )
);

revoke all on function public.motamii_create_profile() from public, anon, authenticated;

-- Protection commune du stockage Motamii.
-- Plafond applicatif conservateur : 700 Mio pour garder une marge sous le quota gratuit.
-- Le contrôle PostgreSQL protège aussi les envois directs et les comptes simultanés.
update storage.buckets
set public = false, file_size_limit = 52428800
where id = 'motamii-files';

create or replace function public.motamii_storage_usage()
returns jsonb
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_unknown bigint;
begin
  if auth.uid() is null then
    raise exception 'Connexion requise.';
  end if;

  select count(*) into v_unknown
  from storage.objects
  where bucket_id = 'motamii-files'
    and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: impossible de vérifier la taille de certains fichiers. Envoi bloqué par sécurité.';
  end if;

  select coalesce(sum(coalesce(metadata->>'size', metadata->>'contentLength')::bigint), 0)::bigint
  into v_used
  from storage.objects
  where bucket_id = 'motamii-files';

  return jsonb_build_object(
    'used_bytes', v_used,
    'limit_bytes', v_limit,
    'available_bytes', greatest(v_limit - v_used, 0)
  );
end;
$$;

revoke all on function public.motamii_storage_usage() from public, anon;
grant execute on function public.motamii_storage_usage() to authenticated;

create or replace function public.motamii_enforce_storage_cap()
returns trigger
language plpgsql
security definer
set search_path = storage, public, pg_temp
as $$
declare
  v_limit bigint := 734003200;
  v_used bigint;
  v_new_size bigint;
  v_unknown bigint;
begin
  if new.bucket_id <> 'motamii-files' then
    return new;
  end if;

  -- Un seul calcul de quota à la fois : évite le dépassement par envois simultanés.
  perform pg_advisory_xact_lock(7340032, 1);

  if coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~ '^[0-9]+ then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille du nouveau fichier inconnue. Envoi bloqué par sécurité.';
  end if;
  v_new_size := coalesce(new.metadata->>'size', new.metadata->>'contentLength')::bigint;

  if tg_op = 'INSERT' then
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$');

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and not (coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+);

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
);

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files';
  else
    select count(*) into v_unknown
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id
      and coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~ '^[0-9]+;

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(metadata->>'size', metadata->>'contentLength') ~ '^[0-9]+$'
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
;

    select coalesce(sum(
      case
        when coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') ~ '^[0-9]+
          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();

          then coalesce(metadata->>'size', metadata->>'contentLength')::bigint
        else 0
      end
    ), 0)::bigint
    into v_used
    from storage.objects
    where bucket_id = 'motamii-files'
      and id <> old.id;
  end if;

  if v_unknown > 0 then
    raise exception 'MOTAMII_STORAGE_SIZE_UNKNOWN: taille de fichiers existants inconnue. Envoi bloqué par sécurité.';
  end if;

  if v_used + v_new_size > v_limit then
    raise exception using
      errcode = 'P0001',
      message = 'MOTAMII_STORAGE_LIMIT: Stockage Motamii plein. Supprime définitivement un fichier de la corbeille pour libérer de la place.';
  end if;

  return new;
end;
$$;

revoke all on function public.motamii_enforce_storage_cap() from public, anon, authenticated;

drop trigger if exists motamii_storage_cap_guard on storage.objects;
create trigger motamii_storage_cap_guard
before insert or update of metadata, bucket_id, name
on storage.objects
for each row
execute function public.motamii_enforce_storage_cap();
