extends RefCounted

# Room titles match the catalog. Positions are local percentages before mirroring.
# Each suffix belongs to one item within its room and persists across visits.
const SETS := {
	"Гостиная":[
		[["armchair",15,75,"E","reading"],["radio",80,90,"N","radio"]],
		[["radio",70,65,"S","radio"],["stool",20,20,"N","seat"]],
		[["armchair",80,25,"S","reading"],["stool",18,82,"E","seat"]],
		[["desk",84,72,"W","writing"],["stool",12,12,"S","seat"]]
	],
	"Спальня":[
		[["stool",15,75,"E","bedside"]],
		[["desk",70,10,"S","writing"]],
		[["armchair",80,72,"W","reading"],["radio",13,88,"N","radio"]],
		[["radio",20,85,"N","radio"]]
	],
	"Кухня":[
		[["stool",28,78,"N","seat"]],
		[["stool",70,82,"W","seat"]]
	],
	"Ниша":[
		[["stool",18,82,"N","bedside"]],
		[["radio",82,18,"S","radio"]]
	]
}
