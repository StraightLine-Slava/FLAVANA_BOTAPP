-- FLAVANA · страницы «Слава» и «Аня»: статусы и общее фото.
-- Запусти целиком в Supabase → SQL Editor → Run (после schema.sql).

-- Статусы: «Хочу кушать», «Расстроена из-за…», «Хочу поехать в…»
create table if not exists public.traits (
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  person      text not null check (person in ('slava','anya')),  -- о ком
  author      text not null check (author in ('slava','anya')),  -- кто добавил
  emoji       text not null check (char_length(emoji) <= 16),
  text        text not null check (char_length(text) between 1 and 200)
);
create index if not exists traits_person on public.traits (person, created_at desc);

-- Общее фото и кто стоит слева
create table if not exists public.couple (
  id          int primary key default 1 check (id = 1),
  photo_path  text,
  slava_left  boolean not null default true,
  updated_at  timestamptz not null default now()
);
insert into public.couple(id) values (1) on conflict do nothing;

alter table public.traits enable row level security;
alter table public.couple enable row level security;

drop policy if exists "app reads traits"   on public.traits;
drop policy if exists "app adds traits"    on public.traits;
drop policy if exists "app removes traits" on public.traits;
drop policy if exists "app reads couple"   on public.couple;
drop policy if exists "app adds couple"    on public.couple;
drop policy if exists "app edits couple"   on public.couple;
create policy "app reads traits"   on public.traits for select to anon using (true);
create policy "app adds traits"    on public.traits for insert to anon with check (true);
create policy "app removes traits" on public.traits for delete to anon using (true);
create policy "app reads couple"   on public.couple for select to anon using (true);
create policy "app adds couple"    on public.couple for insert to anon with check (id = 1);
create policy "app edits couple"   on public.couple for update to anon using (id = 1) with check (id = 1);

do $$ begin
  alter publication supabase_realtime add table public.traits;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.couple;
exception when duplicate_object then null; end $$;

-- Хранилище для фото (публичное чтение по ссылке, загрузка из приложения)
insert into storage.buckets (id, name, public)
values ('flavana', 'flavana', true)
on conflict (id) do update set public = true;

drop policy if exists "flavana photo upload" on storage.objects;
create policy "flavana photo upload" on storage.objects
  for insert to anon with check (bucket_id = 'flavana');

-- Новый статус → сообщение от бота второму человеку
create or replace function public.flavana_on_trait()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  who   text := case new.author when 'slava' then 'Слава' else 'Аня' end;
  about text := case new.person when 'slava' then 'Славы' else 'Ани' end;
  msg   text;
begin
  if new.author = new.person then
    msg := who || ' сейчас: ' || new.emoji || ' ' || new.text;
  else
    msg := who || ' добавил' || case new.author when 'anya' then 'а' else '' end
        || ' на страницу ' || about || ': ' || new.emoji || ' ' || new.text;
  end if;
  perform public.flavana_tg(case new.author when 'slava' then 'anya' else 'slava' end, msg);
  return new;
end $$;

drop trigger if exists flavana_trait_tg on public.traits;
create trigger flavana_trait_tg after insert on public.traits
  for each row execute function public.flavana_on_trait();
