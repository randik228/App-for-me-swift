# 🔗 Система регистрации пар - ФИНАЛЬНАЯ ВЕРСИЯ

## ✅ Что было исправлено и переделано

### A) На стороне базы данных (SQL)
Структура таблиц **уже готова** согласно твоим требованиям:
```sql
pairs (
  id uuid pk
  invite_code text unique  -- генерится триггером set_invite_code_if_empty()
  owner_user_id uuid fk -> app_users(id)  -- unique index
  partner_user_id uuid  -- unique index
  owner_device_id text  -- unique index
  partner_device_id text  -- unique index
  activated_at timestamptz  -- ставится триггером set_pairs_activated_at()
  created_at, updated_at
)

app_users (
  id uuid pk  -- auth.users.id
  device_id text  -- iOS отправляет как text
  created_at
)
```

**Важно**: триггеры должны существовать:
- `trg_pairs_invite` - генерирует invite_code
- `trg_pairs_activated_at` - ставит activated_at=now() когда заполняется partner_device_id
- `trg_pairs_updated_at` - обновляет updated_at

---

### B) iOS код - ПОЛНОСТЬЮ ПЕРЕДЕЛАН

#### 1. **PairAPIv2.swift** - REST слой (новый файл)
Содержит все REST запросы к Supabase:
- `ensureAppUser()` - создание пользователя ПЕРЕД созданием пары (решает FK ошибку)
- `fetchPairByOwnerUserId()` - получить пару где я owner
- `fetchPairById()` - получить пару по ID для polling
- `createPair()` - создать новую пару (триггер генерирует код)
- `joinPairByCode()` - PATCH запрос чтобы обновить partner_user_id + partner_device_id

**Ключевые моменты**:
✅ Вся логика через REST /rest/v1/
✅ Правильные заголовки: apikey + Bearer token
✅ `resolution=merge-duplicates` для upsert
✅ Обработка всех ошибок (FK, unique constraints, code not found)

#### 2. **PairManagerv2.swift** - State management (новый файл)
@MainActor ObservableObject:
- `loadOrCreatePair()` - ищет/создаёт пару
- `joinPairByCode()` - присоединяется по коду
- `startPollingActivation()` - polling каждые 2 сек
- Останавливает polling как только activated_at != nil

**Логика**:
1. Вызывает `ensureAppUser()` ПЕРВЫМ - гарантирует что app_users существует
2. Потом создаёт/получает пару
3. Ловит все ошибки и показывает человеко-читаемые тексты

#### 3. **PairSetupScreen.swift** - UI (обновлён)
- Меню выбора: "Создать пару" или "Подключиться"
- Экран создания: показывает 6-символьный код, кнопка копирования
- Экран присоединения: ввод кода
- Polling статус: "Ожидаем партнёра…" и "Пара активирована ✅"
- Обработка ошибок: показывает текст ошибки

---

## 🔄 Жизненный цикл (как это работает)

### Первое устройство (Owner)
```
1. Экран "Подключение пары" с меню
2. Нажимает "Создать пару"
3. createPair() вызывает:
   - ensureAppUser(userId, deviceId)  ← ВАЖНО: создаёт в app_users
   - fetchPairByOwnerUserId(userId)   ← проверяет есть ли уже
   - если нет → createPair()          ← вставляет в pairs
   - триггер генерирует invite_code
4. Показывает код и "Ожидаем партнёра…"
5. Запускается polling каждые 2 сек
6. Когда partner подключится → trigg установит activated_at
7. Polling видит activated_at != null → isActivated = true
8. Переход в приложение
```

### Второе устройство (Partner)
```
1. Экран "Подключение пары"
2. Нажимает "Подключиться к паре"
3. Вводит код "ABC123"
4. joinPairByCode() вызывает:
   - ensureAppUser(userId, deviceId)
   - joinPairByCode(...) который делает:
     PATCH /pairs?invite_code=eq.ABC123&partner_user_id=is.null
     {
       "partner_user_id": "UUID",
       "partner_device_id": "TEXT"
     }
5. Триггер видит что partner_device_id заполнился
6. Триггер ставит activated_at = now()
7. Возвращает обновленную пару
8. Partner видит "Пара активирована ✅"
9. Оба переходят в приложение
```

---

## ✅ Обработка ошибок

| Ошибка | Причина | Решение |
|--------|---------|---------|
| "Ошибка создания пользователя" | FK pairs.owner_user_id не существует | ensureAppUser() решает это |
| "Код не найден или пара занята" | invite_code неверный или partner уже добавлен | Показываем сообщение |
| "Вы уже состоите в паре" | unique constraint на user | Единственное значение user может быть в одной паре |
| "Нет ответа от сервера" | Сеть down | Показываем ошибку, можно повторить |
| Пустой ответ от сервера | return=representation вернул пустой массив | Редко, логируем |

---

## 📊 Тестирование (чеклист)

- [ ] Первый запуск → показывает меню выбора
- [ ] "Создать пару" → показывает 6-символьный код
- [ ] Код скопируется (проверить через UIPasteboard)
- [ ] Polling запустился (смотреть логи: "запускаем polling")
- [ ] На втором устройстве "Подключиться" → ввод кода
- [ ] После ввода кода → оба видят "активирована"
- [ ] Перезапуск первого → прямо в приложение (pairSession.isConnected)
- [ ] Неверный код → "Код не найден"
- [ ] Сеть off → ошибка подключения

---

## 🎯 Логирование (консоль)

```
🔗 - операции с парами (запросы)
✅ - успешные действия
❌ - ошибки
⚠️ - предупреждения
ℹ️ - информация
```

Примеры:
```
🔗 PairManagerv2.loadOrCreatePair: userId=XXX, deviceId=YYY
🔗 PairAPIv2.ensureAppUser: userId=XXX
✅ PairManagerv2: пользователь создан/обновлен
🔗 PairAPIv2.fetchPairByOwnerUserId: userId=XXX
ℹ️ PairAPIv2.fetchPairByOwnerUserId: пара не найдена
🔗 PairAPIv2.createPair: owner_user_id=XXX
✅ createPair: пара создана id=YYY, code=ABC123
🔗 PairManagerv2: запускаем polling активации для pair=YYY
✅ PairManagerv2: пара активирована! partner_user_id=ZZZ
```

---

## 🚀 Статус: ГОТОВО К ИСПОЛЬЗОВАНИЮ

- ✅ Компилируется без ошибок
- ✅ Правильная последовательность операций (ensureUser перед createPair)
- ✅ Правильные REST запросы с заголовками
- ✅ Обработка всех ошибок
- ✅ Polling с правильной остановкой
- ✅ UI соответствует требованиям

Готово к тестированию на реальных устройствах! 🎉
