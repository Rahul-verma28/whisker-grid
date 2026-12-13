class_name Characters
extends RefCounted
## Every buyable character. Art lives in assets/characters/<id>_icon.png and <id>.glb
## (made by blender/make_characters.py). To add one: build it in that script, then add a row here.

const LIST := [
	{"id": "cat", "name": "Mochi", "animal": "cat", "price": 0,
		"color": Color("#f5a46b"), "win": "Purr-fect!", "voice": "mew", "pitch": 1.0,
		"line": "Smug, lazy, secretly proud of you.", "fav": "Warm laptop keyboards", "world": -1},
	{"id": "dog", "name": "Biscuit", "animal": "dog", "price": 600,
		"color": Color("#e0a15c"), "win": "Paw-some!", "voice": "boop", "pitch": 0.92,
		"line": "Has never been tired in his life.", "fav": "Tennis balls. All of them.", "world": 0},
	{"id": "bunny", "name": "Clover", "animal": "bunny", "price": 1200,
		"color": Color("#7ab6f2"), "win": "Hop-tastic!", "voice": "giggle", "pitch": 1.12,
		"line": "Shy at first, then your biggest fan.", "fav": "Four-leaf clovers", "world": 1},
	{"id": "mouse", "name": "Pip", "animal": "mouse", "price": 2000,
		"color": Color("#ef6f5c"), "win": "Squeak-tacular!", "voice": "giggle", "pitch": 1.42,
		"line": "Curious about absolutely everything.", "fav": "Tiny cheese crumbs", "world": 2},
]

## Animation personality per friend (read by CharacterRig).
##   tempo: overall speed · bounce: hop/squash amplitude · blink: [min, max] seconds
##   double_blink: chance · lid: resting upper-lid closure (0 open .. 1 shut)
##   tilt: idle head tilt · sway: idle sway amount · tail: tail swing amplitude
##   variants: idle-variant weights · reactions: tap-reaction weights
const PROFILES := {
	"cat": {"tempo": 1.0, "bounce": 0.95, "blink": [2.8, 5.8], "double_blink": 0.2, "lid": 0.0,
		"tilt": 0.06, "sway": 0.8, "tail": 0.45, "variants": {"yawn": 2, "tail_flick": 3, "ear_twitch": 3, "look_around": 3},
		"reactions": {"giggle": 3, "hop": 3, "spin": 2, "hearts": 3, "surprised": 2}},
	"dog": {"tempo": 1.4, "bounce": 1.3, "blink": [2.0, 4.5], "double_blink": 0.2, "lid": 0.0,
		"tilt": 0.08, "sway": 1.2, "tail": 0.7, "variants": {"hop": 4, "tail_flick": 3, "look_around": 2},
		"reactions": {"hop": 4, "spin": 3, "hearts": 2, "wave": 2}},
	"bunny": {"tempo": 1.0, "bounce": 1.05, "blink": [1.8, 3.8], "double_blink": 0.45, "lid": 0.0,
		"tilt": 0.12, "sway": 0.8, "tail": 0.2, "variants": {"ear_twitch": 4, "look_around": 3},
		"reactions": {"giggle": 3, "hearts": 3, "ear_twitch": 2, "surprised": 1}},
	"mouse": {"tempo": 1.2, "bounce": 0.85, "blink": [2.0, 4.0], "double_blink": 0.2, "lid": 0.0,
		"tilt": 0.18, "sway": 0.9, "tail": 0.45, "variants": {"look_around": 5, "ear_twitch": 2},
		"reactions": {"surprised": 3, "look_around": 2, "hop": 2, "hearts": 1, "spin": 1}},
}

static var _icons := {}


static func get_info(id: String) -> Dictionary:
	for c in LIST:
		if c["id"] == id:
			return c
	return LIST[0]


static func icon(id: String) -> Texture2D:
	if not _icons.has(id):
		_icons[id] = load("res://assets/characters/%s_icon.png" % id)
	return _icons[id]


## How a locked friend can join: "Finish World 1 or unlock for 600 coins".
static func unlock_text(id: String) -> String:
	var info := get_info(id)
	if int(info["price"]) <= 0:
		return "Your first friend"
	var w := int(info.get("world", -1))
	if w >= 0:
		return "Finish World %d, or unlock for %d coins" % [w + 1, int(info["price"])]
	return "Unlock for %d coins" % int(info["price"])


static func profile(id: String) -> Dictionary:
	return PROFILES.get(id, PROFILES["cat"])


static func model(id: String) -> PackedScene:
	return load("res://assets/characters/%s.glb" % id) as PackedScene
