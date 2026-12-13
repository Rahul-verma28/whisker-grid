class_name Worlds
extends RefCounted
## The campaign is split into five themed worlds of 20 levels. Each has its own palette and
## backdrop on the level map, and a reward at its last level: a new friend (if the player
## hasn't bought it already) or a coin chest.

const SIZE := 20

const LIST := [
	{"name": "Cosy Kitchen", "motif": "kitchen", "sky": "#FFE7CF", "ground": "#FBD3B0", "accent": "#F2882C", "path": "#FFF6EA", "friend": "dog"},
	{"name": "Sunny Garden", "motif": "garden", "sky": "#E3F4D2", "ground": "#C4E5A8", "accent": "#53A85A", "path": "#FBFFF2", "friend": "bunny"},
	{"name": "Rooftops", "motif": "rooftops", "sky": "#FFD9C7", "ground": "#E9B8C9", "accent": "#D9637E", "path": "#FFF2EE", "friend": "mouse"},
	{"name": "Snowy Cabin", "motif": "snow", "sky": "#E2EEFB", "ground": "#C9DCF2", "accent": "#5B8FD8", "path": "#FFFFFF", "friend": ""},
	{"name": "Starry Sky", "motif": "stars", "sky": "#3A3F7A", "ground": "#2B2F63", "accent": "#FFC24D", "path": "#F4EFFF", "friend": ""},
]

const CHEST_COINS := 300


static func index_for(level: int) -> int:
	return clampi((level - 1) / SIZE, 0, LIST.size() - 1)


static func info(level: int) -> Dictionary:
	return LIST[index_for(level)]


static func first_level(world: int) -> int:
	return world * SIZE + 1


static func last_level(world: int) -> int:
	return (world + 1) * SIZE


static func is_world_end(level: int) -> bool:
	return level % SIZE == 0


static func color(world: int, key: String) -> Color:
	return Color(LIST[clampi(world, 0, LIST.size() - 1)][key])
