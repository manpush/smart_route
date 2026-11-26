'use strict';
'require form';
'require fs';

return L.view.extend({
	render() {
		const m = new form.Map('smart-routing', _('Резервная маршрутизация'),
			_('Отказоустойчивая маршрутизация: роутер отслеживает адреса, до которых трафик не доходит по основному каналу, проверяет их через резервный канал и закрепляет только подтверждённые. Уровни: probe4 (кандидат на проверку) → backup4 (резервный канал) либо dead4 (недоступен по обоим каналам).'));

		let s, o;

		s = m.section(form.NamedSection, 'reactive', 'smart-routing', _('Реактивный слой'));
		o = s.option(form.Flag, 'enabled', _('Включить'), _('Мониторинг доступности и проверка через резервный канал'));
		o.default = '1';
		o = s.option(form.Value, 'detect_interval', _('Интервал мониторинга (сек)'), _('Как часто сканировать conntrack на соединения без ответа'));
		o.datatype = 'uinteger';
		o.placeholder = '15';
		o = s.option(form.Value, 'probe_interval', _('Интервал проверки (мин)'), _('Как часто проверять кандидатов через резервный канал'));
		o.datatype = 'uinteger';
		o.placeholder = '1';
		o = s.option(form.Value, 'probe_timeout', _('Таймаут проверки (сек)'), _('Таймаут TCP-подключения при проверке через резервный канал'));
		o.datatype = 'uinteger';
		o.placeholder = '4';
		o = s.option(form.Value, 'probe_ports', _('Порты проверки'), _('Порты для проверки доступности, через пробел'));
		o.placeholder = '443 80';

		s = m.section(form.NamedSection, 'domains', 'smart-routing', _('Проактивный список доменов'));
		o = s.option(form.Flag, 'enabled', _('Автообновление'), _('Периодически скачивать свежий список доменов'));
		o.default = '1';
		o = s.option(form.Value, 'interval', _('Интервал (часов)'), _('0 = только вручную'));
		o.datatype = 'uinteger';
		o.placeholder = '24';
		o = s.option(form.Value, 'url_primary', _('Основной источник'));
		o = s.option(form.Value, 'url_fallback', _('Запасной источник'));
		o = s.option(form.Value, 'dns_server', _('DNS для доменов списка'), _('Через него резолвятся домены из списка'));
		o.datatype = 'ipaddr';
		o.placeholder = '1.1.1.1';
		o = s.option(form.Value, 'min_domains', _('Мин. доменов'), _('Защита от обнуления: не применять список меньше этого размера'));
		o.datatype = 'uinteger';
		o.placeholder = '100';

		s = m.section(form.NamedSection, 'storage', 'smart-routing', _('Хранилище'));
		o = s.option(form.Value, 'dead4_ttl', _('TTL dead4 (сек)'), _('Срок жизни адреса в dead4, 0 = навсегда'));
		o.datatype = 'uinteger';
		o.placeholder = '0';
		o = s.option(form.ListValue, 'log_level', _('Уровень лога'));
		o.value('info', _('Info'));
		o.value('debug', _('Debug'));
		o.value('warn', _('Warning'));

		const refresh = function() {
			return fs.exec_direct('/usr/libexec/sr-status', []).then(function(out) {
				let d = {};
				try { d = JSON.parse(out || '{}'); } catch (e) {}
				const el = document.getElementById('srt-status');
				if (!el) return;
				el.innerHTML =
					E('div', {}, _('Резервный канал: ') + (d.backup_up ? _('доступен') : _('недоступен'))).outerHTML +
					E('div', {}, _('backup4 (резервный канал): ') + d.backup4).outerHTML +
					E('div', {}, _('probe4 (кандидаты): ') + d.probe4).outerHTML +
					E('div', {}, _('dead4 (недоступны): ') + d.dead4).outerHTML;
			});
		};

		const act = function(cmd) {
			return fs.exec_direct('/usr/libexec/sr-action', [cmd]).then(refresh);
		};

		const status = E('div', { class: 'cbi-section' }, [
			E('h3', _('Статус')),
			E('div', { class: 'cbi-section-node', id: 'srt-status' }, _('Загрузка…'))
		]);
		refresh();

		const actions = E('div', { class: 'cbi-section' }, [
			E('h3', _('Действия')),
			E('div', { class: 'cbi-section-node' }, [
				E('button', { class: 'btn cbi-button', click: function() { act('update-domains'); } }, _('Обновить список доменов')),
				' ',
				E('button', { class: 'btn cbi-button', click: function() { act('reset-dead'); } }, _('Сбросить dead4')),
				' ',
				E('button', { class: 'btn cbi-button', click: function() { act('reset-backup'); } }, _('Сбросить backup4')),
				' ',
				E('button', { class: 'btn cbi-button', click: function() { act('restart'); } }, _('Перезапустить демон'))
			])
		]);

		return E([], [status, m.render(), actions]);
	}
});
