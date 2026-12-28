extends RefCounted

const ITEMS := {
	"betonvorot_plumb": "Спиральный отвес Демида",
	"bath_smokes": "Пачка сигарет Толика",
	"bp_stamp":"Чертёж · Казённая печать","bp_file":"Чертёж · Особый отдел",
	"bp_hammer":"Чертёж · Марка У","bp_impact":"Чертёж · Пробойник",
	"bp_guard":"Чертёж · Марка З","bp_rest":"Чертёж · Упор Толика",
	"bp_coil":"Чертёж · Катушка Петровича","bp_winch":"Чертёж · Шахтный отвод",
	"bp_special":"Чертёж · Спецотдел","bp_lab":"Чертёж · Опытный образец",
	"light_bulb": "Лампочка",
	"lime_sac": "Известковый мешочек Бетоноеда",
	"lift_cable": "Катушка стального троса лифта",
	"archive_sun": "Банка Солнечного света (0,5 л)",
	"archive_books": "Книги старого мира",
	"archive_parcel": "Квотный груз ЖЭК-0",
	"valve": "Запасной клапан",
	"filter_cloth": "Фильтрующая кассета",
	"reagent": "Ампула реагента",
	"sealed_report": "Опечатанный журнал",
	"memory_box": "Коробка личных вещей",
	"relay": "Релейный блок",
}

# Duration is measured in manual cycles; once means never repeat during this run.
const EVENTS: Dictionary = {
	"leaking_pipes": {
		"title": "Трубы стучат изнутри", "category": "Авария", "description": "В жилом крыле падает давление. Если ничего не предпринять, бытовые помещения останутся без воды.",
		"duration": 3, "system": "pipes", "start_damage": 12.0, "daily_damage": 8.0, "expiry_damage": 20.0, "item": "valve",
		"choices": [
			{"id": "replace", "label": "Установить запасной клапан", "item": "valve", "repair": 55.0, "trust": 4},
			{"id": "patch", "label": "Временный ремонт: 3 детали", "cost": {"parts": 3}, "repair": 35.0, "trust": 1},
		],
	},
	"ventilation": {
		"title": "Сладкий запах из решётки", "category": "Авария", "description": "Из вентиляции потянуло странным запахом. Жильцы боятся пользоваться грибницей.",
		"duration": 3, "system": "ventilation", "start_damage": 15.0, "daily_damage": 7.0, "expiry_damage": 18.0, "item": "filter_cloth",
		"choices": [
			{"id": "replace", "label": "Заменить фильтрующую кассету", "item": "filter_cloth", "repair": 55.0, "trust": 4},
			{"id": "flush", "label": "Очистить: 2 детали, 1 химия", "cost": {"parts": 2, "meds": 1}, "repair": 35.0, "trust": 2},
		],
	},
	"power_fault": {
		"title": "Свет моргает в жилых комнатах", "category": "Авария", "description": "Щитовая перегревается. Дежурный предлагает снять часть нагрузки или найти реле.",
		"duration": 2, "system": "power", "start_damage": 15.0, "daily_damage": 8.0, "expiry_damage": 20.0, "item": "relay",
		"choices": [
			{"id": "relay", "label": "Поставить релейный блок", "item": "relay", "repair": 50.0, "trust": 4},
			{"id": "service", "label": "Аварийное обслуживание: 2 детали", "cost": {"parts": 2}, "repair": 30.0, "trust": 1},
		],
	},
	"shared_meal": {
		"title": "Вечер у общего стола", "category": "Инициатива", "description": "Жилец предлагает устроить общую трапезу. Людям нужно хотя бы ненадолго почувствовать себя дома.",
		"duration": 1,
		"choices": [
			{"id": "eat", "label": "Выделить 2 пайка", "cost": {"food": 2}, "group_sanity": 6, "trust": 5, "bond": 2},
			{"id": "decline", "label": "Сохранить запас", "trust": -1},
		],
	},
	"medical_request": {
		"title": "Просьба о лекарстве", "category": "Личное дело", "description": "Жилец плохо себя чувствует после недавнего цикла. Ампула из утиля может помочь; можно потратить и обычную химию.",
		"duration": 2, "item": "reagent", "expiry_sanity": -7,
		"choices": [
			{"id": "reagent", "label": "Передать ампулу", "item": "reagent", "actor_sanity": 14, "actor_contamination": -20, "trust": 5},
			{"id": "meds", "label": "Выделить 2 химии", "cost": {"meds": 2}, "actor_sanity": 8, "actor_contamination": -10, "trust": 2},
			{"id": "deny", "label": "Отказать", "actor_sanity": -6, "trust": -3},
		],
	},
	"missing_box": {
		"title": "Пропали личные вещи", "category": "Личное дело", "description": "Жилец просит вернуть коробку вещей из прежней квартиры. Для него это последнее напоминание о прежней жизни.",
		"duration": 4, "once": true, "item": "memory_box", "expiry_sanity": -8,
		"choices": [
			{"id": "return", "label": "Вернуть коробку", "item": "memory_box", "actor_sanity": 18, "trust": 7, "bond": 3},
			{"id": "support", "label": "Заменить утраченное: 2 детали, 1 паёк", "cost": {"parts": 2, "food": 1}, "actor_sanity": 6, "trust": 2},
		],
	},
	"sealed_door": {
		"title": "Квартира, которой нет в списке", "category": "Расследование", "description": "За знакомой дверью слышится голос. Номер квартиры не совпадает с ведомостью. Проверь оба следа, прежде чем открыть или заварить проход.",
		"duration": 3, "once": true, "clues": 2, "item": "sealed_report", "expiry_sanity": -5,
		"choices": [
			{"id": "open", "label": "Обследовать дверь после осмотра", "special": "investigate", "trust": 2},
			{"id": "seal", "label": "Заварить проход: 2 детали", "cost": {"parts": 2}, "actor_sanity": -2, "trust": -1},
			{"id": "report", "label": "Передать в Пневмопочту опечатанный журнал", "item": "sealed_report", "party": 6, "trust": -2, "reward": {"fuel": 2}},
		],
	},
	"voices": {
		"title": "Кто-то звонил изнутри стены", "category": "Расследование", "description": "После рейда дежурные спорят, слышали ли они голос отсутствующего жильца. Опросить и осмотреть следы.",
		"duration": 2, "clues": 2, "expiry_sanity": -4,
		"choices": [
			{"id": "treat", "label": "Оставить под наблюдением: 1 химия", "cost": {"meds": 1}, "actor_sanity": 8, "actor_contamination": -12, "trust": 4},
			{"id": "investigate", "label": "Проверить следы в комнате", "special": "investigate"},
			{"id": "quarantine", "label": "Изолировать на два цикла: 1 паёк", "cost": {"food": 1}, "special": "quarantine", "actor_sanity": -4, "trust": -2},
			{"id": "ignore", "label": "Считать бытовым слухом", "actor_sanity": -4, "trust": -2},
		],
	},
	"observation": {
		"title": "Изоляция под наблюдением", "category": "Последствие", "description": "Жилец временно освобождён от работы и вылазок. Через два цикла наблюдение закончится.",
		"duration": 2, "followup_only": true, "expiry_sanity": -3, "expiry_contamination": -10,
		"choices": [
			{"id": "release", "label": "Завершить наблюдение: 1 химия", "cost": {"meds": 1}, "actor_sanity": 6, "actor_contamination": -15, "trust": 3},
		],
	},
	"medical_cooperation": {
		"title": "Марина и доктор Ковалёв", "category": "Личная история", "description": "Оба медика предлагают совместно подготовить перевязочное место и обменяться опытом полевой помощи.",
		"duration": 3, "once": true, "requires": ["marina_intro", "kovalev_intro"], "actor": "marina_intro", "item": "reagent",
		"choices": [
			{"id": "agree", "label": "Выделить найденный реагент", "item": "reagent", "actor_sanity": 10, "bond": 4, "trust": 4, "reward": {"meds": 2}},
			{"id": "deny", "label": "Отложить обустройство", "trust": -1},
		],
	},
	"illicit_still": {
		"title": "Предложение Шныря", "category": "Личная история", "description": "Шнырь хочет выделить часть концентратов на подпольную бражку. Жильцы расходятся во мнениях.",
		"duration": 2, "once": true, "requires": ["shnyr_intro"], "actor": "shnyr_intro",
		"choices": [
			{"id": "cover", "label": "Разрешить: 3 пайка", "cost": {"food": 3}, "reward": {"meds": 2}, "trust": 3, "party": -3},
			{"id": "deny", "label": "Запретить", "party": 2, "actor_sanity": -5, "trust": -1},
		],
	},
	"refusal": {
		"title": "Отказ от наряда", "category": "Инициатива", "description": "Жилец отказывается выходить на работу, считая распределение пайков несправедливым. Пока вопрос не решён, он остаётся дома.",
		"duration": 2, "requires_low_trust": true, "expiry_sanity": -8,
		"choices": [
			{"id": "share", "label": "Договориться: 2 пайка", "cost": {"food": 2}, "actor_sanity": 10, "trust": 7},
			{"id": "mediate", "label": "Обсудить жалобу без дополнительных пайков", "actor_sanity": 4, "trust": 3},
		],
	},
	"party_order": {
		"title": "Опись по Постановлению № 114-Б", "category": "Политика", "description": "Пневмопочта требует конкретное имущество. Его сдача улучшит снабжение и доверие Партии, но Квота пока учитывается отдельно.",
		"duration": 4, "clues": 1, "item": "sealed_report", "expiry_party": -4,
		"choices": [
			{"id": "submit", "label": "Сдать опечатанный журнал", "item": "sealed_report", "party": 8, "reward": {"fuel": 3, "food": 3}},
			{"id": "reserve", "label": "Отказать и сохранить свободу распоряжения", "party": -5, "trust": 2},
		],
	},
	"inspection": {
		"title": "Предупреждение о проверке", "category": "Политика", "description": "Пришла капсула с требованием подготовить инвентаризацию. Ликвидаторы проверят отчёт через несколько циклов.",
		"duration": 2, "clues": 1, "expiry_party": -6, "expiry_sanity": -5,
		"choices": [
			{"id": "audit", "label": "Отправить учёт и 2 детали", "cost": {"parts": 2}, "party": 6, "trust": -1},
			{"id": "petition", "label": "Послать ходатайство за жильцов", "party": -2, "trust": 4, "group_sanity": 2},
		],
	},
	"neighbor_trade": {
		"title": "Записки соседнего блока", "category": "Политика", "description": "Соседи предлагают обменять топливо на пайки. Можно помочь или сохранить свой резерв.",
		"duration": 2,
		"choices": [
			{"id": "trade", "label": "Обменять 3 пайка на топливо", "cost": {"food": 3}, "reward": {"fuel": 3}, "neighbors": 6},
			{"id": "gift", "label": "Поделиться 1 пайком без обмена", "cost": {"food": 1}, "neighbors": 8, "trust": 2},
			{"id": "deny", "label": "Отказаться", "neighbors": -2},
		],
	},
	"spare_stock": {
		"title": "Дежурные нашли старый ящик", "category": "Инициатива", "description": "Пока отряд отсутствовал, жильцы разобрали шкаф и нашли полезные остатки.",
		"duration": 0, "instant_reward": {"parts": 1, "food": 1}, "trust": 1,
	},
	"quiet": {
		"title": "Сегодня всё обошлось", "category": "Быт", "description": "Дежурные ничего необычного не заметили. Жильцы встречают отряд в коридоре.",
		"duration": 0, "group_sanity": 1,
	},
}
