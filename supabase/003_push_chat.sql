-- FLAVANA · пуш-уведомления от приложения и чат.
-- Запусти целиком в Supabase → SQL Editor → Run (после schema.sql и 002_profiles.sql).
-- Telegram-уведомления после этого отключаются: всё идёт пушем на телефон.

create extension if not exists pg_net with schema extensions;

-- Телефоны: токен APNs → кто держит телефон
create table if not exists public.devices (
  token       text primary key check (char_length(token) between 32 and 200),
  role        text not null check (role in ('slava','anya')),
  env         text not null default 'sandbox' check (env in ('sandbox','production')),
  updated_at  timestamptz not null default now()
);
alter table public.devices enable row level security;
drop policy if exists "app registers device" on public.devices;
drop policy if exists "app updates device"   on public.devices;
drop policy if exists "app sees device"      on public.devices;
create policy "app registers device" on public.devices for insert to anon with check (true);
create policy "app updates device"   on public.devices for update to anon using (true) with check (true);
-- select нужен для upsert; токен без ключа APNs бесполезен
create policy "app sees device"      on public.devices for select to anon using (true);

-- Чат
create table if not exists public.messages (
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  sender      text not null check (sender in ('slava','anya')),
  body        text not null check (char_length(body) between 1 and 4000),
  read_at     timestamptz
);
create index if not exists messages_created_at on public.messages (created_at desc);
alter table public.messages enable row level security;
drop policy if exists "app reads messages" on public.messages;
drop policy if exists "app adds messages"  on public.messages;
drop policy if exists "app marks read"     on public.messages;
create policy "app reads messages" on public.messages for select to anon using (true);
create policy "app adds messages"  on public.messages for insert to anon with check (true);
create policy "app marks read"     on public.messages for update to anon using (true) with check (true);

do $$ begin
  alter publication supabase_realtime add table public.messages;
exception when duplicate_object then null; end $$;

-- Секрет, которым база подписывает вызовы функции flavana-push (создаётся один раз)
do $$ begin
  if not exists (select 1 from vault.secrets where name = 'flavana_push_secret') then
    perform vault.create_secret(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 'flavana_push_secret');
  end if;
end $$;

-- Отправка пуша получателю через Edge Function
create or replace function public.flavana_push(recipient text, title text, body text, thread text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  secret text;
begin
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'flavana_push_secret' limit 1;
  if secret is null then return; end if;
  perform net.http_post(
    url     := 'https://jswwphsuoaupuawygkrn.supabase.co/functions/v1/flavana-push',
    body    := jsonb_build_object('recipient', recipient, 'title', title, 'body', body, 'thread', thread),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-flavana-secret', secret)
  );
end $$;
revoke all on function public.flavana_push(text, text, text, text) from public, anon, authenticated;

create or replace function public.flavana_other(p text) returns text
language sql immutable as $$ select case p when 'slava' then 'anya' else 'slava' end $$;

create or replace function public.flavana_name(p text) returns text
language sql immutable as $$ select case p when 'slava' then 'Слава' else 'Аня' end $$;

-- Сигналы и вопросы
create or replace function public.flavana_on_signal()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  msg text;
begin
  msg := case when new.tone = 'care' then '🔴 ' else '💙 ' end
      || case when new.kind = 'question' then 'Вопрос' else new.label end;
  if new.said_before is false then msg := msg || ' · говорит об этом впервые'; end if;
  if coalesce(array_length(new.needs, 1), 0) > 0 then
    msg := msg || E'\nНужно: ' || lower(array_to_string(new.needs, ', '));
  end if;
  if new.body is not null and new.body <> '' then msg := msg || E'\n«' || new.body || '»'; end if;
  perform public.flavana_push(flavana_other(new.sender), flavana_name(new.sender), msg, 'signal');
  return new;
end $$;

-- Ответы
create or replace function public.flavana_on_reply()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.flavana_push(flavana_other(new.sender),
    flavana_name(new.sender) || ' ответил' || case new.sender when 'anya' then 'а' else '' end,
    new.body, 'signal');
  return new;
end $$;

-- Статусы
create or replace function public.flavana_on_trait()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.flavana_push(flavana_other(new.author),
    case when new.author = new.person then flavana_name(new.author) || ' сейчас'
         else flavana_name(new.author) || ' о ' || case new.person when 'slava' then 'тебе' else 'себе' end end,
    new.emoji || ' ' || new.text, 'status');
  return new;
end $$;

-- Сообщения чата
create or replace function public.flavana_on_message()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform public.flavana_push(flavana_other(new.sender), flavana_name(new.sender), left(new.body, 400), 'chat');
  return new;
end $$;

drop trigger if exists flavana_message_push on public.messages;
create trigger flavana_message_push after insert on public.messages
  for each row execute function public.flavana_on_message();

-- Триггеры signals / replies / traits уже существуют и теперь вызывают новые функции (пуш вместо Telegram).

-- ───────────────────────────────────────────────────────────────
-- Скопируй это значение в секрет FLAVANA_PUSH_SECRET функции flavana-push:
-- select decrypted_secret from vault.decrypted_secrets where name = 'flavana_push_secret';
-- ───────────────────────────────────────────────────────────────
