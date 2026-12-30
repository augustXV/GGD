extends RefCounted

const DATA := preload("res://data/base_event_catalog_data.tres")

static var ITEMS: Dictionary = DATA.items

# Duration is measured in manual cycles; once means never repeat during this run.
static var EVENTS: Dictionary = DATA.events
