# smart-routing — отказоустойчивая маршрутизация для OpenWrt

Инженерное решение для повышения отказоустойчивости сети: роутер отслеживает, до каких адресатов трафик **не доходит по основному каналу**, проверяет их через **резервный канал** и закрепляет за ним только те адресаты, до которых резервный канал действительно доставляет трафик.

Состоит из двух пакетов:

| Пакет | Что делает |
|---|---|
| `smart-routing` | Демон мониторинга доступности + проверка через резервный канал + проактивный список доменов + UCI-конфиг |
| `luci-app-smart-routing` | Веб-интерфейс «Сервисы → Резервная маршрутизация» |

---

## 1. Зачем это нужно

Одиночный канал связи — единственная точка отказа. Если основной канал (WAN) перестаёт доставлять пакеты до части адресатов (потери на магистрали, аварии на апстриме, нестабильные маршруты), трафик к ним просто теряется. Администратор узнаёт об этом по жалобам «не открывается».

Тривиальное решение «пустить весь трафик через резервный канал» неэффективно по двум причинам:

1. **Резервный канал обычно медленнее и дороже.** Гнать через него весь трафик — расточительно, когда большая часть адресатов и так доступна по основному каналу.
2. **Не все адресаты достижимы через резервный канал.** Если маршрутизировать в резервный канал всё, что недоступно напрямую, туда попадут и просто неработающие ресурсы, которые и через резервный канал не ответят. Резервный канал засоряется бессмысленным трафиком.

Этот пакет решает обе задачи: резервный канал используется **выборочно** — только для тех адресатов, к которым основной канал не доставляет, и **только после подтверждения**, что резервный канал их реально достигает.

Дополнительно поддерживается проактивный список доменов: администратор задаёт домены, чья маршрутизация через резервный канал важна для стабильности сервисов. Список обновляется автоматически.

---

## 2. Как это работает

### Три уровня хранения адресов

Реализованы как три nftables-сета в таблице `inet srt_mark`:

| Сет | Уровень | Смысл | Маршрут |
|---|---|---|---|
| `probe4` | 1 | Адресат не ответил по основному каналу (кандидат) | временно через резервный канал, до проверки |
| `backup4` | 2 | Подтверждено: резервный канал доставляет | **всегда через резервный канал** |
| `dead4` | 3 | Недоступен по обоим каналам | основной канал (резервный не забиваем) |

Правило маркировки (`/etc/init.d/sr-policy`):

```
ip daddr @backup4  → meta mark 0x1   (prerouting + output)
ip daddr @probe4   → meta mark 0x1
```

Пакеты с `fwmark 0x1` маршрутизируются по таблице 100, где лежит default-маршрут через резервный канал (настраивается при поднятии резервного канала, см. §5).

### Цикл переключения на резервный маршрут

```
клиент → адресат (SYN ушёл, ответ не пришёл)
        ↓
монитор (sr-detect.sh): poll conntrack, ловит SYN_SENT [UNREPLIED]
        → адрес попадает в probe4
        ↓
проверка (sr-probe.sh): каждые N минут TCP-подключается к адресу через резервный канал
        ├─ успех  → backup4 (резервный маршрут)
        └─ провал → dead4  (основной канал, резервный не забиваем)
```

### Компоненты

| Файл | Роль |
|---|---|
| `/usr/bin/sr-detect.sh` | Монитор доступности. Раз в `detect_interval` сек читает `conntrack -L`, ищет TCP-соединения в состоянии `SYN_SENT [UNREPLIED]` (пакет ушёл, ответ не пришёл — признак потери на пути), добавляет публичные адреса в `probe4`. |
| `/usr/bin/sr-probe.sh` | Проверка резервного канала. Раз в `probe_interval` мин берёт батч (20 адресов) из `probe4` и проверяет каждый через `curl --connect-timeout` (TCP-подключение). Работает только когда резервный канал поднят (`default` в table 100). Успех → `backup4`, провал → `dead4`. |
| `/usr/bin/update-domains.sh` | Автообновление проактивного списка доменов. Качает список, генерирует конфиг для `dnsmasq` с `nftset`-директивой — при резолве таких доменов их адреса сразу попадают в `backup4`. |
| `/usr/bin/sr-sync-cron.sh` | Пересобирает cron-записи проверки и обновления списка из UCI. |
| `/usr/libexec/sr-status` | Отдаёт JSON-статус (`backup_up`, размеры сетов) для LuCI. |
| `/usr/libexec/sr-action` | Обработчик действий LuCI (обновить список, сбросить сеты, перезапуск). |
| `/etc/init.d/sr-policy` | Создаёт таблицу `inet srt_mark`, сеты, правила mark и восстанавливает их из `.list`-файлов при старте. |
| `/etc/init.d/sr-monitor` | procd-демон монитора (respawn). |
| `/etc/config/smart-routing` | UCI-конфигурация. |

### Персистентность

Адреса из сетов дублируются в файлы `/etc/smart-routing/{backup4,probe4,dead4}.list` и восстанавливаются при загрузке роутера. `dead4.list` хранит пары `IP <unix-ts>` (для TTL), `backup4.list`/`probe4.list` — просто IP.

---

## 3. Особенности поведения

- **Первая попытка теряется.** Адресат, до которого трафик не доходит, при первом обращении даёт таймаут (только так он появляется в conntrack). Дальше адрес уже в сете → повторная попытка идёт через резервный канал. Это осознанный компромисс: «большая часть сети работает по основному каналу, а ретрай догонит».
- **Проверка активная.** Роутер сам открывает TCP-соединение к кандидату через резервный канал (`curl`), а не ждёт ретрая клиента. Решение «резервный канал доставляет или нет» принимается самим роутером.
- **Только подтверждённый маршрут закрепляется.** Ни один адрес не попадёт в постоянный резервный маршрут, пока проверка не подтвердила доставку через резервный канал.
- **`probe4` ограничен 500 адресами** (защита от неограниченного роста, пока резервный канал выключен и проверять нечем).

---

## 4. Требования

- OpenWrt (проверено на **25.12.5**, ядро 6.12, arm64 — NanoPi R4S). Должно работать на 22.03+.
- Настроенный резервный канал с таблицей маршрутизации **100** и default-маршрутом через него (§5).
- Зависимости (ставятся автоматически): `curl`, `conntrack`, `nftables`.
- Для проактивного списка доменов: **`dnsmasq-full`** (с поддержкой `nftset`). Реактивный слой работает и без него.
- Для веб-интерфейса: **LuCI** (`luci-base`).

---

## 5. Предварительная настройка резервного канала (вне пакета)

Пакет не настраивает сам резервный канал — он только **помечает** пакеты (`mark 0x1`) на основе сетов. Маршрутизацию метки настраивает резервный канал. Ожидается:

```sh
# правило: пакеты с fwmark 0x1 → таблица 100
ip rule add fwmark 0x1 lookup 100

# таблица 100: default через резервный канал (например wg0)
ip route add default dev wg0 table 100
```

Резервным каналом может быть любой туннель или второй WAN — важно лишь, чтобы у него была таблица маршрутизации 100 с default-маршрутом.

Пример для WireGuard-интерфейса в `/etc/config/network`:

```
config interface 'wg0'
    option proto 'wireguard'
    option private_key '...'
    list addresses '10.8.1.23/32'
    option table '100'
    option route_allowed_ips '0'
    ...
```

Важно: `route_allowed_ips 0` (или ручное `ip rule`/`ip route`) — чтобы резервный канал не перехватывал весь трафик по default-маршруту, а только трафик с меткой `0x1`.

---

## 6. Установка

### Способ A — собрать из OpenWrt SDK (правильный, даёт .apk)

```bash
# 1. Скачать SDK под архитектуру роутера (R4S = aarch64_cortex-a53)
#    с https://downloads.openwrt.org/ (targets → rockchip/armv8)
tar -xf openwrt-sdk-*.tar.xz
cd openwrt-sdk-*/

# 2. Скопировать пакеты
mkdir -p package/smart-routing package/luci-app-smart-routing
cp -r /path/to/repo/smart-routing/*          package/smart-routing/
cp -r /path/to/repo/luci-app-smart-routing/* package/luci-app-smart-routing/

# 3. Собрать
make package/smart-routing/compile V=s
make package/luci-app-smart-routing/compile V=s

# 4. Результат: bin/packages/<arch>/base/*.apk
```

Установка на роутер:

```bash
scp bin/packages/*/base/smart-routing_1.0.0-1_all.apk        bin/packages/*/base/luci-app-smart-routing_1.0.0-1_all.apk root@192.168.1.1:/tmp/

ssh root@192.168.1.1
apk add --allow-untrusted /tmp/smart-routing_1.0.0-1_all.apk
apk add --allow-untrusted /tmp/luci-app-smart-routing_1.0.0-1_all.apk
```

### Способ B — ручная установка файлов (быстро, без SDK)

```bash
cd /path/to/repo
scp -r smart-routing/files/etc/*            root@192.168.1.1:/etc/
scp -r smart-routing/files/usr/*            root@192.168.1.1:/usr/
scp -r luci-app-smart-routing/htdocs/*      root@192.168.1.1:/www/
scp -r luci-app-smart-routing/root/usr/*    root@192.168.1.1:/usr/

ssh root@192.168.1.1
chmod +x /etc/init.d/sr-policy /etc/init.d/sr-monitor \
         /usr/bin/sr-detect.sh /usr/bin/sr-probe.sh \
         /usr/bin/update-domains.sh /usr/bin/sr-sync-cron.sh \
         /usr/libexec/sr-status /usr/libexec/sr-action

/etc/init.d/sr-policy enable && /etc/init.d/sr-policy start
/etc/init.d/sr-monitor enable && /etc/init.d/sr-monitor start
```

---

## 7. Настройка (UCI)

Всё настраивается через `/etc/config/smart-routing` (или веб-интерфейс).

```
config smart-routing 'reactive'
    option enabled '1'              # включить мониторинг доступности
    option detect_interval '15'     # сек, период сканирования conntrack
    option probe_interval '1'       # мин, период проверки через резервный канал
    option probe_timeout '4'        # сек, таймаут TCP-подключения проверки
    option probe_ports '443 80'     # порты проверки доступности

config smart-routing 'domains'
    option enabled '1'              # автообновление списка доменов
    option interval '24'            # часов между обновлениями (0 = вручную)
    option url_primary 'https://raw.githubusercontent.com/itdoginfo/allow-domains/main/Russia/inside-dnsmasq-nfset.lst'
    option url_fallback 'https://cdn.jsdelivr.net/gh/itdoginfo/allow-domains@main/Russia/inside-dnsmasq-nfset.lst'
    option dns_server '1.1.1.1'     # через него резолвятся домены списка
    option min_domains '100'        # защита: не применять список меньше этого размера

config smart-routing 'storage'
    option dead4_ttl '0'            # сек жизни адреса в dead4 (0 = навсегда)
    option log_level 'info'         # debug | info | warn
```

После изменения UCI:

```sh
/etc/init.d/sr-monitor reload      # перечитает настройки и пересоберёт cron
```

---

## 8. Веб-интерфейс (LuCI)

Сервисы → **Резервная маршрутизация**.

- **Статус** (живой): состояние резервного канала + счётчики `backup4` / `probe4` / `dead4`.
- **Форма** всех параметров из §7 (сохраняется в UCI, «Save & Apply» перезапускает демон).
- **Кнопки действий**: обновить список доменов, сбросить `dead4`, сбросить `backup4`, перезапустить демон.

---

## 9. Как проверить, что работает

```sh
# статус (JSON)
/usr/libexec/sr-status
# → {"backup_up":1,"backup4":42,"probe4":15,"dead4":5}

# сеты
nft list set inet srt_mark backup4
nft list set inet srt_mark probe4
nft list set inet srt_mark dead4

# лог монитора и проверки
logread | grep -E 'sr-detect|sr-probe|sr-domains'

# процессы
ps w | grep -E 'sr-detect|sr-probe'

# cron
crontab -l | grep -E 'sr-probe|update-domains'
```

Полный цикл подтверждается так: клиент обращается к недоступному адресату → в `logread` появляется `sr-detect: candidate: <IP>` → через минуту `sr-probe: backup path OK: <IP>` (адрес в `backup4`) либо `sr-probe: unreachable: <IP>` (адрес в `dead4`).

---

## 10. Отключение / откат

### Полное отключение

```sh
/etc/init.d/sr-monitor stop
/etc/init.d/sr-monitor disable
/etc/init.d/sr-policy stop        # удалит таблицу inet srt_mark → маркировки нет, весь трафик по основному каналу
```

Удалить пакет:

```sh
apk del luci-app-smart-routing smart-routing
```

### Сбросить накопленное состояние

```sh
nft flush set inet srt_mark backup4
nft flush set inet srt_mark probe4
nft flush set inet srt_mark dead4
: > /etc/smart-routing/backup4.list
: > /etc/smart-routing/probe4.list
: > /etc/smart-routing/dead4.list
```

---

## 11. Ограничения

- **Только IPv4** (сеты `*4`). IPv6 не обрабатывается.
- **Мониторинг по TCP `SYN_SENT`.** Потери UDP не отслеживаются (опционально добавляются UDP-пробы).
- **Возможны ложные срабатывания**: медленный, но работающий адресат может кратко оказаться в `probe4`, а после успешной проверки — в `backup4`. Это цена за «проверять реальным подключением».
- **`dead4_ttl`** — истекающие адреса снова пройдут цикл мониторинга (на случай, если адресат «ожил»).
- Настройка резервного канала и `dnsmasq-full` — вне пакета (§5).

---

## 12. Структура репозитория

```
├── smart-routing/                   # основной пакет
│   ├── Makefile
│   └── files/
│       ├── etc/
│       │   ├── config/smart-routing # UCI-дефолты
│       │   └── init.d/              # sr-policy, sr-monitor
│       └── usr/
│           ├── bin/                 # sr-detect, sr-probe, update-domains, sr-sync-cron
│           └── libexec/             # sr-status, sr-action
├── luci-app-smart-routing/          # LuCI-интерфейс
│   ├── Makefile
│   ├── htdocs/luci-static/resources/view/smart-routing.js
│   └── root/usr/share/
│       ├── luci/menu.d/luci-app-smart-routing.json
│       └── rpcd/acl.d/luci-app-smart-routing.json
├── LICENSE
└── README.md
```

---

## Лицензия

[Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)](https://creativecommons.org/licenses/by-nc-sa/4.0/).

- ✅ **Можно** — копировать, распространять и дорабатывать.
- ❌ **Нельзя** — использовать в коммерческих целях.
- 📎 **Обязательно** — указывать автора (атрибуция).
- 🔁 **ShareAlike** — доработки распространяются под той же лицензией.

**Атрибуция.** При любом использовании указывайте:

```
Автор: Max — https://github.com/manpush/smart_route
Лицензия: CC BY-NC-SA 4.0 — https://creativecommons.org/licenses/by-nc-sa/4.0/
```

Полный текст — в файле [LICENSE](LICENSE).
