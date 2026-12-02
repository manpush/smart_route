# awg-monitor — отказоустойчивая маршрутизация для OpenWrt

Инженерное решение для повышения отказоустойчивости сети: роутер отслеживает, до каких адресатов трафик **не доходит по основному каналу**, проверяет их через **VPN-туннель** и закрепляет за ним только те адресаты, до которых VPN-туннель действительно доставляет трафик.

Состоит из двух пакетов:

| Пакет | Что делает |
|---|---|
| `awg-monitor` | Демон мониторинга доступности + проверка через VPN-туннель + проактивный список доменов + UCI-конфиг |
| `luci-app-awg-monitor` | Веб-интерфейс «Сервисы → Умная маршрутизация» |

---

## 1. Зачем это нужно

Одиночный канал связи — единственная точка отказа. Если основной канал (WAN) перестаёт доставлять пакеты до части адресатов (потери на магистрали, аварии на апстриме, нестабильные маршруты), трафик к ним просто теряется. Администратор узнаёт об этом по жалобам «не открывается».

Тривиальное решение «пустить весь трафик через VPN-туннель» неэффективно по двум причинам:

1. **Резервный канал обычно медленнее и дороже.** Гнать через него весь трафик — расточительно, когда большая часть адресатов и так доступна по основному каналу.
2. **Не все адресаты достижимы через VPN-туннель.** Если маршрутизировать в VPN-туннель всё, что недоступно напрямую, туда попадут и просто неработающие ресурсы, которые и через VPN-туннель не ответят. Резервный канал засоряется бессмысленным трафиком.

Этот пакет решает обе задачи: VPN-туннель используется **выборочно** — только для тех адресатов, к которым основной канал не доставляет, и **только после подтверждения**, что VPN-туннель их реально достигает.

Дополнительно поддерживается проактивный список доменов: администратор задаёт домены, чья маршрутизация через VPN-туннель важна для стабильности сервисов. Список обновляется автоматически.

---

## 2. Как это работает

### Три уровня хранения адресов

Реализованы как три nftables-сета в таблице `inet awg_mark`:

| Сет | Уровень | Смысл | Маршрут |
|---|---|---|---|
| `suspect4` | 1 | Адресат не ответил по основному каналу (кандидат) | временно через VPN-туннель, до проверки |
| `blocked4` | 2 | Подтверждено: VPN-туннель доставляет | **всегда через VPN-туннель** |
| `dead4` | 3 | Недоступен по обоим каналам | основной канал (резервный не забиваем) |

Правило маркировки (`/etc/init.d/awg-policy`):

```
ip daddr @blocked4  → meta mark 0x1   (prerouting + output)
ip daddr @suspect4   → meta mark 0x1
```

Пакеты с `fwmark 0x1` маршрутизируются по таблице 100, где лежит default-маршрут через VPN-туннель (настраивается при поднятии VPN-туннеля, см. §5).

### Цикл переключения на VPN-маршрут

```
клиент → адресат (SYN ушёл, ответ не пришёл)
        ↓
монитор (awg-detect.sh): poll conntrack, ловит SYN_SENT [UNREPLIED]
        → адрес попадает в suspect4
        ↓
проверка (awg-probe.sh): каждые N минут TCP-подключается к адресу через VPN-туннель
        ├─ успех  → blocked4 (VPN-маршрут)
        └─ провал → dead4  (основной канал, резервный не забиваем)
```

### Компоненты

| Файл | Роль |
|---|---|
| `/usr/bin/awg-detect.sh` | Монитор доступности. Раз в `detect_interval` сек читает `conntrack -L`, ищет TCP-соединения в состоянии `SYN_SENT [UNREPLIED]` (пакет ушёл, ответ не пришёл — признак потери на пути), добавляет публичные адреса в `suspect4`. |
| `/usr/bin/awg-probe.sh` | Проверка VPN-туннеля. Раз в `probe_interval` мин берёт батч (20 адресов) из `suspect4` и проверяет каждый через `curl --connect-timeout` (TCP-подключение). Работает только когда VPN-туннель поднят (`default` в table 100). Успех → `blocked4`, провал → `dead4`. |
| `/usr/bin/update-antizapret.sh` | Автообновление проактивного списка доменов. Качает список, генерирует конфиг для `dnsmasq` с `nftset`-директивой — при резолве таких доменов их адреса сразу попадают в `blocked4`. |
| `/usr/bin/awg-monitor-sync-cron.sh` | Пересобирает cron-записи проверки и обновления списка из UCI. |
| `/usr/libexec/awg-monitor-status` | Отдаёт JSON-статус (`backup_up`, размеры сетов) для LuCI. |
| `/usr/libexec/awg-monitor-action` | Обработчик действий LuCI (обновить список, сбросить сеты, перезапуск). |
| `/etc/init.d/awg-policy` | Создаёт таблицу `inet awg_mark`, сеты, правила mark и восстанавливает их из `.list`-файлов при старте. |
| `/etc/init.d/awg-monitor` | procd-демон монитора (respawn). |
| `/etc/config/awg-monitor` | UCI-конфигурация. |

### Персистентность

Адреса из сетов дублируются в файлы `/etc/awg-monitor/{blocked4,suspect4,dead4}.list` и восстанавливаются при загрузке роутера. `dead4.list` хранит пары `IP <unix-ts>` (для TTL), `blocked4.list`/`suspect4.list` — просто IP.

---

## 3. Особенности поведения

- **Первая попытка теряется.** Адресат, до которого трафик не доходит, при первом обращении даёт таймаут (только так он появляется в conntrack). Дальше адрес уже в сете → повторная попытка идёт через VPN-туннель. Это осознанный компромисс: «большая часть сети работает по основному каналу, а ретрай догонит».
- **Проверка активная.** Роутер сам открывает TCP-соединение к кандидату через VPN-туннель (`curl`), а не ждёт ретрая клиента. Решение «VPN-туннель доставляет или нет» принимается самим роутером.
- **Только подтверждённый маршрут закрепляется.** Ни один адрес не попадёт в постоянный VPN-маршрут, пока проверка не подтвердила доставку через VPN-туннель.
- **`suspect4` ограничен 500 адресами** (защита от неограниченного роста, пока VPN-туннель выключен и проверять нечем).

---

## 4. Требования

- OpenWrt (проверено на **25.12.5**, ядро 6.12, arm64 — NanoPi R4S). Должно работать на 22.03+.
- Настроенный VPN-туннель с таблицей маршрутизации **100** и default-маршрутом через него (§5).
- Зависимости (ставятся автоматически): `curl`, `conntrack`, `nftables`.
- Для проактивного списка доменов: **`dnsmasq-full`** (с поддержкой `nftset`). Реактивный слой работает и без него.
- Для веб-интерфейса: **LuCI** (`luci-base`).

---

## 5. Предварительная настройка VPN-туннеля (вне пакета)

Пакет не настраивает сам VPN-туннель — он только **помечает** пакеты (`mark 0x1`) на основе сетов. Маршрутизацию метки настраивает VPN-туннель. Ожидается:

```sh
# правило: пакеты с fwmark 0x1 → таблица 100
ip rule add fwmark 0x1 lookup 100

# таблица 100: default через VPN-туннель (например wg0)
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

Важно: `route_allowed_ips 0` (или ручное `ip rule`/`ip route`) — чтобы VPN-туннель не перехватывал весь трафик по default-маршруту, а только трафик с меткой `0x1`.

---

## 6. Установка

### Способ A — собрать из OpenWrt SDK (правильный, даёт .apk)

```bash
# 1. Скачать SDK под архитектуру роутера (R4S = aarch64_cortex-a53)
#    с https://downloads.openwrt.org/ (targets → rockchip/armv8)
tar -xf openwrt-sdk-*.tar.xz
cd openwrt-sdk-*/

# 2. Скопировать пакеты
mkdir -p package/awg-monitor package/luci-app-awg-monitor
cp -r /path/to/repo/awg-monitor/*          package/awg-monitor/
cp -r /path/to/repo/luci-app-awg-monitor/* package/luci-app-awg-monitor/

# 3. Собрать
make package/awg-monitor/compile V=s
make package/luci-app-awg-monitor/compile V=s

# 4. Результат: bin/packages/<arch>/base/*.apk
```

Установка на роутер:

```bash
scp bin/packages/*/base/awg-monitor_1.0.0-1_all.apk        bin/packages/*/base/luci-app-awg-monitor_1.0.0-1_all.apk root@192.168.1.1:/tmp/

ssh root@192.168.1.1
apk add --allow-untrusted /tmp/awg-monitor_1.0.0-1_all.apk
apk add --allow-untrusted /tmp/luci-app-awg-monitor_1.0.0-1_all.apk
```

### Способ B — ручная установка файлов (быстро, без SDK)

```bash
cd /path/to/repo
scp -r awg-monitor/files/etc/*            root@192.168.1.1:/etc/
scp -r awg-monitor/files/usr/*            root@192.168.1.1:/usr/
scp -r luci-app-awg-monitor/htdocs/*      root@192.168.1.1:/www/
scp -r luci-app-awg-monitor/root/usr/*    root@192.168.1.1:/usr/

ssh root@192.168.1.1
chmod +x /etc/init.d/awg-policy /etc/init.d/awg-monitor \
         /usr/bin/awg-detect.sh /usr/bin/awg-probe.sh \
         /usr/bin/update-antizapret.sh /usr/bin/awg-monitor-sync-cron.sh \
         /usr/libexec/awg-monitor-status /usr/libexec/awg-monitor-action

/etc/init.d/awg-policy enable && /etc/init.d/awg-policy start
/etc/init.d/awg-monitor enable && /etc/init.d/awg-monitor start
```

---

## 7. Настройка (UCI)

Всё настраивается через `/etc/config/awg-monitor` (или веб-интерфейс).

```
config awg-monitor 'reactive'
    option enabled '1'              # включить мониторинг доступности
    option detect_interval '15'     # сек, период сканирования conntrack
    option probe_interval '1'       # мин, период проверки через VPN-туннель
    option probe_timeout '4'        # сек, таймаут TCP-подключения проверки
    option probe_ports '443 80'     # порты проверки доступности

config awg-monitor 'antizapret'
    option enabled '1'              # автообновление списка доменов
    option interval '24'            # часов между обновлениями (0 = вручную)
    option url_primary 'https://raw.githubusercontent.com/itdoginfo/allow-domains/main/Russia/inside-dnsmasq-nfset.lst'
    option url_fallback 'https://cdn.jsdelivr.net/gh/itdoginfo/allow-domains@main/Russia/inside-dnsmasq-nfset.lst'
    option dns_server '1.1.1.1'     # через него резолвятся домены списка
    option min_domains '100'        # защита: не применять список меньше этого размера

config awg-monitor 'storage'
    option dead4_ttl '0'            # сек жизни адреса в dead4 (0 = навсегда)
    option log_level 'info'         # debug | info | warn
```

После изменения UCI:

```sh
/etc/init.d/awg-monitor reload      # перечитает настройки и пересоберёт cron
```

---

## 8. Веб-интерфейс (LuCI)

Сервисы → **Умная маршрутизация**.

- **Статус** (живой): выпадающий список выбора VPN-интерфейса (через какой туннель гнать меченый трафик) + индикатор «включён/выключен».
- **Списки** (живые, скроллируемые): `blocked4` / `suspect4` / `dead4` — каждый IP строкой с кнопкой `×` и DNS-именем (PTR), поле «добавить IP» + кнопка «Удалить все».
- **Клиенты**: таблица статических хостов с выбором маршрута (авто / в обход основной сети / по основной сети).
- **Форма** всех параметров из §7 (сохраняется в UCI, «Save & Apply» перезапускает демон).
- **Кнопки действий**: обновить список доменов, применить политики клиентов, перезапустить демон.

---

## 9. Как проверить, что работает

```sh
# статус (JSON)
/usr/libexec/awg-monitor-status
# → {"backup_up":1,"blocked4":42,"suspect4":15,"dead4":5}

# сеты
nft list set inet awg_mark blocked4
nft list set inet awg_mark suspect4
nft list set inet awg_mark dead4

# лог монитора и проверки
logread | grep -E 'awg-detect|awg-probe|sr-domains'

# процессы
ps w | grep -E 'awg-detect|awg-probe'

# cron
crontab -l | grep -E 'awg-probe|update-antizapret'
```

Полный цикл подтверждается так: клиент обращается к недоступному адресату → в `logread` появляется `awg-detect: candidate: <IP>` → через минуту `awg-probe: backup path OK: <IP>` (адрес в `blocked4`) либо `awg-probe: unreachable: <IP>` (адрес в `dead4`).

---

## 10. Отключение / откат

### Полное отключение

```sh
/etc/init.d/awg-monitor stop
/etc/init.d/awg-monitor disable
/etc/init.d/awg-policy stop        # удалит таблицу inet awg_mark → маркировки нет, весь трафик по основному каналу
```

Удалить пакет:

```sh
apk del luci-app-awg-monitor awg-monitor
```

### Сбросить накопленное состояние

```sh
nft flush set inet awg_mark blocked4
nft flush set inet awg_mark suspect4
nft flush set inet awg_mark dead4
: > /etc/awg-monitor/blocked4.list
: > /etc/awg-monitor/suspect4.list
: > /etc/awg-monitor/dead4.list
```

---

## 11. Ограничения

- **Только IPv4** (сеты `*4`). IPv6 не обрабатывается.
- **Мониторинг по TCP `SYN_SENT`.** Потери UDP не отслеживаются (опционально добавляются UDP-пробы).
- **Возможны ложные срабатывания**: медленный, но работающий адресат может кратко оказаться в `suspect4`, а после успешной проверки — в `blocked4`. Это цена за «проверять реальным подключением».
- **`dead4_ttl`** — истекающие адреса снова пройдут цикл мониторинга (на случай, если адресат «ожил»).
- Настройка VPN-туннеля и `dnsmasq-full` — вне пакета (§5).

---

## 12. Структура репозитория

```
├── awg-monitor/                   # основной пакет
│   ├── Makefile
│   └── files/
│       ├── etc/
│       │   ├── config/awg-monitor # UCI-дефолты
│       │   └── init.d/              # awg-policy, awg-monitor
│       └── usr/
│           ├── bin/                 # awg-detect, awg-probe, update-antizapret, awg-monitor-sync-cron
│           └── libexec/             # awg-monitor-status, awg-monitor-action
├── luci-app-awg-monitor/          # LuCI-интерфейс
│   ├── Makefile
│   ├── htdocs/luci-static/resources/view/awg-monitor.js
│   └── root/usr/share/
│       ├── luci/menu.d/luci-app-awg-monitor.json
│       └── rpcd/acl.d/luci-app-awg-monitor.json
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


---

## 13. Редактирование списков и фиксированные маршруты клиентов (v1.1)

### Списки «на лету»

`/usr/libexec/awg-monitor-status` отдаёт полные массивы IP (не только счётчики):
`blocked4`, `suspect4`, `dead4` и массив `clients`. На странице LuCI блок «Списки»
показывает каждый сет с IP и кнопкой `×`, плюс поле «добавить IP».

`/usr/libexec/awg-monitor-action` новые глаголы:

```sh
awg-monitor-action add-element <set> <ip>   # blocked4|suspect4|dead4
awg-monitor-action del-element <set> <ip>
```

- IP валидируется (строго IPv4, ровно 4 октета 0–255).
- Из `blocked4` нельзя удалить DNS-резолверы `1.1.1.1`/`1.0.0.1` (иначе сломается
  маршрутизация DNS через туннель).
- Правка применяется атомарно: nft-сет + `.list`-файл персистентности.

### Фиксированные маршруты клиентов

Для каждого статического DHCP-хоста (`config host` с `option ip`) на странице
«Клиенты: фиксированный маршрут» выбирается политика:

| Политика | UCI значение | Поведение |
|---|---|---|
| авто | (нет секции) | умная маршрутизация (по dst) |
| в обход основной сети | `vpn` | весь публичный трафик клиента всегда через VPN (`mark 0x1`) |
| по основной сети | `direct` | весь трафик клиента всегда напрямую (не метится) |

Хранение — `config client` в `/etc/config/awg-monitor`:

```
config client 'max_laptop'
	option name 'max-laptop'
	option ip '192.168.1.145'
	option policy 'vpn'
```

Синхронизация UCI → nft — `/usr/bin/awg-client-sync.sh` (сеты `vpn_clients4`,
`direct_clients4`; вызывается из `awg-policy start`, `awg-monitor reload_service`
и `awg-monitor-action set-client`). Source-правила в `awg_mark prerouting` стоят
до dst-правил; `vpn_clients4` метит только публичные адресаты (исключены
`10/8`, `172.16/12`, `192.168/16`), чтобы не увести LAN-трафик в туннель.

## 14. UX-доработки и выбор VPN-интерфейса (v1.2)

### Скроллируемые списки и «Удалить все»

Списки IP рендерятся скролл-блоком (`.awgm-ip-scroll`, `max-height:320px`), а не
чипами. Рядом с «Добавить» — кнопка **«Удалить все»** → глагол `flush-set <set>`:

```sh
awg-monitor-action flush-set <set>   # blocked4|suspect4|dead4
```

`flush-set blocked4` после очистки возвращает DNS-резолверы `1.1.1.1`/`1.0.0.1`.
Старые кнопки «Сбросить dead4/blocked4» из блока «Действия» убраны.

### DNS-имя рядом с IP

`/usr/bin/awg-resolve-ptr.sh` резолвит PTR всех IP из трёх сетов в кэш
`/etc/awg-monitor/ptr-cache` (формат `IP hostname`, `-` если PTR нет). Запускается
крон-строкой `*/30 * * * * /usr/bin/awg-resolve-ptr.sh` (раз в 30 минут, не на
каждый адрес). `awg-monitor-status` отдаёт кэш как объект `ptr`; LuCI подставляет
имя в строку IP.

### Выбор VPN-интерфейса

В статусе вместо строки «VPN (awg1): …» — `<select>` туннельных интерфейсов
(`proto amneziawg|wireguard`). Текущее значение хранится в `network.awgroute.interface`
(маршрут `default` таблицы 100). Смена → глагол:

```sh
awg-monitor-action set-vpn <iface>   # uci set network.awgroute.interface + network reload
```

Важно: у выбранного интерфейса должна быть своя firewall-зона (masquerade) — для
нового туннеля её нужно настроить отдельно (как у `awg1`).
