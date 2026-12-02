'use strict';
'require form';
'require fs';

return L.view.extend({
	async render() {
		const m = new form.Map('awg-monitor', _('Умная маршрутизация'),
			_('Реактивная маршрутизация + фиксированные маршруты клиентов.'));

		let s, o;

		s = m.section(form.NamedSection, 'reactive', 'awg-monitor', _('Реактивный слой'));
		o = s.option(form.Flag, 'enabled', _('Включить'), _('Детекция сбоев и проверка через VPN'));
		o.default = '1';
		o = s.option(form.Value, 'detect_interval', _('Интервал детекции (сек)'), _('Как часто сканировать conntrack на «не долетевшие» соединения'));
		o.datatype = 'uinteger';
		o.placeholder = '15';
		o = s.option(form.Value, 'probe_interval', _('Интервал пробы (мин)'), _('Как часто проверять подозрительные IP через VPN'));
		o.datatype = 'uinteger';
		o.placeholder = '1';
		o = s.option(form.Value, 'probe_timeout', _('Таймаут пробы (сек)'), _('Таймаут TCP-подключения при проверке через VPN'));
		o.datatype = 'uinteger';
		o.placeholder = '4';
		o = s.option(form.Value, 'probe_ports', _('Порты пробы'), _('Порты для проверки доступности, через пробел'));
		o.placeholder = '443 80';

		s = m.section(form.NamedSection, 'antizapret', 'awg-monitor', _('Antizapret (проактивный список)'));
		o = s.option(form.Flag, 'enabled', _('Автообновление'), _('Периодически скачивать свежий список заблокированных доменов'));
		o.default = '1';
		o = s.option(form.Value, 'interval', _('Интервал (часов)'), _('0 = только вручную'));
		o.datatype = 'uinteger';
		o.placeholder = '24';
		o = s.option(form.Value, 'url_primary', _('Основной источник'));
		o = s.option(form.Value, 'url_fallback', _('Запасной источник'));
		o = s.option(form.Value, 'dns_server', _('DNS для заблокированных'), _('Через него резолвятся домены из списка'));
		o.datatype = 'ipaddr';
		o.placeholder = '1.1.1.1';
		o = s.option(form.Value, 'min_domains', _('Мин. доменов'), _('Защита от обнуления: не применять список меньше этого размера'));
		o.datatype = 'uinteger';
		o.placeholder = '100';

		s = m.section(form.NamedSection, 'storage', 'awg-monitor', _('Хранилище'));
		o = s.option(form.Value, 'dead4_ttl', _('TTL dead4 (сек)'), _('Срок жизни IP в dead4, 0 = навсегда'));
		o.datatype = 'uinteger';
		o.placeholder = '0';
		o = s.option(form.ListValue, 'log_level', _('Уровень лога'));
		o.value('info', _('Info'));
		o.value('debug', _('Debug'));
		o.value('warn', _('Warning'));

		let data = { blocked4: [], suspect4: [], dead4: [], clients: [], vpn_ifaces: [], vpn_iface: '', ptr: {} };

		const act = function() {
			const args = Array.prototype.slice.call(arguments);
			return fs.exec_direct('/usr/libexec/awg-monitor-action', args).then(refresh);
		};

		const refresh = function() {
			return fs.exec_direct('/usr/libexec/awg-monitor-status', []).then(function(out) {
				try { data = JSON.parse(out || '{}'); } catch (e) { data = {}; }
				renderStatus();
				renderLists();
				renderClients();
			});
		};

		function renderStatus() {
			const el = document.getElementById('awgm-status');
			if (!el) return;
			el.innerHTML = '';
			const sel = E('select', { class: 'cbi-input-select', id: 'awgm-vpn-select' });
			(data.vpn_ifaces || []).forEach(function(iface) {
				sel.appendChild(E('option', { value: iface, selected: iface === data.vpn_iface }, iface));
			});
			sel.addEventListener('change', function() { act('set-vpn', sel.value); });
			el.appendChild(E('div', { class: 'awgm-status-row' }, [
				_('VPN-интерфейс: '),
				sel,
				' ',
				E('span', { class: 'awgm-status-badge' }, data.awg_up ? _('включён') : _('выключен'))
			]));
		}

		const LIST_TITLES = {
			blocked4: _('blocked4 — подтверждённые, всегда через VPN'),
			suspect4: _('suspect4 — подозрительные (проверяются)'),
			dead4: _('dead4 — недоступные (обычная сеть)')
		};

		function makeListSection(setKey) {
			return E('div', { class: 'cbi-section' }, [
				E('h3', LIST_TITLES[setKey]),
				E('span', { id: 'awgm-' + setKey + '-count' }, ''),
				E('div', {}, [
					E('input', { type: 'text', class: 'cbi-input-text', id: 'awgm-' + setKey + '-add',
						placeholder: _('IP, напр. 1.2.3.4') }),
					' ',
					E('button', { class: 'btn cbi-button', click: function() {
						const inp = document.getElementById('awgm-' + setKey + '-add');
						const ip = inp.value.trim();
						if (ip) act('add-element', setKey, ip).then(function() { inp.value = ''; });
					} }, _('Добавить')),
					' ',
					E('button', { class: 'btn cbi-button cbi-button-reset', click: function() { act('flush-set', setKey); } }, _('Удалить все'))
				]),
				E('div', { id: 'awgm-' + setKey + '-list', class: 'awgm-ip-scroll' })
			]);
		}

		function renderLists() {
			['blocked4', 'suspect4', 'dead4'].forEach(function(setKey) {
				const ips = data[setKey] || [];
				const c = document.getElementById('awgm-' + setKey + '-count');
				const list = document.getElementById('awgm-' + setKey + '-list');
				if (!list) return;
				if (c) c.textContent = ' (' + ips.length + ')';
				list.innerHTML = '';
				ips.forEach(function(ip) {
					const dns = (data.ptr && data.ptr[ip] && data.ptr[ip] !== '-') ? ' — ' + data.ptr[ip] : '';
					list.appendChild(E('div', { class: 'awgm-ip' }, [
						E('button', { class: 'btn cbi-button awgm-ip-del',
							click: function() { act('del-element', setKey, ip); } }, '×'),
						E('span', {}, ip + dns)
					]));
				});
			});
		}

		function renderClients() {
			const el = document.getElementById('awgm-clients');
			if (!el) return;
			el.innerHTML = '';
			const t = E('table', { class: 'table cbi-section-table' });
			t.appendChild(E('tr', { class: 'tr' }, [
				E('th', { class: 'th' }, _('Клиент')),
				E('th', { class: 'th' }, _('IP')),
				E('th', { class: 'th' }, _('MAC')),
				E('th', { class: 'th' }, _('Маршрут'))
			]));
			(data.clients || []).forEach(function(c) {
				const sel = E('select', { class: 'cbi-input-select' }, [
					E('option', { value: 'auto', selected: c.policy === 'auto' }, _('авто')),
					E('option', { value: 'vpn', selected: c.policy === 'vpn' }, _('в обход основной сети')),
					E('option', { value: 'direct', selected: c.policy === 'direct' }, _('по основной сети'))
				]);
				sel.addEventListener('change', function() { act('set-client', c.name, c.ip, sel.value); });
				t.appendChild(E('tr', { class: 'tr' }, [
					E('td', { class: 'td' }, c.name),
					E('td', { class: 'td' }, c.ip),
					E('td', { class: 'td' }, c.mac),
					E('td', { class: 'td' }, sel)
				]));
			});
			el.appendChild(t);
		}

		const status = E('div', { class: 'cbi-section' }, [
			E('h3', _('Статус')),
			E('div', { class: 'cbi-section-node', id: 'awgm-status' }, _('Загрузка…'))
		]);

		const lists = E('div', {}, [
			makeListSection('blocked4'),
			makeListSection('suspect4'),
			makeListSection('dead4')
		]);

		const clients = E('div', { class: 'cbi-section' }, [
			E('h3', _('Клиенты: фиксированный маршрут')),
			E('div', {}, _('«в обход основной сети» = всегда VPN; «по основной сети» = всегда напрямую; «авто» = умная маршрутизация. Применяется сразу.')),
			E('div', { id: 'awgm-clients' })
		]);

		const actions = E('div', { class: 'cbi-section' }, [
			E('h3', _('Действия')),
			E('div', { class: 'cbi-section-node' }, [
				E('button', { class: 'btn cbi-button', click: function() { act('update-antizapret'); } }, _('Обновить список сейчас')),
				' ',
				E('button', { class: 'btn cbi-button', click: function() { act('client-sync'); } }, _('Применить политики клиентов')),
				' ',
				E('button', { class: 'btn cbi-button', click: function() { act('restart'); } }, _('Перезапустить демон'))
			])
		]);

		const style = E('style', {},
			'.awgm-ip-scroll{max-height:320px;overflow-y:auto;border:1px solid #ccc;padding:4px;margin-top:4px}' +
			'.awgm-ip{display:flex;align-items:center;gap:6px;padding:2px 0}' +
			'.awgm-ip-del{padding:0 6px;line-height:1;flex:0 0 auto}' +
			'.awgm-status-row{display:flex;align-items:center;gap:6px}');

		const mapEl = await m.render();

		refresh();
		return E([], [status, mapEl, lists, clients, actions, style]);
	}
});
