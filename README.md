# FLAVANA — сигнал раньше обиды

Приложение для Славы и Ани. Сигналы («соскучилась», «мне что-то не нравится»…), вопросы друг другу, ответы одной кнопкой и звонок в Telegram.

Как сообщения доходят наверняка:
- всё хранится в **Supabase**;
- открытое приложение получает новое мгновенно (realtime) и дополнительно проверяет каждые 20 секунд и при каждом открытии;
- закрытое приложение: **пуш-уведомление** от FLAVANA (см. раздел 003 внизу).

---

## 1. Supabase (5 минут)

1. Создай проект на supabase.com (бесплатного плана хватит).
2. **SQL Editor → New query** → вставь весь `supabase/schema.sql` → **Run**.
3. **Project Settings → API**: скопируй **Project URL** и **anon public key**.

## 2. Telegram-бот (5 минут)

1. В Telegram открой **@BotFather** → `/newbot` → имя `FLAVANA` → получишь **токен**.
2. Ты и Аня: найдите своего бота и нажмите **Start** (без этого бот не может вам писать).
3. Открой в браузере `https://api.telegram.org/bot<ТОКЕН>/getUpdates` и найди два числа `"chat":{"id": ...}`. Это ваши chat_id.
4. В Supabase SQL Editor выполни (подставь свои значения):

```sql
select vault.create_secret('ТОКЕН_ОТ_BOTFATHER', 'flavana_bot_token');
update public.members set tg_chat_id = 111111111 where role = 'slava';
update public.members set tg_chat_id = 222222222 where role = 'anya';
```

5. Проверка: выполни
```sql
insert into public.signals(sender, kind, tone, label) values ('anya','ok','warm','Проверка связи');
```
Тебе должно прийти сообщение от бота. Если пришло, уведомления работают.

## 3. Config.swift

Открой `Flavana/Config.swift` и впиши:
- `supabaseURL` и `supabaseAnonKey` из шага 1;
- ники в Telegram (без @) для кнопки «Позвонить».

## 4. Открыть в Xcode на MacBook

```bash
git clone https://github.com/StraightLine-Slava/FLAVANA_BOTAPP.git
open FLAVANA_BOTAPP/Flavana.xcodeproj
```

Xcode сам скачает пакет Supabase (подожди, пока внизу пропадёт «Resolving packages»).
Таргет **Flavana → Signing & Capabilities → Team** = твой аккаунт разработчика. Если bundle id занят, поменяй `com.radiukov.flavana` на любой свой.

(`project.yml` оставлен на случай, если захочешь пересобрать проект через xcodegen. Для обычной работы он не нужен.)

## 5. Поставить Ане по кабелю

1. Подключи её iPhone кабелем, на телефоне нажми **Доверять этому компьютеру**.
2. На iPhone: **Настройки → Конфиденциальность и безопасность → Режим разработчика → Вкл** (телефон перезагрузится).
3. В Xcode вверху выбери её iPhone и нажми **Run (⌘R)**.
4. Если iPhone пишет «Ненадёжный разработчик»: **Настройки → Основные → VPN и управление устройством → твой аккаунт → Доверять**.
5. Она выбирает **«Я Аня»**. Потом то же самое на твоём телефоне, ты выбираешь **«Я Слава»**.

С платным аккаунтом разработчика приложение работает год без переустановки. Потом можно перевести вас обоих на TestFlight, чтобы ставить обновления без кабеля.

## Проверка, что всё работает

1. Аня отправляет «Я соскучилась». У тебя приходит сообщение от бота, а в открытом FLAVANA сигнал появляется в ленте.
2. Ты отвечаешь «Люблю тебя». Ане приходит сообщение от бота, ответ виден под сигналом.
3. Аня жмёт «Мне что-то не нравится», проходит вопросы и отправляет. Твоя строка статуса становится красной и пульсирует, пока ты не ответишь.

## Безопасность

Ключ anon лежит внутри приложения. Он позволяет только читать и добавлять сигналы, но не удалять их и не видеть chat_id. Для приложения на двоих этого достаточно. Не публикуй сборку в App Store с этим ключом.

---

## Уведомления от приложения и чат (003)

С этого шага уведомления приходят пушем от самого FLAVANA, Telegram больше не используется.

### 1. Ключ APNs (один раз)
1. developer.apple.com → **Certificates, IDs & Profiles → Keys → +**.
2. Имя `FLAVANA Push`, галочка **Apple Push Notifications service (APNs)** → Continue → Register.
3. **Скачай `.p8`** (скачать можно только один раз) и запиши **Key ID**.
4. **Team ID** указан в **Membership details** (или справа вверху в портале).

### 2. База
В SQL Editor запусти `supabase/003_push_chat.sql`, потом выполни:
```sql
select decrypted_secret from vault.decrypted_secrets where name = 'flavana_push_secret';
```
и скопируй результат.

### 3. Функция flavana-push
Supabase → **Edge Functions → Deploy a new function → Via Editor**:
- имя **`flavana-push`**;
- вставь код из `supabase/functions/flavana-push/index.ts` → Deploy;
- в настройках функции **выключи «Verify JWT»** (функцию защищает свой секрет).

**Edge Functions → Secrets**, добавь:

| Имя | Значение |
|---|---|
| `APNS_TEAM_ID` | Team ID |
| `APNS_KEY_ID` | Key ID |
| `APNS_PRIVATE_KEY` | всё содержимое `.p8`, вместе со строками BEGIN/END |
| `APNS_BUNDLE_ID` | `com.radiukov.flavana` |
| `FLAVANA_PUSH_SECRET` | значение из шага 2 |

### 4. Xcode
Проект уже содержит `Flavana.entitlements` с Push Notifications. При ⌘R Xcode сам включит пуши для App ID. Если появится ошибка подписи, открой **Signing & Capabilities** и нажми **+ Capability → Push Notifications**.

При первом запуске приложение спросит разрешение на уведомления, нажми **Разрешить**.

### Проверка
Аня пишет тебе в чат, и на твоём телефоне появляется пуш «Аня: …». Нажатие на пуш открывает чат.
Если пуш не пришёл: **Edge Functions → flavana-push → Logs** покажет ответ Apple (например, `BadDeviceToken` или `InvalidProviderToken`, то есть неверный Key ID, Team ID или ключ).
