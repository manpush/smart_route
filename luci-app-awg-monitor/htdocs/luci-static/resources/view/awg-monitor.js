'use strict';
'require form';
'require fs';

return L.view.extend({
	render() {
		const m = new form.Map('awg-monitor', _('Умная маршрутизация'),
			_('Реактивная маршрутизация: роутер обнаруживает IP, куда трафик не проходит напрямую, проверяет их через VPN и закрепляет только подтверждённые. Уровни: suspect4 (сбой при первом обращении) → blocked4 (работает через VPN, всегда VPN) либо dead4 (недоступен, обычная сеть).'));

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

		const refresh = function() {
			return fs.exec_direct('/usr/libexec/awg-monitor-status', []).then(function(out) {
				let d = {};
				try { d = JSON.parse(out || '{}'); } catch (e) {}
				const el = document.getElementById('awgm-status');
				if (!el) return;
				el.innerHTML =
					E('div', {}, _('VPN (awg1): ') + (d.awg_up ? _('включён') : _('выключен'))).outerHTML +
					E('div', {}, _('blocked4 (уровень 2, через VPN): ') + d.blocked4).outerHTML +
					E('div', {}, _('suspect4 (уровень 1, подозрительные): ') + d.suspect4).outerHTML +
					E('div', {}, _('dead4 (уровень 3, недоступные): ') + d.dead4).outerHTML;
			});
		};

		const act = function(cmd) {
			return fs.exec_direct('/usr/libexec/awg-monitor-action', [cmd]).then(refresh);
		};

		const status = E('div', { class: 'cbi-section' }, [
			E('h3', _('Статус')),
			E('div', { class: 'cbi-section-node', id: 'awgm-status' }, _('Загрузка…'))
		]);
		refresh();

		const actions = E('div', { class: 'cbi-section' }, [
			E('h3', _('Действия')),
			E('div', { class: 'cbi-section-node' }, [
				E('button', { class: 'btn cbi-button', click: function() { act('update-antizapret'); } }, _('Обновить список сейчас')),
				' ',
				E('button', { class: 'btn cbi-button', click: function() { act('reset-dead'); } }, _('Сбросить dead4')),
				' ',
				E('button', { class: 'btn cbi-button', click: function() { act('reset-blocked'); } }, _('Сбросить blocked4')),
				' ',
				E('button', { class: 'btn cbi-button', click: function() { act('restart'); } }, _('Перезапустить демон'))
			])
		]);

		return E([], [status, m.render(), actions]);
	}
});
