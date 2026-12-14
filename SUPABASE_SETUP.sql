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
  with check ((select auth.uid()) = user_id);

drop policy if exists "Users can update their own Motamii items" on public.motamii_items;
create policy "Users can update their own Motamii items"
  on public.motamii_items for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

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

-- Renforcement supplémentaire : privilèges SQL et index de bibliothèque.
alter table public.motamii_items enable row level security;
alter table public.motamii_items force row level security;
revoke all on table public.motamii_items from anon;
grant select, insert, update, delete on table public.motamii_items to authenticated;
create index if not exists motamii_items_user_area_category_idx
  on public.motamii_items (user_id, area, category, created_at desc);
