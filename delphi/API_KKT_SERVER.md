# HTTP API сервера ККТ (`kktserverindy`)

Документ описывает контракт **Delphi HTTP-сервера** для интеграции клиента на **любом языке**. Реализация: `uHttpServerFmu.pas`, логика ККТ: `uVariantPrint.pas` (драйвер **АТОЛ v10** `AddIn.Fptr10`).

**Связанные материалы:** схема чека — `ТЗ_print-check_json.md`; примеры вызовов — `kkt_client_emulator.py`, `kkt_client_emulator_scenarios.md`.

---

## 1. Подключение и топология

| Режим | Базовый URL | Пример |
|--------|-------------|--------|
| Напрямую к Delphi | `http://<host>:<port>` | `http://127.0.0.1:2580` |
| Через proxy 1C/FMU | `http://<host>:<proxyPort>/kkt` | `http://127.0.0.1:2579/kkt` |

- Порт Delphi по умолчанию: **2580** (секция `[HttpServer] Port` в INI приложения).
- Proxy снимает префикс `/kkt` и пересылает запрос на Delphi с тем же путём без префикса:  
  `GET http://127.0.0.1:2579/kkt/info` → `GET http://127.0.0.1:2580/info`.

Перед вызовами API нужно запустить `kktserverindy` и нажать **«Старт»** (HTTP-сервер активен).

---

## 2. Транспорт

| Параметр | Значение |
|----------|----------|
| Протокол | HTTP/1.1 |
| Кодировка тела | UTF-8 |
| Запросы с телом | `Content-Type: application/json; charset=utf-8` |
| Ответы | `Content-Type: application/json; charset=utf-8` |
| Рекомендуемый `Accept` | `application/json` |

### 2.1. Успех и ошибки

**Бизнес-успех:** HTTP-код **200–299** и в JSON поле `"result": 1`.

**Бизнес-ошибка:** обычно HTTP **200** с `"result": 0` и `"description": "текст"`.  
Исключения: **404** (`Not found: METHOD path`), **500** (необработанное исключение на сервере) — тело всё равно JSON с `result: 0`.

```json
{"result":1,"description":"OK"}
```

```json
{"result":0,"description":"текст ошибки"}
```

Дополнительные поля зависят от endpoint (см. ниже).

### 2.2. Очередь и таймауты

- Обращения к физической ККТ **сериализуются** (глобальная блокировка): параллельные запросы ждут друг друга. Async `check-marks` тоже идёт через эту очередь.
- Для проверки марки используйте асинхронный `check-marks`. Клиент получает `taskId`, а сервер выполняет проверку в фоне. Каждое чтение статуса использует отдельный HTTP-запрос.
- Учитывайте ограничение прокси на один синхронный вызов. В используемой сборке C# это 180 секунд. При `print-check` потеря подтверждений может потребовать повторной проверки нескольких марок. После обрыва связи проверьте результат по `receiptId` через /receipt-status.

### 2.3. Драйвер и кассир

Физическая ККТ — через **АТОЛ v10** (`AddIn.Fptr10`), JSON-задания (`processJson`). Параметры подключения (`ConnectionType`, COM/IP/remote) и кассир по умолчанию — в настройках Delphi (`[FRCash]`). Поле `"password"` в теле запросов **сервером не читается** (можно не передавать). Кассир в операциях — из `operator` / `cashierName` в JSON или из настроек.

### 2.4. Опциональное отключение COM

В теле любого POST, который парсится как JSON, можно передать:

```json
{"disconnect": true}
```

После успешного выполнения команды сервер разорвёт соединение с ККТ (вместе с основным телом запроса, например чеком).

---

## 3. Сводная таблица endpoints

| Метод | Путь | Тело | Назначение |
|-------|------|------|------------|
| GET | `/health` | — | Живость HTTP-сервиса (без опроса ККТ) |
| GET | `/version` | — | Канон версии для 1C77 KKT Updater (`component` + `version`) |
| POST/GET | `/exit` | — | Штатное завершение процесса (для updater; закрытие окна — в трей) |
| GET | `/info` | — | ИНН, ФН, серийный номер, связь с ККТ |
| GET | `/connection-status` | — | Статус связи + настройки из INI |
| POST | `/connect` | — | Подключение к ККТ (АТОЛ open) |
| POST | `/disconnect` | — | Отключение от ККТ |
| POST | `/print-check` | JSON чека или `nonFiscal` | Фискальный чек или слип (нефискальный документ) |
| POST | `/check-marks` | JSON | Проверка марки(ок) на ККТ |
| GET | `/check-marks/status` | — | Статус async-проверки (`?taskId=`) |
| POST | `/close-shift` | `{}` или JSON | Z-отчёт, закрытие смены |
| POST | `/x-report` | `{}` или JSON | X-отчёт без гашения |
| POST | `/cancel-check` | `{}` или JSON | Отмена открытого чека |
| POST | `/clear-buffer-of-marks` | `{}` или JSON | Очистка буфера маркировки на ФН |

Через proxy: те же пути с префиксом `/kkt`, например `POST /kkt/print-check`.

---

## 4. `GET /health`

Проверка, что HTTP-сервер запущен. **Не** обращается к кассе.

**Ответ при успехе:**

```json
{
  "result": 1,
  "description": "OK",
  "service": "kktserverindy",
  "status": "up",
  "version": "2026.7.23.6-atol",
  "driver": "atol"
}
```

`version` — версия exe + суффикс `-atol` (ветка под АТОЛ Fptr10).  
`driver` — всегда `"atol"` (раньше Штрих; отдельного значения нет).

---

## 4.1. `GET /version`

Контракт **1C77 KKT Updater** (CP3). Без опроса ККТ.

**Ответ:**

```json
{
  "component": "atol-service",
  "version": "2026.08.11-01"
}
```

`version` — канон `YYYY.MM.DD-NN` (из ProductVersion или нормализованного FileVersion).

---

## 4.2. `POST /exit` / `GET /exit`

Штатное завершение процесса ККТ-сервера. Нужно **1C77 KKT Updater** и админ-сценариям: закрытие окна пользователем **не** завершает процесс — окно уходит в системный трей (двойной клик по иконке — восстановить).

**Ответ:**

```json
{
  "result": 1,
  "description": "exiting"
}
```

После ответа процесс завершается. Если HTTP-сервер остановлен кнопкой «Стоп», endpoint недоступен.

---

## 5. `GET /info`

Подключение к ККТ (при необходимости) и чтение регистрационных данных.

**Ответ при успехе:**

| Поле | Тип | Описание |
|------|-----|----------|
| `serialNumber` | string | Заводской/серийный номер ККТ |
| `inn` | string | ИНН организации |
| `regNumber` | string | Регистрационный номер ККТ |
| `fnNumber` | string | Номер фискального накопителя |
| `connected` | boolean | Есть активное соединение с ККТ |
| `emulation` | boolean | Режим эмуляции без реального ФР (ККТ/печать). **РР (`POST /document`) эмуляция не подменяет — всегда реальный FMU** |

Пример:

```json
{
  "result": 1,
  "description": "OK",
  "serialNumber": "1234567890123456",
  "inn": "7700000000",
  "regNumber": "0000000000123456",
  "fnNumber": "9999078901234567",
  "connected": true,
  "emulation": false
}
```

---

## 6. `GET /connection-status`

Статус связи и параметры из конфигурации сервера (без принудительного `Connect`).

**Ответ при успехе (доп. поля):**

| Поле | Описание |
|------|----------|
| `connected` | boolean — драйвер открыт (`isOpened`) |
| `connectionType` | `usb` / `com` / `ip` |
| `comNumber` | номер COM (для `com`) |
| `ipAddress` | адрес (для `ip`) |
| `ipPort` | порт TCP (для `ip`) |
| `remoteServerAddr` | адрес удалённого сервера драйвера (опционально) |
| `cashierName` | имя кассира по умолчанию |
| `httpPort` | порт HTTP |
| `emulation` | boolean |
| `testReceiptMode` | boolean — тестовый режим без фискализации (`cancelReceipt`) |

Поля `password` / `baudRate` / `comPort` **не отдаются**.

---

## 7. `POST /connect` и `POST /disconnect`

**`/connect`** — применить настройки АТОЛ и `open()` драйвера.

Успех:

```json
{"result":1,"description":"OK","connected":true}
```

**`/disconnect`** — разорвать соединение.

Успех:

```json
{"result":1,"description":"OK"}
```

---

## 8. `POST /print-check`

Печать фискального чека **или** нефискального документа (слип). Полная схема фискального чека — в `ТЗ_print-check_json.md` и `sample-json-check.json`.

Если в корне `"type": "nonFiscal"` — печатается слип (§8.5), иначе — фискальный чек (`sell` / `sellReturn`).

### 8.1. Шапка чека

| Поле | Тип | Обяз. | Описание |
|------|-----|-------|----------|
| `type` | string | да | `sell` — приход; `sellReturn` — возврат |
| `taxationType` | string | да | `osn`, `usnIncome`, `usnIncomeOutcome`, `esn`, `patent` |
| `operator` | object | да | `operator.name` — ФИО кассира (открытие смены) |
| `payments` | array | да | Оплаты |
| `total` | number | да | Итог чека |
| `items` | array | да | Позиции и нефискальный текст |

**Оплаты (`payments[]`):**

| `type` | Назначение |
|--------|------------|
| `cash` | Наличные |
| `electronically` | Безнал / электронно |
| `credit` | Кредит |

Несколько элементов с одним `type` суммируются.

### 8.2. Позиция (`items[]`, `type: "position"`)

| Поле | Обяз. | Описание |
|------|-------|----------|
| `name` | да | Наименование |
| `price` | да | Цена за единицу |
| `quantity` | да | Количество |
| `tax` | да | `{ "type": "none" \| "vat20" \| "vat10" \| ... }` |
| `paymentObject` | да | Например `commodity`; при `mark` сервер выставит признак маркированного товара |
| `paymentMethod` | да | Например `fullPayment` |
| `department` | нет | Секция |
| `measurementUnit` | нет | `piece` / `шт` и др. |
| `mark` | нет | Код маркировки, **base64** |
| `markAccepted` | нет | `true` — марка уже принята через `/check-marks` |
| `permission` | нет* | Разрешительный режим для маркированного прихода |

\* Для маркированного **прихода** клиент должен передать `permission` с минимум `uuid` и `time` (см. ТЗ).

### 8.3. Нефискальный текст (`items[]`, `type: "text"`)

```json
{"type": "text", "text": "СКИДКА СУММА 20.00"}
```

Элементы `items` обрабатываются **строго по порядку**.

### 8.4. Ответ при успехе

```json
{
  "result": 1,
  "description": "OK",
  "checkNumber": 42,
  "serialNumber": "1234567890123456"
}
```

После успешной печати сервер **сбрасывает кэш** принятых марок чека.

### 8.5. Маркировка в чеке

- `markAccepted: true` — только отправка марки в чек (без полного онлайн-цикла).
- Поле отсутствует или `false` при наличии `mark` — полный цикл на ККТ при печати (медленнее).

### 8.6. Нефискальный документ / слип (`type: "nonFiscal"`)

Тот же endpoint `POST /print-check`. Тело — JSON-задание АТОЛ `nonFiscal` (как в драйвере / `ПечатьСлипаЧерезВнешнююПрограмму` в 1С).

| Поле | Тип | Обяз. | Описание |
|------|-----|-------|----------|
| `type` | string | да | `"nonFiscal"` |
| `items` | array | да | `text` и/или `barcode` |
| `printFooter` | bool | нет | по умолчанию `true` |

Элемент `text`:

| Поле | Описание |
|------|----------|
| `type` | `"text"` |
| `text` | строка |
| `alignment` | опционально: `left` / `center` / `right` |

Элемент `barcode`:

| Поле | Описание |
|------|----------|
| `type` | `"barcode"` |
| `barcode` | данные (URL и т.п.) |
| `barcodeType` | например `QR` |
| `scale` | масштаб (число) |

Пример:

```json
{
  "type": "nonFiscal",
  "printFooter": true,
  "items": [
    {
      "type": "text",
      "text": "ИНН: 7725760410 КПП: 772501001",
      "alignment": "center"
    },
    {
      "type": "barcode",
      "barcode": "https://check.egais.ru?id=cf1b1096-3cbc-11e7-b3c1-9b018b2ba3f7",
      "barcodeType": "QR",
      "scale": 7
    },
    {
      "type": "text",
      "text": "https://check.egais.ru?id=cf1b1096-3cbc-11e7-b3c1-9b018b2ba3f7",
      "alignment": "center"
    }
  ]
}
```

**Успех:**

```json
{"result":1,"description":"OK","nonFiscal":true}
```

Кэш марок **не** сбрасывается. Смена не открывается специально (достаточно `connect`). Поддерживается `"disconnect": true`.

---

## 9. Код маркировки (base64)

В JSON поля `mark` и элементы `marks[]` — **строка base64** от **бинарного** представления кода маркировки (в т.ч. с GS1-разделителем GS, байт `0x1D`).

**Не** передавайте «сырой» КМ с экранированием GS в JSON — сначала соберите байтовую строку, затем base64.

Пример (Python):

```python
import base64

mark_raw = "010460406000301021\u001d91EE10\u001d92..."  # или строка со сканера
mark_b64 = base64.b64encode(mark_raw.encode("latin-1")).decode("ascii")
```

Пример (C#):

```csharp
var bytes = Encoding.Latin1.GetBytes(markRaw);
var markB64 = Convert.ToBase64String(bytes);
```

Декодирование на сервере: стандартный Base64 → посимвольная строка для драйвера ККТ.

---

## 10. `POST /check-marks`

Проверка одной или нескольких марок на ККТ (цикл АТОЛ: `beginMarkingCodeValidation` → poll → `acceptMarkingCode` / cancel). При необходимости автоматически открывается смена (`cashierName` или имя из настроек).

### 10.1. Тело запроса

| Поле | Тип | Обяз. | Описание |
|------|-----|-------|----------|
| `type` | string | нет | `sell` (по умолчанию) или `sellReturn` — тип операции (регистр не важен: `sellreturn`) |
| `mark` | string | * | Одна марка, base64 |
| `marks` | string[] | * | Несколько марок, base64 |
| `cashierName` | string | нет | Кассир при открытии смены |
| `async` | boolean | нет | `true` — немедленный ответ с `taskId` |
| `checkPermission` | boolean | нет | `true` — дополнительно проверка РР через FMU `/document` (только приход) |
| `inn`, `fnNumber` | string | нет | Для РР; если пусто — берутся с ККТ |

\* Обязательно **либо** `mark`, **либо** непустой `marks`.

**Одна марка:**

```json
{
  "type": "sell",
  "mark": "MDEwNDYwNDA2MDAwMzAxMDIxTjRONTdSRENVRFZUTA==",
  "cashierName": "Иванов И.И."
}
```

**Несколько марок:**

```json
{
  "type": "sell",
  "marks": ["...base64...", "...base64..."]
}
```

**Async:**

```json
{
  "type": "sell",
  "mark": "...",
  "async": true
}
```

### 10.2. Ответ (sync, успех)

```json
{
  "result": 1,
  "description": "OK",
  "allAccepted": true,
  "hasWarnings": false,
  "marks": [
    {
      "index": 0,
      "accepted": true,
      "resultCode": 0,
      "description": "Код маркировки успешно проверен",
      "warning": "",
      "checkItemLocalResult": 0,
      "checkItemLocalError": 0,
      "markingType2": 0,
      "kmServerErrorCode": 0,
      "kmServerCheckingStatus": 0
    }
  ]
}
```

Исходы по марке (для клиента важны `accepted` / `warning` / `description`):

| Исход | `accepted` | `warning` | `description` |
|-------|------------|-----------|---------------|
| Принята | `true` | пусто | краткий успех |
| Принята с замечанием | `true` | текст (ОИСМ и т.п.) | успех / кратко |
| Не принята | `false` | пусто | причина отказа |

На корне: `allAccepted` — все `accepted: true` (в т.ч. с warning); `hasWarnings` — хотя бы у одной марки непустой `warning`.

Числовые поля `checkItemLocal*` / `kmServer*` — заглушки совместимости (`0`); клиенты их не читают.

При `checkPermission: true` и `type: sell` у элемента `marks[]` может быть вложенный объект `permission` (результат FMU).

Дополнительно на корне: `allPermissionAccepted` (boolean).

**Решение клиента:** для допуска к продаже обычно достаточно `allAccepted === true` и у каждой нужной марки `accepted === true`; при `hasWarnings` — показать `warning` оператору.

### 10.3. Ответ (async, принятие задачи)

```json
{
  "result": 1,
  "description": "OK",
  "async": true,
  "taskId": "a1b2c3d4-e5f6-7890-abcd-ef1234567890",
  "markValidationTimeoutSec": 180,
  "status": "pending"
}
```

Далее опрос по §11. С версии 2026.12.14.2-atol поле `markValidationTimeoutSec` показывает лимит ожидания статуса ККТ на одну марку в секундах. Старые серверы могут его пропускать.

---

## 11. `GET /check-marks/status`

**Query:** `taskId` — обязателен (как в async-ответе).

**Пока задача выполняется:**

```json
{
  "result": 1,
  "description": "OK",
  "taskId": "...",
  "status": "pending"
}
```

**Завершено (`status`: `completed` или `error`):** в ответе те же поля, что у sync `/check-marks`, плюс `taskId` и `status`. Тело результата — из фоновой задачи (включая `result`, `marks`, `allAccepted`, `permission`).

Ошибки: `taskId is required`, `task not found`.

Рекомендуемый интервал опроса составляет 0,5–2 с. Расширение 1С 1.0.7 передаёт по одной марке. На ожидание задачи оно отводит `markValidationTimeoutSec + 30` секунд. При отсутствии значения используется 180 + 30 секунд. Если в одну задачу передаётся несколько марок, учитывайте последовательное выполнение, очередь и отдельное время на разрешительный режим.

**Ленивый клиент 1С:** poll status **не обязателен**. Async `check-marks` по завершении пишет результат в серверный `FMarkCache`; при `print-check` Delphi сам возьмёт марки из кэша (или допроверит в pre-flight). Poll нужен только для UI «проверяется / OK / ошибка» на форме.

---

## 12. Служебные команды ККТ

Тело может быть пустым, `{}` или произвольный JSON (парсится, на логику не влияет).

### 12.1. `POST /close-shift`

Z-отчёт с гашением.

**Успех:**

```json
{
  "result": 1,
  "description": "OK",
  "documentNumber": 15
}
```

`documentNumber` — номер документа/смены после закрытия (как читает сервер с ККТ).

### 12.2. `POST /x-report`

X-отчёт без гашения.

**Успех:** `{"result":1,"description":"OK"}`

### 12.3. `POST /cancel-check`

Отмена открытого чека на ККТ; сбрасывается кэш принятых марок.

**Успех:** `{"result":1,"description":"OK"}`

### 12.4. `POST /clear-buffer-of-marks`

`clearMarkingCodeValidationResult` (АТОЛ) + сброс кэша марок на сервере.

**Успех:** `{"result":1,"description":"OK"}`

---

## 13. Типичные сценарии клиента

### 13.1. Старт смены / диагностика

1. `GET /health` — сервис жив.
2. `GET /info` — `connected`, `inn`, `fnNumber` для внешних систем.

### 13.2. Продажа с маркой (рекомендуемый поток)

1. `POST /check-marks` с `mark` (sync) → `allAccepted` и `accepted`.
2. `POST /print-check` с позицией: `mark`, `markAccepted: true`, `permission` (uuid/time для РР).
3. Сохранить `checkNumber`, `serialNumber` из ответа.

### 13.3. «Ленивый» клиент

Один вызов `POST /print-check` с `mark` без `markAccepted` — сервер выполнит полный маркировочный цикл при печати (дольше по времени).

### 13.4. Конец смены

1. При необходимости `POST /cancel-check`.
2. `POST /close-shift` → `documentNumber`.

---

## 14. Минимальный клиент (псевдокод)

```
function api(method, path, body=None):
    req = HTTP(method, baseUrl + path)
    req.header("Content-Type", "application/json; charset=utf-8")
    req.header("Accept", "application/json")
    req.timeout = 180
    if body != None:
        req.body = JSON.stringify(body)  // UTF-8
    resp = req.send()
    data = JSON.parse(resp.body)
    if resp.status not in 200..299 or data.result != 1:
        raise Error(data.description or resp.body)
    return data

// Печать
api("POST", "/print-check", receiptObject)

// Проверка марки
r = api("POST", "/check-marks", {"type":"sell", "mark": markB64})
assert r.allAccepted and r.marks[0].accepted
```

Через proxy замените пути: `/kkt/print-check`, `/kkt/check-marks`, и т.д.

---

## 15. Ограничения

- Один логический поток операций на одну ККТ, настроенную в Delphi; мульти-касса — отдельные инстансы/настройки подключения АТОЛ.
- Не полагайтесь на параллельную печать нескольких чеков с одного сервера — запросы выстраиваются в очередь.
- Старые задачи async (`taskId`) могут удаляться с сервера (хранится ограниченное число записей).
- В режиме `emulation` ответы могут быть успешными без реального ФР (для разработки).

---

## 16. Проверка интеграции

- Прямой сервер: `python kkt_client_emulator.py smoke`
- Через proxy: `python proxy_1c_client_emulator.py smoke`
- Чек из файла: `python kkt_client_emulator.py print-check --json sample-json-check.json`

Успешный smoke подтверждает совместимость клиента с контрактом API.

## 17. Подтверждения марок с версии 2026.12.14.1-atol

Передавайте один непустой `basketId` при проверке каждой марки и печати одной продажи. Для следующей корзины создайте новый идентификатор. Сервер сохраняет результаты ККТ и разрешительного режима по полному коду и направлению операции в памяти текущего экземпляра. Пауза дольше минуты больше не вызывает очистку буфера и повторный запрос. При печати сервер использует UUID и время исходного разрешения ТС ПИоТ.

Печать нового чека, отмена, явная очистка, смена корзины или смены ККТ и перезапуск сервера исключают использование прежних подтверждений в новой продаже. Ответ из журнала по уже завершённому `receiptId` не запускает новую печать. Если для продажи нет принятого решения, сервер проверяет марку и блокирует печать при отказе. Лимит ожидания незавершённой проверки ККТ не менялся.

## 18. Ожидание статуса марки с версии 2026.12.14.2-atol

Для `getMarkingCodeValidationStatus` по умолчанию выделяется 180 секунд. Положительное значение в INI конкретного экземпляра имеет приоритет. Отсутствующее, нулевое или отрицательное значение выбирает стандартный лимит.

```ini
[FRCash]
MarkValidationTimeout=180
```

С версии 2026.12.14-03 сервер показывает предупреждение над журналом, если в `[FRCash]` текущего экземпляра указано `MarkValidationTimeout=15`. Кнопка «Установить 180 с» повторно проверяет значение, записывает `180` только в этот INI и проверяет результат записи. Новый лимит действует со следующей проверки марки без перезапуска сервера. При отсутствии ключа уже действует 180 секунд. Остальные значения кнопка не меняет.

Лимит отсчитывается с первого `beginMarkingCodeValidation` одной марки по монотонным часам. Повторные попытки расходуют оставшееся время. Первый опрос выполняется сразу, следующие примерно раз в секунду, последний на границе лимита. При `ready:true` сервер сразу разбирает результат драйвера. Если на последнем опросе всё ещё `ready:false`, сервер вызывает отмену и возвращает `accepted:false`. Наличие ответа разрешительного режима не заменяет подтверждение ККТ.

Отдельный вызов драйвера, который уже выполняется, не прерывается этим таймером. Ожидание очереди и запрос FMU `/document` имеют отдельную длительность. При их затягивании клиент может исчерпать свой запас ожидания. Для диагностики смотрите `timeoutSec` у начала проверки, `осталосьМс` в отладочном журнале и итоговое число опросов.
