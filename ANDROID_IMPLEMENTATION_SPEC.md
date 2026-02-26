# Android Implementation Spec
## «Love Control Center» — реализация Android-версии (Девушка) 1-в-1

> Документ подготовлен на основе полного анализа iOS-проекта (все Swift-файлы, модели, networking, UI, бизнес-логика).
> Предназначен для Android-агента (Kotlin/Jetpack Compose), реализующего приложение **1-в-1** с iOS.

---

## 0. Project Overview

**Два приложения, одна пара.**

- **Приложение для парня (iOS — существующее)** — панель управления. Парень редактирует контент (задания, магазин, достижения, комплименты), смотрит статистику/события партнёрши, отправляет команды на её устройство.
- **Приложение для девушки (Android — реализуется)** — потребительское приложение. Девушка получает бонусы, покупает награды, выполняет задания, просматривает достижения, получает команды и комплименты.

**Связь через Supabase:**
- **Auth** — anonymous sign-in при первом запуске; email+password sign-up/sign-in для привязки аккаунта. Без подтверждения email.
- **Database (REST API PostgREST)** — все таблицы: app_users, pairs, pair_members, events, commands, store_items, limited_store_items, compliments, tasks, achievements, achievement_photos, user_profiles, pair_mail.
- **Storage** — bucket `achievement_photo` для фотографий достижений.
- **Commands** — парень вставляет запись в `commands.target_device_id = deviceId девушки`; Android-клиент периодически опрашивает и применяет.
- **Events** — девушка вставляет события (daily_claim, purchase, task_reward) в таблицу `events.device_id = deviceId девушки`; парень читает их.

**Ключевые идентификаторы:**
| Идентификатор | Описание | Хранится |
|---|---|---|
| `device_id` | UUID, генерируется при первом запуске, уникален на устройство | UserDefaults / DataStore |
| `app_users.id` (= `user_id`) | UUID, создаётся при регистрации в app_users | UserDefaults / DataStore |
| `auth_user_id` | UUID из Supabase Auth — привязывается к app_users.auth_user_id | UserDefaults / DataStore |
| `pair_id` | UUID пары из таблицы pairs | UserDefaults / DataStore |
| `partner_device_id` | device_id партнёра (парня) — из пары | UserDefaults / DataStore |

---

## 1. Supabase: Schema & Contracts

### Supabase URL & Key
```
URL:      https://koyqeszgpnczmluqbueo.supabase.co
ANON KEY: <см. SupabaseClient.swift — SUPABASE_ANON_KEY, вынести в BuildConfig/local.properties>
```

Все REST-запросы: `Authorization: Bearer <ANON_KEY>`, `apikey: <ANON_KEY>`.

---

### Таблица: `app_users`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | ID пользователя (генерируется клиентом при создании) |
| `device_id` | text UNIQUE | UUID устройства |
| `role` | text | `"boy"` или `"girl"` — CHECK constraint |
| `auth_user_id` | uuid NULLABLE | Привязывается при sign-up/sign-in |
| `created_at` | timestamptz | Автоматически |

**Запросы iOS (Android — такие же):**
- `GET /app_users?device_id=eq.<device_id>&limit=1` — получить пользователя по device_id
- `GET /app_users?id=eq.<id>&limit=1` — получить пользователя по id
- `GET /app_users?auth_user_id=eq.<auth_user_id>&limit=1&select=id,device_id,role` — найти по auth_user_id (при signIn)
- `POST /app_users` (body: `[{id, device_id, role}]`, Prefer: return=representation) — создать нового
- `PATCH /app_users?device_id=eq.<device_id>` (body: `{auth_user_id}`) — привязать auth_user_id
- `PATCH /app_users?id=eq.<id>` (body: `{role}`) — обновить роль

---

### Таблица: `pairs`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | ID пары |
| `invite_code` | text UNIQUE | Генерируется триггером `trg_pairs_invite` |
| `owner_user_id` | uuid FK→app_users.id UNIQUE | Создатель пары |
| `owner_device_id` | text UNIQUE | device_id создателя |
| `partner_user_id` | uuid FK→app_users.id NULLABLE UNIQUE | Партнёр (подключается позже) |
| `partner_device_id` | text NULLABLE | device_id партнёра |
| `activated_at` | timestamptz NULLABLE | Устанавливается при присоединении партнёра |
| `relationship_start_date` | date NULLABLE | Дата начала отношений (устанавливается в настройках) |
| `created_at` | timestamptz | Автоматически |
| `updated_at` | timestamptz | Автоматически |

**Запросы:**
- `GET /pairs?id=eq.<pair_id>&limit=1` — получить пару по id
- `GET /pairs?invite_code=eq.<code>&limit=1` — найти пару по коду приглашения
- `GET /pairs?owner_user_id=eq.<user_id>&limit=1` — найти пару по владельцу
- `GET /pairs?partner_user_id=eq.<user_id>&limit=1` — найти пару где я партнёр
- `POST /pairs` (body: `[{owner_user_id, owner_device_id}]`, Prefer: return=representation) — создать пару
- `PATCH /pairs?id=eq.<pair_id>` (body: `{partner_user_id, partner_device_id, activated_at}`) — присоединиться партнёру
- `PATCH /pairs?id=eq.<pair_id>` (body: `{relationship_start_date}`) — обновить дату начала отношений

**Пара считается активной если:** `partner_user_id IS NOT NULL` OR `activated_at IS NOT NULL`.

---

### Таблица: `pair_members`
| Поле | Тип | Описание |
|---|---|---|
| `pair_id` | uuid FK→pairs.id ON DELETE CASCADE | |
| `user_id` | uuid FK→app_users.id ON DELETE CASCADE UNIQUE | Один user только в одной паре |
| `joined_at` | timestamptz | Автоматически |

**PK: (pair_id, user_id). UNIQUE index на user_id.**

**Запросы:**
- `GET /pair_members?user_id=eq.<user_id>&select=pair_id` — найти пару пользователя
- `GET /pair_members?pair_id=eq.<pair_id>&user_id=neq.<my_user_id>&select=user_id&limit=1` — найти userId партнёра
- `POST /pair_members` (body: `[{pair_id, user_id}]`, Prefer: return=minimal) — добавить участника
- Ошибка 23505 = пользователь уже в другой паре.

---

### Таблица: `events`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | Автогенерация клиентом (UUID) |
| `device_id` | text | device_id устройства, сгенерировавшего событие |
| `event_type` | text | Тип события (см. ниже) |
| `payload` | jsonb NULLABLE | Данные события (`{key: value}`, все значения — строки) |
| `created_at` | timestamptz | Автоматически |

**event_type и payload keys:**

| event_type | payload keys | Кто генерирует |
|---|---|---|
| `daily_claim` | `streak` (int as string), `new_balance` (int as string) | Girl |
| `weekly_bonus` | `streak_reset: "true"`, `bonus_hearts: "3"`, `new_balance` | Girl |
| `purchase` | `item_id`, `item_title`, `price_hearts`, `new_balance` | Girl |
| `task_reward` | `task_id`, `task_title`, `delta`, `new_balance` | Girl (после одобрения парнем) |
| `remote_adjust` | `delta` (± int as string), `new_balance` | Girl (применяется при получении adjust_hearts команды) |
| `debug_app_start` | — | Опционально, для отладки |

**Запросы:**
- `GET /events?select=*&order=created_at.desc&limit=200` — получить все события (iOS фильтрует по device_id на клиенте)
- `POST /events` (body: `[{id, device_id, event_type, payload}]`) — вставить событие

---

### Таблица: `commands`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | |
| `target_device_id` | text | device_id получателя (девушки) |
| `command_type` | text | Тип команды (см. ниже) |
| `payload` | jsonb NULLABLE | Данные команды |
| `created_at` | timestamptz | Когда создана |
| `consumed_at` | timestamptz NULLABLE | Когда обработана получателем |

**command_type:**

| command_type | payload | Действие на Android |
|---|---|---|
| `love_pulse` | `message: "..."` | Показать уведомление/анимацию пульса любви |
| `adjust_hearts` | `delta: "±N"` | Изменить баланс на delta, записать событие `remote_adjust` |
| `show_reminder` | `text: "..."` | Показать уведомление с текстом |

**Запросы (Android — только чтение и ACK):**
- `GET /commands?target_device_id=eq.<device_id>&consumed_at=is.null&order=created_at.asc` — получить необработанные команды
- `PATCH /commands?id=eq.<id>` (body: `{consumed_at: "<ISO8601>"}`) — подтвердить обработку (ACK)

**Polling:** каждые 15 секунд (WorkManager с периодическим запросом или coroutine loop в foreground service).

---

### Таблица: `store_items`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | |
| `device_id` | text | device_id парня (владельца контента) |
| `title` | text | Название товара |
| `description` | text NULLABLE | Описание |
| `price_hearts` | int | Цена в сердечках |
| `emoji` | text | Эмодзи товара |
| `max_quantity` | int NULLABLE | NULL = неограниченно |
| `enabled` | bool | Показывать ли в магазине |

**Запросы (Android — только чтение):**
- `GET /store_items?device_id=eq.<partner_device_id>&order=created_at.asc` — получить товары магазина

---

### Таблица: `limited_store_items`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | |
| `device_id` | text | device_id парня |
| `title` | text | |
| `description` | text NULLABLE | |
| `price_hearts` | int | |
| `emoji` | text | |
| `max_quantity` | int NULLABLE | |
| `enabled` | bool | |
| `starts_at` | timestamptz NULLABLE | Начало доступности |
| `ends_at` | timestamptz NULLABLE | Конец доступности |

**Запросы (Android — только чтение):**
- `GET /limited_store_items?device_id=eq.<partner_device_id>&order=created_at.asc`
- Фильтрация на клиенте: показывать только `enabled=true` И (`ends_at IS NULL` OR `ends_at > now()`).
- Скрывать истёкшие (`ends_at < now()`).
- Таймер: показывать "Доступно через X" если `starts_at > now()`, "Закончится через X" если `ends_at > now()`.

---

### Таблица: `compliments`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | |
| `device_id` | text | device_id парня |
| `text` | text | Текст комплимента |
| `enabled` | bool | |

**Запросы (Android — только чтение):**
- `GET /compliments?device_id=eq.<partner_device_id>` — загрузить все

---

### Таблица: `tasks`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | |
| `device_id` | text | device_id парня (контент) |
| `title` | text | |
| `description` | text NULLABLE | |
| `enabled` | bool | |
| `status` | text | `not_accepted` / `in_progress` / `in_review` / `completed` |
| `difficulty` | text | `easy` / `normal` / `hard` |
| `repeat_rule` | text | `none` / `sec3` / `hour1` / `hour12` / `hour24` / `day3` / `day7` / `day14` / `month1` |
| `starts_at` | timestamptz NULLABLE | Начало доступности |
| `ends_at` | timestamptz NULLABLE | Конец доступности |
| `due_at` | timestamptz NULLABLE | Дедлайн |
| `next_available_at` | timestamptz NULLABLE | Следующая доступность (для repeat) |
| `reward_hearts` | int | Награда в сердечках при выполнении |

**Запросы (Android — чтение + изменение статуса):**
- `GET /tasks?device_id=eq.<partner_device_id>&order=created_at.desc` — получить задания
- `PATCH /tasks?id=eq.<task_id>` (body: `{status: "in_progress"}`) — принять задание
- `PATCH /tasks?id=eq.<task_id>` (body: `{status: "in_review"}`) — отправить на проверку

---

### Таблица: `achievements`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | |
| `device_id` | text | device_id парня |
| `title` | text | |
| `description` | text NULLABLE | |
| `enabled` | bool | |
| `unlock_days` | int | Через сколько дней вместе открывается |
| `photo_paths` | text[] | Массив путей к фото в Storage |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

**Запросы (Android — только чтение):**
- `GET /achievements?device_id=eq.<partner_device_id>&order=unlock_days.asc` — загрузить

---

### Таблица: `achievement_photos`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | |
| `achievement_id` | uuid FK→achievements.id | |
| `device_id` | text | |
| `path` | text | Путь в Storage bucket |
| `created_at` | timestamptz | |

**Запросы:**
- `GET /achievement_photos?device_id=eq.<partner_device_id>&order=created_at.asc`

**Storage:**
- Bucket: `achievement_photo`
- Public URL: `https://koyqeszgpnczmluqbueo.supabase.co/storage/v1/object/public/achievement_photo/<path>`
- Thumbnail path: заменить `filename.jpg` на `thumb_filename.jpg` в том же каталоге.

---

### Таблица: `user_profiles`
| Поле | Тип | Описание |
|---|---|---|
| `user_id` | uuid PK FK→app_users.id | |
| `pair_id` | uuid FK→pairs.id NULLABLE | |
| `display_name` | text NULLABLE | |
| `birth_date` | date NULLABLE | `yyyy-MM-dd` |
| `about` | text NULLABLE | |
| `avatar_url` | text NULLABLE | |
| `created_at` | timestamptz | |
| `updated_at` | timestamptz | |

---

### Таблица: `pair_mail`
| Поле | Тип | Описание |
|---|---|---|
| `id` | uuid PK | |
| `pair_id` | uuid FK→pairs.id | |
| `sender_user_id` | uuid FK→app_users.id | |
| `receiver_user_id` | uuid FK→app_users.id | |
| `subject` | text NULLABLE | |
| `body` | text | |
| `read_at` | timestamptz NULLABLE | |
| `deleted_by_sender` | bool | |
| `deleted_by_receiver` | bool | |
| `created_at` | timestamptz | |

---

## 2. Identity & Pairing (Активация пары)

### Формирование идентичности

1. **При первом запуске Android-приложения:**
   - Генерируется `device_id = UUID.randomUUID().toString()` (уникален на установку)
   - Сохраняется в DataStore/SharedPreferences по ключу `"deviceId"` — **никогда не меняется** (только при "уже в паре → создать новую")
   - Делается anonymous sign-in в Supabase Auth

2. **Регистрация в app_users:**
   - При выборе роли ("девушка") вызывается `upsertAppUser(deviceId, role="girl")`
   - Сначала проверяется GET по device_id — если пользователь существует, используем его
   - Если нет — POST с `{id: UUID, device_id, role: "girl"}`
   - Полученный `app_users.id` сохраняется как `pair_user_id` в DataStore

### Pairing Flow

#### Создание пары (owner = парень, но Android тоже умеет)

```
1. POST /app_users  →  получаем userId
2. POST /pairs {owner_user_id, owner_device_id}  →  получаем pair.id + pair.invite_code (из триггера)
3. POST /pair_members {pair_id, user_id}
4. Показываем invite_code пользователю
5. Начинаем polling (каждые 4 сек): GET /pairs?id=eq.<pair_id>
6. Пара активна когда partner_user_id IS NOT NULL OR activated_at IS NOT NULL
```

#### Присоединение к паре (partner = девушка на Android)

```
1. Пользователь вводит invite_code
2. GET /pairs?invite_code=eq.<code>  →  получаем pair
3. Если pair уже активна (partner_user_id != null) → ошибка "код уже использован"
4. POST /app_users {device_id, role: "girl"}  →  получаем userId
5. PATCH /pairs?id=eq.<pair.id> {partner_user_id: userId, partner_device_id: deviceId, activated_at: now()}
6. POST /pair_members {pair_id: pair.id, user_id: userId}
7. Сохраняем локально: pair_id, pair_user_id, pair_is_connected=true, pair_partner_connected=true
8. Сохраняем pair_partner_device_id = pair.owner_device_id (это device парня)
```

### Локальные ключи DataStore (аналог UserDefaults)

| Ключ | Тип | Описание |
|---|---|---|
| `deviceId` | String | UUID устройства (никогда не меняется) |
| `pair_selected_gender` | String | `"girl"` или `"boy"` |
| `pair_id` | String | UUID пары |
| `pair_user_id` | String | app_users.id текущего пользователя |
| `pair_member_id` | String | (legacy, можно игнорировать) |
| `pair_partner_user_id` | String | app_users.id партнёра |
| `pair_partner_device_id` | String | device_id партнёра (парня) |
| `pair_is_connected` | Boolean | true = пользователь зарегистрирован в паре |
| `pair_partner_connected` | Boolean | true = партнёр подключился |
| `pair_invite_code` | String | Код приглашения (отображается в ожидании) |
| `pair_my_device_id` | String | Синоним deviceId (хранится дополнительно) |
| `auth_user_id_linked` | String | auth.users.id — привязанный к app_users |
| `auth_linked_email` | String | Email привязанного аккаунта |
| `auth_is_linked` | Boolean | Есть ли привязанный аккаунт |
| `profile_prompt_shown` | Boolean | Показывался ли промпт заполнения профиля |
| `last_seen_event_id_<deviceId>` | String | createdAt последнего нотифицированного события |

---

## 3. Accounts / Auth / Linking

### Supabase Auth

- **Метод:** email + password
- **Подтверждение email: НЕТ** (отключено в настройках проекта)
- **Deep link scheme:** `lovecontrol://auth-callback` (для сброса пароля)

### Потоки

#### A. Гостевой режим (запуск без аккаунта)
```
1. signInAnonymously() → Supabase создаёт anonymous сессию
2. Приложение работает, данные хранятся только локально
3. В настройках: "Гость — данные хранятся только на устройстве"
```

#### B. Привязать аккаунт (sign up → link)
```
1. Пользователь нажимает "Привязать к аккаунту"
2. Открывается RegisterAccountSheet (email + password)
3. Вызов: supabase.auth.signUp(email, password)
4. Получаем authUserId = session.user.id
5. PATCH /app_users?device_id=eq.<deviceId> { auth_user_id: authUserId }
6. Сохраняем: auth_user_id_linked, auth_linked_email, auth_is_linked=true
```

#### C. Войти в аккаунт (sign in → restore)
```
1. supabase.auth.signIn(email, password) → получаем authUserId
2. GET /app_users?auth_user_id=eq.<authUserId>&select=id,device_id,role → ищем пользователя
3a. Если нашли:
    - Восстанавливаем: pair_user_id, role, pair_id, partner_device_id
    - Дополнительно: GET /pairs?owner_user_id=eq.<userId> или partner_user_id=eq.<userId>
    - Уведомление "restoreData" → перезагрузка стейта приложения
3b. Если НЕ нашли:
    - Проверяем: есть ли локальный deviceId
    - Если есть → диалог "Привязать данные этого устройства к аккаунту?" [Привязать / Продолжить гостем]
    - Если конфликт (локальный auth_user_id_linked != новый) → диалог "Конфликт аккаунтов"
```

#### D. Сброс пароля
```
1. supabase.auth.resetPasswordForEmail(email, redirectTo: "lovecontrol://auth-callback")
2. Пользователь получает письмо, нажимает ссылку → deep link
3. Обработка deep link: supabase.auth.session(from: url)
4. Если URL содержит error= → показать Alert с ошибкой
5. Если OK → показать экран "Новый пароль" (full screen)
6. supabase.auth.update(user: UserAttributes(password: newPassword))
```

#### E. Выход
```
1. supabase.auth.signOut()
2. Очистить: auth_linked_email, auth_is_linked=false, auth_user_id_linked
3. supabase.auth.signInAnonymously() → новая анонимная сессия
4. Очистить пару (resetGenderAndPair) — возврат к выбору роли
```

### Предупреждающие диалоги

| Диалог | Условие | Кнопки |
|---|---|---|
| "Привязать данные устройства?" | signIn: authUserId не найден, но есть deviceId | [Привязать] [Продолжить гостем] |
| "Конфликт аккаунтов" | signIn: локальный auth_user_id_linked != новый | [Привязать к новому] [Отмена] |
| "Выйти из аккаунта?" | Нажата кнопка выхода | [Выйти (destructive)] [Отмена] |
| "Уже в паре" | Создать/присоединиться, но device_id уже в паре | [Создать новую (destructive)] [Отмена] |
| "Код недействителен/истёк" | Deep link для сброса пароля с ошибкой | [OK] |

---

## 4. Offline & Sync Rules

### Кешируемые данные

| Данные | Ключ кеша | Описание |
|---|---|---|
| store_items | `cache_store_items_<partner_device_id>` | Товары магазина |
| limited_store_items | `cache_limited_store_items_<partner_device_id>` | Лимитированные товары |
| compliments | `cache_compliments_<partner_device_id>` | Комплименты |
| tasks | `cache_tasks_<partner_device_id>` | Задания |
| achievements | `cache_achievements_<partner_device_id>` | Достижения |
| events | `cache_events` | Последние события (для баланса/streak) |

**Стратегия:** offline-first — при загрузке сначала показываем кеш, затем обновляем из сети и обновляем кеш.

### Очередь событий (offline actions)

При недоступности сети вставки в events/tasks сохраняются в локальную очередь (Room DB или DataStore):

```
Queue entry: { id, type, payload, created_at, attempts }
Retry: каждые 15 секунд (WorkManager constraints: network required)
Delivered: помечается как consumed, удаляется из очереди
Max attempts: 10 (после чего логируем и удаляем)
```

### Commands Polling

```kotlin
// Каждые 15 секунд (или при открытии приложения)
val commands = fetchCommands(deviceId, consumedAt = null)
for (cmd in commands) {
    processCommand(cmd)
    ackCommand(cmd.id)  // PATCH consumed_at = now()
}
// Защита от повторов: Set<String> processedCommandIds (in-memory + persistent)
```

**При app в фоне:** WorkManager PeriodicWorkRequest (minimum 15 min на Android), или использовать Foreground Service с таймером.

**Системное уведомление** показывается если:
- Получена команда `love_pulse` → уведомление "❤️ Импульс любви"
- Получена команда `adjust_hearts` с delta > 0 → "Тебе подарили +N ❤️"
- Получена команда `show_reminder` → показать текст напоминания
- Приложение в **background**: показать system notification
- Приложение в **foreground**: показать toast/snackbar/dialog

### Уведомления о событиях

iOS-сторона (парень) получает уведомления о событиях девушки через `NotificationsManager`.
Android-сторона получает **команды** и **события** через polling.

---

## 5. UI/UX SPEC: Парень (iOS) — Экраны для справки

### Навигация (TabView, 5 вкладок)
```
Сводка (Dashboard) | Контент (Editor) | Почта (Mail) | Достижения | Настройки
```

### Dashboard (Сводка)
**Файл:** `DashboardView.swift`

- **TopSummaryCard**: градиент (blue→purple), дни вместе (большой шрифт), баланс ❤️, streak 🔥, статус пары
- **StatCard x2**: "Бонусы / Ежедневных" + "Покупки / Из магазина"
- **EventMiniCard**: последний daily_claim + последняя покупка (только события партнёра)
- **Проверка заданий**: список tasks со статусом `in_review`, кнопки [Вернуть] [Одобрить]; при одобрении — `updateTaskStatus(done)` + `awardTaskReward(for: task)` → вставка события `task_reward`
- При нажатии одобрить: задание → status=completed, вставляется событие `task_reward {task_id, task_title, delta, new_balance}`

### Content Editor (Контент)
**Файл:** `ContentEditorScreen.swift`

Три раздела (Segmented Picker): **Товары магазина | Комплименты | Задания**
- deviceId для редактирования = `partner_device_id` (ID устройства девушки)

**Store Items Editor:**
- Список товаров (swipe to delete/toggle)
- Создать/редактировать: title, emoji, price_hearts, description, max_quantity, enabled
- `POST /store_items` (upsert) + `DELETE /store_items?id=eq.<id>`

**Compliments Editor:**
- Bulk-add (несколько через запятую или по одному)
- Счётчик символов 20/40
- `POST /compliments` + `DELETE /compliments?id=eq.<id>`

**Tasks Editor:**
- CRUD заданий, включая status, difficulty, repeatRule, startsAt, endsAt, dueAt, rewardHearts
- Задания в статусе `completed` — нередактируемые, только кнопка "Активировать снова" (→ `not_accepted`)

### Commands (Команды)
**Файл:** `CommandsViewModel.swift`

Доступны только если `partner_device_id != nil`:
1. **Импульс любви** → `love_pulse` {message: "..."}
2. **Баланс сердечек** → `adjust_hearts` {delta: "±N"} (счётчик ± кнопками)
3. **Напоминание** → `show_reminder` {text: "..."}

POST в /commands с target_device_id = partner_device_id.

### Settings (Настройки)
**Файл:** `SettingsScreen.swift`

- Аккаунт: статус привязки, email, привязать/войти/выйти
- Профиль: открыть ProfileScreen
- Пара: статус, invite_code (скопировать)
- Команды: ссылка на CommandsScreen
- Оформление: выбор темы (system/light/dark)
- Устройства: отображение/редактирование имён устройств (device name mapping)

---

## 6. UI/UX SPEC: Девушка (Android) — Целевая версия

### Тема и цвета

```kotlin
// Основные цвета
val girlBgLight = Color(0xFFFFF1F7)     // #FFF1F7 (розово-белый)
val girlBgDark  = Color(0xFF1F1430)     // тёмно-фиолетовый
val accent      = Color(0xFF8C59FF)     // #8C59FF (purple-blue)
val accentEnd   = Color(0xFF7340E6)     // конец градиента
val heartRed    = Color(0xFFFF4B8B)     // розово-красный
```

### Splash Screen

- Фон: `girlBgLight`
- Центр: большое сердечко ❤️ с burst-анимацией (scale + opacity)
- Задержка 1.5 сек → main screen
- Параллельно: `initializeApp()`

### Bottom Navigation Bar (5 вкладок)

```
[🏠 Домашняя] [✅ Задания] [🛍 Магазин] [✉️ Почта] [⚙️ Настройки]
```

**Правила текста:**
- Домашняя (Home) — доступна всегда
- Задания, Магазин, Почта — закрыты `PairGatingView` если пара неактивна (партнёр не подключён)
- Настройки — доступна всегда
- Tint: `accent` Color(0xFF8C59FF)

### Экран: Home (GirlHomeScreen)

**Файл:** `GirlHomeScreen.swift` + `GirlHomeViewModel.swift`

**Layout:**
```
┌─────────────────────────────────┐
│  ❤️  Мы вместе уже N дней       │  ← DaysTogetherHeader (фиксированный, пульсирующее сердце)
├─────────────────────────────────┤
│  [AchievementsProgressCard]     │  ← Следующее достижение + progress bar + кнопка "Достижения 🏆"
├─────────────────────────────────┤
│  [StreakCard]                   │  ← Серия 🔥 + баланс ❤️ + 7 огоньков + кнопки daily/weekly
├─────────────────────────────────┤
│  [ComplimentCard]               │  ← Комплимент дня (фиксированная высота)
└─────────────────────────────────┘
```

**Блок: DaysTogetherHeader**
- Источник: `PairStateManager.daysTogether` (приоритет) или `vm.daysTogether` (fallback)
- `daysTogether` = от `relationship_start_date` (если задано) или от `activated_at`
- Пульсирующая анимация (scale 1.0 → 1.15 → 1.0, duration 1.4s, повтор)
- Русский склонённый текст: "день" / "дня" / "дней"

**Блок: AchievementsProgressCard**
- Ближайшее незакрытое достижение (`unlockDays > daysTogether`)
- Прогресс-бар (gradient purple→blue): от предыдущего открытого достижения к следующему
- Анимация заполнения при появлении (spring animation)
- "ещё N дней" до следующего
- Кнопка "Достижения 🏆" → открывает GirlAchievementsScreen (modal sheet)
- Если достижений нет: "Скоро здесь появятся достижения 🌟"
- Если все открыты: "Все достижения получены! 🎉"

**Блок: StreakCard**
- Баланс: "Баланс: N ❤️"
- 7 огоньков 🔥 (активные — цветные, неактивные — grayscale)
- Прогресс: "Прогресс: N / 7"
- Кнопка "Забрать +1 ❤️" (активна если canClaimDaily):
  - Создаёт событие `daily_claim {streak: N+1, new_balance: balance+1}`
  - После: перезагружает данные
  - Если уже нажата сегодня: "Получено ✓" (disabled, grey)
- Кнопка "Неделя +3 ❤️" (активна если streak >= 7):
  - Создаёт событие `weekly_bonus {streak_reset: "true", bonus_hearts: "3", new_balance}`
  - Создаёт событие `daily_claim {streak: "0", new_balance}`
  - Сбрасывает streak до 0

**Логика canClaimDaily:** Фильтруем `events.device_id == deviceId && event_type == "daily_claim"` → последний → `created_at` сегодня в локальном часовом поясе → если сегодня, то false.

**Блок: ComplimentCard**
- Фиксированная высота (approx 120dp)
- Случайный комплимент из `compliments` (enabled=true)
- При нажатии — выбирается другой случайный (не тот же)
- Если комплиментов нет: заглушка

**Состояния экрана:** loading (ProgressView) → error (сообщение + кнопка "Повторить") → success.
**Pull-to-refresh** поддерживается.

---

### Экран: GirlTasksScreen (Задания)

**Файл:** `GirlTasksScreen.swift`

**Секции (по статусу):**
1. ⭐ Новые задания (`not_accepted`, enabled=true, !isExpired)
2. 🔥 В процессе (`in_progress`, enabled=true, !isExpired)
3. 🕐 На проверке (`in_review`, enabled=true, !isExpired)
4. ✅ Выполнено (`completed`, enabled=true)

**Карточка задания (GirlTaskCard):**
```
┌────────────────────────────────────────┐
│ [Заголовок задания]     [+N ❤️ badge] │
│ [Описание]                             │
│ [Лёгко/Средне/Сложно badge] [🔁 repeat]│
│ [Временные метки: Доступно через / Истекает через] │
│ [Кнопка действия / Статус-бейдж]       │
└────────────────────────────────────────┘
```

**Кнопки по статусу:**
- `not_accepted` + доступно → "Принять задание" 👍 → PATCH status=in_progress
- `not_accepted` + не доступно (isNotYetAvailable) → "🔒 Будет доступно через X" (disabled)
- `in_progress` → "Отправить на проверку" ✈️ → PATCH status=in_review
- `in_review` → "Ожидаем проверки…" 🕐 (только индикатор)
- `completed` → "Выполнено! +N ❤️" ✅ (только индикатор)

**Сложность:** easy=green, normal=orange, hard=red (цвет карточки + тени).

**isExpired:** `ends_at < now()` OR `due_at < now()`
**isNotYetAvailable:** `starts_at > now()` OR `next_available_at > now()`

**Временные метки:**
- "Доступно через X ч/дней" — если isNotYetAvailable
- "Истекает через X ч/мин" — если expires_at близко (красный если < 1 часа)

**Состояния:** loading → error → empty ("Задания появятся здесь...") → list.

---

### Экран: GirlShopScreen (Магазин)

**Файл:** `GirlShopScreen.swift`

**Загрузка:**
```kotlin
async {
    val regular = fetchStoreItems(partnerDeviceId)   // enabled=true
    val limited = fetchLimitedStoreItems(partnerDeviceId)  // enabled=true + !истёкшие
    val events = fetchEvents(limit=100)
    balance = events.filter { deviceId }.firstNotNullOrNull { it.new_balance }
}
```

**Layout:**
```
NavigationTitle: "Магазин"  ToolbarRight: "Баланс: N ❤️"
─────────────────────────────
⏳ Лимитированные предложения   (горизонтальный scroll если есть)
─────────────────────────────
🛍 Постоянные товары            (LazyVerticalGrid 2 колонки)
─────────────────────────────
```

**Лимитированные секция (горизонтальный список):**
- Показывать ТОЛЬКО если `enabled=true` И (`ends_at IS NULL` OR `ends_at > now()`)
- Таймер: "Закончится через Xд Yч" / "Закончится через Xч Yм" (оранжевый текст)
- Таймер "Доступно через..." если `starts_at > now()`

**Карточка обычного товара (2 колонки, фиксированная высота):**
```
┌─────────────┐
│    [emoji]  │
│   [title]   │
│  [desc?]    │
│             │
│ [Купить N❤️]│← кнопка внизу, фиксировано
└─────────────┘
```
- Кнопка disabled + grey если `balance < price_hearts`
- При нажатии: ConfirmationDialog "Купить «title»? У вас N ❤️. Останется M ❤️"
- При подтверждении: вставка события `purchase {item_id, item_title, price_hearts, new_balance}`
- Локально: `heartsBalance -= price_hearts`
- Alert result: success "«title» куплено! −N ❤️" / failure "Недостаточно ❤️"

**Остаток/неограниченно:** `max_quantity = null` → не показываем. `max_quantity != null` → "Осталось: N".

**Состояния:** loading → error → content. Pull-to-refresh.

---

### Экран: GirlAchievementsScreen (Достижения)

**Файл:** `GirlAchievementsScreen.swift`

**Заголовок:** "Наши достижения 🏆" + "Мы вместе уже N дней 💕"

**Список достижений (sorted by unlock_days ASC):**
- Каждая строка: title + description + статус
  - Открыто (`daysTogether >= unlockDays`): "Открыто ✅ · Нажми, чтобы посмотреть"
  - Закрыто: "🔒 Откроется через N дн."
- Нажатие на открытое → modal sheet `GirlAchievementDetailScreen`

**GirlAchievementDetailScreen (Detail Viewer):**
- Полупрозрачный фон (scrim), карточка по центру
- Карусель фотографий (свайп влево/вправо)
  - Бесконечный свайп: массив path дублируется ×3 (jump в середину без анимации)
  - Индикаторы точек (dots): текущая больше и ярче
  - Кнопки "‹ Предыдущее" / "Следующее ›" + счётчик "N / M"
- Если фото нет: "🌟 Фото ещё не добавлены"
- Описание достижения под каретом

**Загрузка фото:**
- `GET /achievement_photos?device_id=eq.<partner_device_id>` → получаем пути
- Public URL: `<SUPABASE_URL>/storage/v1/object/public/achievement_photo/<path>`
- Thumbnails: `thumb_<filename>` в том же каталоге (fallback на оригинал)
- AsyncImage / Coil с placeholder и error state

---

### Экран: MailScreen (Почта)

**Файл:** `MailScreen.swift`

Tabs: **Входящие | Отправленные**

**Входящие:**
- `GET /pair_mail?pair_id=eq.<pair_id>&receiver_user_id=eq.<my_user_id>&deleted_by_receiver=eq.false&order=created_at.desc`
- Значок непрочитанных (read_at IS NULL)
- При открытии письма: PATCH read_at = now()
- Удалить: PATCH deleted_by_receiver = true

**Отправленные:**
- `GET /pair_mail?pair_id=eq.<pair_id>&sender_user_id=eq.<my_user_id>&deleted_by_sender=eq.false&order=created_at.desc`
- Удалить: PATCH deleted_by_sender = true

**Написать письмо:**
- receiver_user_id = partner_user_id (из PairStateManager)
- Поля: subject (необязательно), body (обязательно)
- POST /pair_mail

---

### Экран: GirlSettingsScreen (Настройки)

**Файл:** `GirlSettingsScreen.swift`

**Секции:**

1. **Аккаунт:**
   - Статус: иконка person (зелёная если linked) + "Аккаунт привязан" / "Гость"
   - Email (если привязан)
   - Если НЕ привязан: [Привязать к аккаунту] [Войти в аккаунт]
   - Если привязан: [Выйти из аккаунта] (destructive)

2. **Профиль:**
   - [Мой профиль →] → открывает ProfileScreen (sheet)

3. **Пара:**
   - Если активна: "Пара активна ✅"
   - Если не активна: "Ожидаем партнёра" + код приглашения + [Копировать]

4. **Оформление:**
   - Темы: Системная / Светлая / Тёмная (checkmark у выбранной)

**Диалог выхода:** "Выйти из аккаунта? Данные пары останутся на устройстве."

---

### Экран: PairGatingView (Блокировка вкладок)

**Файл:** `PairGatingView.swift`

Если `!pairState.isPairActive`:
```
─────────────────
  🔒
  Партнёр ещё не подключился
  Эти функции станут доступны, 
  когда партнёр присоединится к паре
─────────────────
```
Иначе — показываем содержимое.

---

### Экран: PairGenderSelectionScreen (Выбор роли)

Первый экран если `selected_gender` пустой:
- Кнопка "Я парень" → `selectedGender = "boy"`
- Кнопка "Я девушка" → `selectedGender = "girl"`

---

### Экран: PairSetupScreen (Настройка пары)

Если `selected_gender` установлен но пара не создана:
- [Создать пару] → генерация invite_code + ожидание партнёра (polling 4 сек)
- [Присоединиться] → поле ввода кода → join pair flow
- [← Выбрать другой пол] → сброс

---

### Экран: ResetPasswordScreen

Full screen modal, показывается после deep link recovery:
- Поле: "Новый пароль" (min 6 символов)
- Поле: "Повторить пароль"
- Кнопка "Сохранить" → `supabase.auth.update(password: newPassword)`
- После успеха: закрыть экран

---

### Экран: ProfileScreen

Sheet, доступен из Settings:
- Поля: display_name, birth_date (DatePicker), about
- Дата начала отношений: DatePicker → сохраняется в `pairs.relationship_start_date`
- `UPSERT /user_profiles` + `PATCH /pairs?id=eq.<pair_id> {relationship_start_date}`

---

## 7. FILE MAP: Файлы → Модули

| Файл (iOS) | Категория | Что внутри | Ключевые функции |
|---|---|---|---|
| `SupabaseClient.swift` | Networking / Models | Все DTOs + все сетевые функции | `fetchEvents`, `insertEvent`, `fetchStoreItems`, `saveStoreItem`, `fetchLimitedStoreItems`, `fetchCompliments`, `fetchTasks`, `updateTaskStatus`, `saveTask`, `deleteTask`, `sendCommand`, `fetchAchievements`, `saveAchievement`, `uploadAchievementImage`, `awardTaskReward`, `createPairAndInviteCode`, `joinPairByCode`, `fetchMyPair`, inbox/sent/sendMail |
| `PairService.swift` | Pairing / Models | DTOs (AppUserDTO, PairDTO), полные CRUD-функции для pairing | `upsertAppUser`, `createPair`, `addPairMember`, `fetchPairById`, `fetchPairByInviteCode`, `fetchPairByOwnerUserId` |
| `AuthManager.swift` | Auth | Auth flow, state, signUp, signIn, signOut, reset password, link auth_user_id | `signUpAndLink`, `signIn`, `signOut`, `resetPassword`, `handleRecoveryURL`, `updatePassword`, `linkAuthToLocalAppUser` |
| `PairSession.swift` | State / Storage | Observable состояние пары + DataStore-like persistence | все @Published свойства + `clear()` + `resetGenderAndPair()` |
| `PairStateManager.swift` | State / Sync | Центральный менеджер: isPairActive, profiles, polling | `load()`, `startPolling()`, `stopPolling()`, `saveMyProfile()`, `daysTogether` |
| `ProfileService.swift` | Networking | CRUD профилей и пар | `fetchMyProfile`, `upsertMyProfile`, `fetchProfile`, `fetchPartnerUserId`, `fetchPairWithDate`, `updateRelationshipStartDate` |
| `EventsViewModel.swift` | ViewModel | Загрузка событий, вычисляемые метрики для дашборда | `loadEvents()`, `partnerEvents`, `latestHeartsBalance`, `latestStreak`, `daysTogether` |
| `CommandsViewModel.swift` | ViewModel / Commands | Отправка команд парнем | `sendLovePulse`, `sendAdjustHearts`, `sendReminderText` |
| `NotificationsManager.swift` | Notifications | Уведомления по событиям партнёра | `handleNewEvents`, `sendNotification` |
| `GirlHomeViewModel.swift` | ViewModel (Girl) | Метрики для Home screen | `load()`, `claimDailyBonus()`, `claimWeeklyBonus()`, `calculateMetrics()`, `pickRandomCompliment()` |
| `GirlHomeScreen.swift` | UI (Girl) | Home screen (заголовок, прогресс, streak, комплимент) | DaysTogetherHeader, AchievementsProgressCard, StreakCard, ComplimentCard |
| `GirlShopScreen.swift` | UI (Girl) | Магазин (regular + limited items, purchase) | GirlShopItemCard, GirlLimitedItemCard, `purchase()` |
| `GirlTasksScreen.swift` | UI (Girl) | Задания по секциям + карточки | GirlTaskCard, `accept()`, `submitForReview()` |
| `GirlAchievementsScreen.swift` | UI (Girl) | Достижения + детальный просмотр + карусель | GirlAchievementRow, GirlAchievementDetailScreen, InfinitePhotoCarousel |
| `GirlSettingsScreen.swift` | UI (Girl) | Настройки девушки | Auth section, Pair section, Theme section |
| `GirlContentView.swift` | UI (Girl) | TabView + routing | GirlTab enum, 5 tabs |
| `ContentView.swift` | UI (Boy) | TabView для парня | 5 tabs |
| `DashboardView.swift` | UI (Boy) | Сводка, статистика, проверка заданий | TopSummaryCard, ReviewTaskRow, EventMiniCard |
| `ContentEditorScreen.swift` | UI (Boy) | Редактор (store, compliments, tasks) | StoreItemsEditorView, ComplimentsEditorView, TasksEditorView |
| `TasksEditorViewModel.swift` | ViewModel (Boy) | CRUD заданий | `load`, `save`, `setStatus`, `delete` |
| `TasksReviewViewModel.swift` | ViewModel (Boy) | Проверка заданий в_review | `load`, `approve`, `reject` |
| `LoveControlCenterApp.swift` | App Entry | Инициализация, routing, deep links | `initializeApp()`, `reinitializeFromDefaults()`, `showResetPasswordScreenViaUIKit()` |
| `PairSetupScreen.swift` | UI (Onboarding) | Создание/присоединение к паре | create flow, join flow |
| `PairGatingView.swift` | UI | Блокировка функций если пара не активна | |
| `ThemeManager.swift` | Theme | Управление темой | `AppTheme` enum (system/light/dark) |
| `AppDelegate.swift` | App | UIApplicationDelegate | |
| `AccountSheets.swift` | UI (Auth) | RegisterAccountSheet, LoginAccountSheet | |
| `ResetPasswordScreen.swift` | UI (Auth) | Сброс пароля | |
| `ProfileScreen.swift` | UI | Профиль пользователя | |
| `MailScreen.swift` | UI | Почта (входящие/отправленные) | |
| `EventsScreen.swift` | UI (Boy) | Список всех событий с фильтрами | |
| `AchievementsScreen.swift` | UI (Boy) | Редактор достижений | |
| `SettingsScreen.swift` | UI (Boy) | Настройки парня | |
| `TasksReviewScreen.swift` | UI (Boy) | (standalone, не используется в основной навигации) | |

---

## 8. Android Parity Checklist

### MUST HAVE (критично для работы)

#### Auth & Identity
- [ ] Генерировать device_id (UUID) при первом запуске, хранить в DataStore
- [ ] Anonymous sign-in в Supabase при старте (если нет реальной сессии)
- [ ] Проверять существующую сессию при старте; пропускать anonymous если сессия реальная
- [ ] `signUpAndLink(email, password)` → signUp → PATCH app_users.auth_user_id
- [ ] `signIn(email, password)` → GET app_users by auth_user_id → restore data OR show dialogs
- [ ] `signOut()` → signOut → signInAnonymously → clear pair state
- [ ] `resetPassword(email)` → `resetPasswordForEmail` с redirectTo deep link
- [ ] Deep link handler `lovecontrol://auth-callback` → `session(from: url)` → показать ResetPasswordScreen
- [ ] `updatePassword(newPassword)` → `supabase.auth.updateUser`
- [ ] Сохранение/чтение всех ключей DataStore: deviceId, pair_*, auth_*

#### Pairing
- [ ] Выбор роли ("Я девушка" → "girl")
- [ ] Create pair flow (owner)
- [ ] Join pair flow (partner: ввод кода → найти → PATCH pairs + POST pair_members)
- [ ] Polling активации пары каждые 4 сек (пока не подключится партнёр)
- [ ] isPairActive = partner_user_id != null OR activated_at != null
- [ ] Сохранить partner_device_id из pairs (owner_device_id для девушки)
- [ ] PairGatingView: заблокировать вкладки если isPairActive=false

#### Commands
- [ ] Polling команд каждые 15 сек (WorkManager)
- [ ] Обработать `love_pulse` → уведомление/анимация
- [ ] Обработать `adjust_hearts` → вставить событие `remote_adjust` + обновить баланс
- [ ] Обработать `show_reminder` → уведомление с текстом
- [ ] ACK команды: PATCH commands.consumed_at
- [ ] Защита от повторной обработки (processed ids)
- [ ] Системное уведомление если приложение в background

#### Home Screen
- [ ] Загрузка events (limit=200), фильтр по device_id
- [ ] Вычислить баланс (последний new_balance из событий)
- [ ] Вычислить streak (последний streak из daily_claim)
- [ ] Вычислить canClaimDaily (последний daily_claim сегодня?)
- [ ] Отобразить daysTogether (из relationship_start_date или activated_at)
- [ ] 7 огоньков 🔥 (активные/неактивные)
- [ ] Кнопка "Забрать +1 ❤️" → insertEvent daily_claim
- [ ] Кнопка "Неделя +3 ❤️" (если streak >= 7) → insertEvent weekly_bonus + daily_claim{streak:0}
- [ ] Случайный комплимент (из /compliments), кнопка перемешать
- [ ] Прогресс достижений (до следующего)
- [ ] Pull-to-refresh
- [ ] Offline: показывать кеш если нет сети

#### Shop
- [ ] Загрузить store_items (partner_device_id, enabled=true)
- [ ] Загрузить limited_store_items (partner_device_id, enabled=true, !истёкшие)
- [ ] Отобразить баланс в toolbar
- [ ] Grid 2 колонки для обычных товаров
- [ ] Горизонтальный скролл для лимитированных
- [ ] Таймер "Закончится через..." для limited items
- [ ] ConfirmationDialog при покупке
- [ ] insertEvent purchase + обновить локальный баланс
- [ ] Кнопка disabled если balance < price

#### Tasks
- [ ] Загрузить tasks (partner_device_id)
- [ ] Разбить по секциям: not_accepted, in_progress, in_review, completed
- [ ] Фильтр: enabled=true + !isExpired
- [ ] Кнопка "Принять" → PATCH status=in_progress
- [ ] Кнопка "На проверку" → PATCH status=in_review
- [ ] Отображение сложности (цвет карточки)
- [ ] Временные метки (доступно через / истекает через)
- [ ] Заблокированные задания (isNotYetAvailable)

#### Achievements
- [ ] Загрузить achievements (partner_device_id, sorted by unlock_days)
- [ ] Загрузить achievement_photos (partner_device_id)
- [ ] Список с открытыми/закрытыми
- [ ] Modal detail viewer
- [ ] Карусель фото (свайп, dots, кнопки Prev/Next)
- [ ] Бесконечный свайп (triple array trick)
- [ ] AsyncImage с placeholder/error (Coil)

#### Settings
- [ ] Отображение статуса аккаунта
- [ ] Привязать / Войти / Выйти
- [ ] Профиль (sheet)
- [ ] Пара: статус + invite code + Copy
- [ ] Выбор темы

#### Notifications
- [ ] Запросить разрешение на уведомления при старте (boy role)
- [ ] Для Android: NotificationChannel, NotificationManager

---

### NICE TO HAVE

- [ ] Анимация пульса сердца на Home screen
- [ ] Анимация spring при загрузке progress bar
- [ ] Граyscale → цветная анимация огоньков
- [ ] FillProfilePromptView после активации пары
- [ ] Почта (MailScreen) — полный функционал
- [ ] Аватар в профиле (загрузка в Storage)
- [ ] Локальная очередь событий при offline (Room DB)
- [ ] Infinite photo carousel без прыжков (ViewPager2 trick)

---

### Что сломается если не сделать

| Функция | Последствие |
|---|---|
| `linkAuthToLocalAppUser` | При смене устройства данные не восстановятся |
| `consumed_at` ACK для команд | Команды будут применяться повторно бесконечно |
| Polling commands | Команды парня не будут получены вообще |
| Фильтр по device_id | Баланс/streak будут показывать чужие данные |
| `canClaimDaily` проверка | Можно будет клеймить баланс несколько раз в день |
| `isPairActive` gate | Все вкладки будут открыты без пары |
| Cache (compliments/store/tasks) | При offline приложение будет пустым |

---

## 9. Known Issues / TODO (из iOS кода)

### 1. Двойной механизм daysTogether
**Проблема:** `daysTogether` вычисляется в трёх местах: `PairStateManager.daysTogether` (от relationship_start_date / activated_at), `GirlHomeViewModel.daysTogether` (от последнего события), `GirlAchievementsViewModel.daysTogether` (от последнего события).

**Правильно:** **Single Source of Truth** = `PairStateManager.daysTogether`. Остальные должны читать оттуда. iOS уже частично это делает (`GirlHomeScreen` берёт `pairState.daysTogether` с fallback на `vm.daysTogether`), но `GirlAchievementsViewModel` считает сам от событий.

**Android:** использовать только `PairStateManager.daysTogether` (от `relationship_start_date` или `activated_at`).

### 2. Balance рассчитывается из событий
**Проблема:** Нет отдельного поля "баланс" в БД. Баланс = `new_balance` из последнего события. Если события нет — баланс = 0. При очистке событий баланс потеряется.

**Android:** хранить последний известный баланс в DataStore (`last_known_balance`) как дополнительный кеш.

### 3. Дублирование записей в pair_members
**Проблема:** В коде есть несколько мест, где вызывается `addPairMember`. Теоретически возможно дублирование (хотя UNIQUE index должен это предотвращать). Ошибка 23505 должна gracefully игнорироваться при addPairMember.

**Android:** обрабатывать 23505 при `addPairMember` как успех (запись уже существует).

### 4. Timezone при проверке canClaimDaily
**Проблема:** `createdAt` хранится в UTC (timestamptz). Проверка "сегодня" должна делаться в **локальном** часовом поясе пользователя, иначе в полночь по UTC будут баги.

**Android:** `Calendar.getInstance().isToday(date)` с учётом локального timezone (ZoneId.systemDefault()).

### 5. ISO8601 парсинг дат
**Проблема:** Supabase возвращает даты в разных форматах (`2026-01-15T12:00:00.000000+00:00`, `2026-01-15 12:00:00.000000Z`, `2026-01-15T12:00:00Z`). iOS-код использует несколько DateFormatter-ов для парсинга. 

**Android:** использовать `DateTimeFormatter` с несколькими форматами или `Instant.parse()` с ISO_OFFSET_DATE_TIME → fallback `SimpleDateFormat`.

### 6. ANON KEY в коде
**Проблема:** ANON_KEY зашит прямо в Swift-файлах (SupabaseClient.swift, PairService.swift, AuthManager.swift, ProfileService.swift — дублирование).

**Android:** вынести в BuildConfig или local.properties.

### 7. Команды polling в фоне
**Проблема:** iOS не имеет фоновых задач для polling команд (только при открытом приложении через Timer/Task). Android WorkManager имеет минимальный интервал 15 минут. 

**Android:** использовать Foreground Service для активного polling пока приложение открыто, WorkManager для фонового (15 min).

### 8. RLS (Row Level Security)
**Missing info:** Неизвестно, настроены ли RLS политики для таблиц. Судя по тому, что iOS использует ANON_KEY напрямую (без Bearer токена пользователя) для всех запросов к events/commands/store_items — либо RLS отключён, либо настроен для anon роли. **Проверить в Supabase Dashboard → Authentication → Policies**.

### 9. Limited store items — фильтрация истёкших
**Текущее в iOS:** `limitedItems = limited.filter { $0.enabled }` — **НЕ фильтрует истёкшие**.
**Правильно:** `limitedItems = limited.filter { $0.enabled && ($0.endsAt == nil || $0.endsAt! > Date()) }`.
**Android:** реализовать правильно с фильтром по endsAt.

### 10. awardTaskReward — вычисление баланса
**Текущее:** функция `awardTaskReward` пытается получить последний баланс из fetchEvents, что может привести к неверному балансу при ретраях или race conditions.

**Правильно:** парень должен видеть актуальный баланс перед тем как одобрить задание. Рекомендация: добавить баланс в UI при проверке.

### 11. Missing: fetchCommands
**Missing info:** В iOS-проекте **нет** функции `fetchCommands` для получения команд (только `sendCommand`). Девушка (Android) должна реализовать polling самостоятельно:
```kotlin
GET /commands?target_device_id=eq.<deviceId>&consumed_at=is.null&order=created_at.asc
```

### 12. Limited Store Items — поле `starts_at`
**Текущее в iOS UI:** Показывается только таймер "Закончится через...". Если `starts_at > now()` (товар ещё не начался) — в iOS UI не отображается специальный индикатор (товар просто показывается).

**Android:** показывать "Доступно через X" если `starts_at > now()`, и кнопку купить делать disabled.

---

## Приложение: Ключевые константы

```kotlin
object SupabaseConfig {
    // Взять из SupabaseClient.swift → SUPABASE_ANON_KEY, хранить в local.properties / BuildConfig
    const val URL = "https://koyqeszgpnczmluqbueo.supabase.co"
    const val ANON_KEY = BuildConfig.SUPABASE_ANON_KEY  // определить в local.properties
    const val ACHIEVEMENT_BUCKET = "achievement_photo"
    const val DEEP_LINK_SCHEME = "lovecontrol"
    const val DEEP_LINK_HOST = "auth-callback"
}

object DataStoreKeys {
    val DEVICE_ID = stringPreferencesKey("deviceId")
    val PAIR_SELECTED_GENDER = stringPreferencesKey("pair_selected_gender")
    val PAIR_ID = stringPreferencesKey("pair_id")
    val PAIR_USER_ID = stringPreferencesKey("pair_user_id")
    val PAIR_PARTNER_USER_ID = stringPreferencesKey("pair_partner_user_id")
    val PAIR_PARTNER_DEVICE_ID = stringPreferencesKey("pair_partner_device_id")
    val PAIR_IS_CONNECTED = booleanPreferencesKey("pair_is_connected")
    val PAIR_PARTNER_CONNECTED = booleanPreferencesKey("pair_partner_connected")
    val PAIR_INVITE_CODE = stringPreferencesKey("pair_invite_code")
    val PAIR_MY_DEVICE_ID = stringPreferencesKey("pair_my_device_id")
    val AUTH_USER_ID_LINKED = stringPreferencesKey("auth_user_id_linked")
    val AUTH_LINKED_EMAIL = stringPreferencesKey("auth_linked_email")
    val AUTH_IS_LINKED = booleanPreferencesKey("auth_is_linked")
    val PROFILE_PROMPT_SHOWN = booleanPreferencesKey("profile_prompt_shown")
    val LAST_KNOWN_BALANCE = intPreferencesKey("last_known_balance")
}
```

---

*Документ создан на основе анализа всех Swift-файлов проекта App-for-me-swift. Версия от 2026-02-26.*
