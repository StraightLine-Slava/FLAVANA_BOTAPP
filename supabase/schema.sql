-- FLAVANA — база для двух телефонов.
-- Запусти целиком в Supabase → SQL Editor → New query → Run.

create extension if not exists pg_net with schema extensions;

-- Кто есть кто и куда слать уведомления в Telegram
create table if not exists public.members (
  role        text primary key check (role in ('slava','anya')),
  tg_chat_id  bigint
);
insert into public.members(role) values ('slava'), ('anya') on conflict do nothing;

-- Сигналы и вопросы
create table if not exists public.signals (
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  sender      text not null check (sender in ('slava','anya')),
  kind        text not null check (char_length(kind) <= 40),
  tone        text not null check (tone in ('warm','care')),
  label       text not null check (char_length(label) <= 80),
  said_before boolean,
  needs       text[] not null default '{}',
  body        text check (char_length(body) <= 2000)
);
create index if not exists signals_created_at on public.signals (created_at desc);

-- Ответы на сигналы
create table if not exists public.replies (
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  signal_id   uuid not null references public.signals(id) on delete cascade,
  sender      text not null check (sender in ('slava','anya')),
  body        text not null check (char_length(body) between 1 and 1000)
);
create index if not exists replies_signal on public.replies (signal_id);

-- Доступ из приложения (anon key): читать и добавлять сигналы и ответы.
-- members (chat_id) из приложения не видна.
alter table public.members enable row level security;
alter table public.signals enable row level security;
alter table public.replies enable row level security;

drop policy if exists "app reads signals" on public.signals;
drop policy if exists "app adds signals"  on public.signals;
drop policy if exists "app reads replies" on public.replies;
drop policy if exists "app adds replies"  on public.replies;
create policy "app reads signals" on public.signals for select to anon using (true);
create policy "app adds signals"  on public.signals for insert to anon with check (true);
create policy "app reads replies" on public.replies for select to anon using (true);
create policy "app adds replies"  on public.replies for insert to anon with check (true);

-- Realtime: новые строки сразу прилетают в открытое приложение
do $$ begin
  alter publication supabase_realtime add table public.signals;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.replies;
exception when duplicate_object then null; end $$;

-- Отправка сообщения в Telegram второму человеку
create or replace function public.flavana_tg(recipient text, msg text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare
  tok  text;
  chat bigint;
begin
  select tg_chat_id into chat from public.members where role = recipient;
  select decrypted_secret into tok from vault.decrypted_secrets where name = 'flavana_bot_token' limit 1;
  if chat is null or tok is null then return; end if;
  perform net.http_post(
    url     := 'https://api.telegram.org/bot' || tok || '/sendMessage',
    body    := jsonb_build_object('chat_id', chat, 'text', msg),
    headers := '{"Content-Type":"application/json"}'::jsonb
  );
end $$;
revoke all on function public.flavana_tg(text, text) from public, anon, authenticated;

create or replace function public.flavana_on_signal()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  who text := case new.sender when 'slava' then 'Слава' else 'Аня' end;
  msg text;
begin
  msg := case when new.tone = 'care' then '🔴 ' else '💙 ' end || who || ': '
      || case when new.kind = 'question' then 'вопрос' else new.label end;
  if new.said_before is false then
    msg := msg || E'\n(говорит об этом впервые)';
  end if;
  if coalesce(array_length(new.needs, 1), 0) > 0 then
    msg := msg || E'\nНужно: ' || lower(array_to_string(new.needs, ', '));
  end if;
  if new.body is not null and new.body <> '' then
    msg := msg || E'\n«' || new.body || '»';
  end if;
  msg := msg || E'\n\nОткрой FLAVANA, чтобы ответить.';
  perform public.flavana_tg(case new.sender when 'slava' then 'anya' else 'slava' end, msg);
  return new;
end $$;

create or replace function public.flavana_on_reply()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  who text := case new.sender when 'slava' then 'Слава' else 'Аня' end;
begin
  perform public.flavana_tg(case new.sender when 'slava' then 'anya' else 'slava' end,
                            '↩️ ' || who || ' ответил' || case new.sender when 'anya' then 'а' else '' end
                            || ': ' || new.body);
  return new;
end $$;

drop trigger if exists flavana_signal_tg on public.signals;
create trigger flavana_signal_tg after insert on public.signals
  for each row execute function public.flavana_on_signal();

drop trigger if exists flavana_reply_tg on public.replies;
create trigger flavana_reply_tg after insert on public.replies
  for each row execute function public.flavana_on_reply();

-- ───────────────────────────────────────────────────────────────
-- ПОСЛЕ создания бота (см. README), отдельным запросом:
--
-- select vault.create_secret('ТОКЕН_ОТ_BOTFATHER', 'flavana_bot_token');
-- update public.members set tg_chat_id = 111111111 where role = 'slava';
-- update public.members set tg_chat_id = 222222222 where role = 'anya';
--
-- Проверка: отправь тестовый сигнал от Ани — Славе придёт сообщение в Telegram.
-- insert into public.signals(sender, kind, tone, label) values ('anya','ok','warm','Проверка связи');
-- ───────────────────────────────────────────────────────────────
