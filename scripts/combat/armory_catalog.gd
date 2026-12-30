extends RefCounted

const LEVELS := ["","Слесарный стол","Оружейный верстак","Производственный участок","Экспериментальная мастерская","Лаборатория НИИ"]
const SLOTS := ["frame","chamber","barrel","drive","feed","grip","stock","sight","power","cooler","aux"]
const LABELS := ["Основа","Патронник","Ствол","Механизм","Подача","Рукоятка","Приклад","Прицел","Источник энергии","Охлаждение","Оснастка"]
const WEIGHT := [1.05,0.32,0.74,0.38,0.33,0.13,0.39,0.12,0.46,0.22,0.15]
const PRICES := [5,3,4,3,3,1,2,2,4,3,2]
const MAKERS := ["ЖЭК","Артель","Корпус Ликвидации","НИИ Слизи","Сквозняки","Без клейма"]
# All calibres and interfaces are fictional gameplay tags.
const FAMILIES := {
	"powder":["Пороховое","Дежурный",2,35,18.0,0.35,6,8.0,"Ж-1","Ж-2","ammo"],
	"air":["Пневматическое","Сквозняк",2,26,13.0,0.29,9,5.0,"В-1","В-2","air"],
	"industrial":["Промышленное","Клепальщик",3,70,11.0,0.8,4,16.0,"Ц-1","Ц-2","rivet"],
	"fire":["Огнемётное","Горячий цех",3,30,6.5,0.19,10,8.0,"Т-1","Т-2","mix"],
	"gauss":["Электромагнитное","Гаусс · Смена",4,126,28.0,1.50,3,54.0,"Э-1","Э-2","cell"],
	"lab":["НИИ Слизи","Реагент",4,56,15.0,0.48,5,15.0,"Р-1","Р-2","reagent"],
	"anomaly":["Аномальное","Обратный гудок",5,86,19.0,0.90,4,31.0,"Я-1","Я-2","echo"]
}
# Odd ray counts keep one ray on the cursor. Spread is a half-angle multiplier.
# focus reserves a fraction of total damage for the aimed ray before sharing the rest.
const FIRE_PROFILES := {
	"powder": {"rays": 5, "focus": 0.23, "spread": 1.0, "automatic": false},
	"air": {"rays": 3, "spread": 0.35, "automatic": true},
	"industrial": {"rays": 1, "spread": 0.0, "automatic": false},
	"fire": {"rays": 9, "focus": 0.40, "spread": 4.0, "automatic": true},
	"gauss": {"rays": 1, "spread": 0.0, "automatic": false},
	"lab": {"rays": 5, "focus": 0.32, "spread": 1.8, "automatic": false},
	"anomaly": {"rays": 1, "spread": 0.0, "automatic": false}
}

static func fire_profile(gun: Dictionary) -> Dictionary:
	return FIRE_PROFILES.get(gun.get("family", "powder"), FIRE_PROFILES.powder)

const AMMO := {"ammo":"Патроны","air":"Капсулы","rivet":"Штампы","mix":"Огнесмесь","cell":"Ячейки","reagent":"Реагент","echo":"Эхо","heavy":"Крупные патроны"}
const PLANS := {
	"archive":["bp_stamp","bp_file"],"vasek":["bp_hammer","bp_impact"],
	"tolik":["bp_guard","bp_rest"],"lift":["bp_coil","bp_winch"],
	"blagodarov":["bp_special"],"lab":["bp_lab"]
}
const SPECIAL := {
	"bp_stamp":["Казённая печать","feed",2,0,"Ёмкость +4"],
	"bp_file":["Особый отдел","sight",3,0,"Разброс −45%"],
	"bp_hammer":["Марка У","drive",3,1,"Урон +30%, больше нагрев"],
	"bp_impact":["Пробойник","aux",3,1,"Отбрасывание"],
	"bp_guard":["Марка З","stock",3,2,"Входящий урон −15%"],
	"bp_rest":["Упор Толика","grip",2,2,"Отдача −60%"],
	"bp_coil":["Катушка Петровича","power",4,3,"Открывает Гаусс, нагрев −30%"],
	"bp_winch":["Шахтный отвод","cooler",4,1,"Открывает Гаусс, охлаждение ×2"],
	"bp_special":["Спецотдел","aux",5,5,"Возврат заряда"],
	"bp_lab":["Опытный образец","aux",4,3,"Химический импульс"]
}

static func catalog() -> Dictionary:
	var result := {}
	for family: String in FAMILIES:
		var f: Array = FAMILIES[family]
		for i in SLOTS.size():
			for variant in 2:
				var key := "%s_%s_%d" % [family,SLOTS[i],variant]
				var maker := int([0,4,1,2,3,3,5][FAMILIES.keys().find(family)])
				if variant and maker<3: maker = (maker+1)%3
				var title: String = LABELS[i]+" «"+str(f[1])+"»"
				if i==1: title += " "+str(f[8+variant])
				elif variant: title += " М"
				var tier := 1 if i in [5,6,7] and family in ["powder","air"] else int(f[2])
				result[key] = {"key":key,"slot":SLOTS[i],"family":family,"title":title,"level":tier,"maker":maker,"grade":variant,"weight":WEIGHT[i]*(1.18 if variant else 1.0),"cost":PRICES[i]+tier-1+variant}
	for key: String in SPECIAL:
		var v: Array = SPECIAL[key]
		result[key] = {"key":key,"slot":v[1],"family":"*","title":v[0],"level":v[2],"maker":v[3],"grade":2,"weight":WEIGHT[SLOTS.find(v[1])]*1.2,"cost":v[2]*2+3}
	return result

static func fits(family: String, part: Dictionary) -> bool:
	if part.family==family: return true
	if part.family=="*":
		if part.key=="bp_coil": return family in ["gauss","lab","anomaly"]
		if part.key=="bp_hammer": return family in ["industrial","powder","air"]
		return true
	if part.slot not in ["grip","stock","sight","aux","cooler"]: return false
	if family=="anomaly" or part.family=="anomaly": return false
	return part.slot!="cooler" or family in ["gauss","lab","industrial","fire"]

static func stats(gun: Dictionary) -> Dictionary:
	var f: Array = FAMILIES[gun.family]
	var stats := {"damage":float(f[3]),"reach":float(f[4]),"delay":float(f[5]),"capacity":int(f[6]),"heat":float(f[7]),"cool":14.0,"spread":1.0,"recoil":1.0,"mass":0.0,"reload":1.65,"noise":1.0,"ammo":f[10],"calibre":f[8],"guard":1.0,"wear":1.0,"min_hp":100,"effects":[]}
	for p: Dictionary in gun.parts.values():
		stats.mass += p.weight
		stats.min_hp = mini(stats.min_hp,p.hp)
		if p.grade==1:
			match p.slot:
				"frame": stats.wear *= 0.68
				"chamber":
					stats.calibre = f[9]
					stats.ammo = "heavy" if gun.family=="powder" else f[10]+"_2"
					stats.damage *= 1.32
					stats.delay *= 1.18
				"barrel": stats.reach *= 1.28
				"drive": stats.delay *= 0.78
				"feed": stats.capacity += 3
				"grip": stats.recoil *= 0.66
				"stock": stats.spread *= 0.8
				"sight": stats.spread *= 0.7
				"power": stats.heat *= 0.75
				"cooler": stats.cool *= 1.6
				"aux": stats.noise *= 0.6
		if p.grade==2:
			stats.effects.append(p.key)
			match p.key:
				"bp_stamp": stats.capacity += 4
				"bp_file": stats.spread *= 0.55
				"bp_hammer":
					stats.damage *= 1.3
					stats.heat *= 1.24
				"bp_guard": stats.guard = 0.85
				"bp_rest": stats.recoil *= 0.4
				"bp_coil": stats.heat *= 0.7
				"bp_winch": stats.cool *= 2
		if p.hp<40: stats.spread += (40-p.hp)*0.012
	if gun.family=="air": stats.noise *= 0.23
	stats.damage = roundi(stats.damage)
	return stats

