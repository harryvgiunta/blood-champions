extends Node
## The item catalog every piece of gear is read from, the keepers' stock, and
## the warband's session-only purse (`credits`). Nothing is persisted to disk
## outside of a running game session.

signal changed

const ArmorData = preload("res://scripts/armor_data.gd")
const EquipmentRules = preload("res://scripts/equipment_rules.gd")

## Starting purse for each new session and expedition.
const STARTING_CREDITS := 50

const ITEMS := {
	"bow_twig": {"name":"Twig Bow", "short":"Twig Bow", "kind":"bow", "index":5, "price":5,
		"category":"bow", "grip":"bow", "slot":"main",
		"summary":"A bent forest sapling strung with raw sinew",
		"detail":"11 damage at full draw / 1.25 s draw / crude starter bow"},
	"bow_short": {"name":"Shortbow", "short":"Shortbow", "kind":"bow", "index":0, "price":120,
		"category":"bow", "grip":"bow", "slot":"main",
		"summary":"Quick ashwood scout bow",
		"detail":"35 damage at full draw / 0.33 s draw / half the re-nock / +2 health per hit"},
	"bow_recurve": {"name":"Recurve", "short":"Recurve", "kind":"bow", "index":1, "price":220,
		"category":"bow", "grip":"bow", "slot":"main",
		"summary":"Balanced horn-and-yew recurve",
		"detail":"38 damage at full draw / 0.89 s draw / all-round draw"},
	"bow_long": {"name":"Longbow", "short":"Longbow", "kind":"bow", "index":2, "price":360,
		"category":"bow", "grip":"bow", "slot":"main",
		"summary":"Heavy heartwood war bow",
		"detail":"60 damage at full draw / 2.0 s draw / slow but crushing"},
	"sword_short": {"name":"Shortsword", "short":"Shortswd", "kind":"sword", "index":0, "price":110,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A compact camp blade",
		"detail":"30 damage / 1.0 s swing / 1.8 m reach"},
	"sword_arming": {"name":"Arming sword", "short":"Arming", "kind":"sword", "index":1, "price":195,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A soldier's balanced sidearm",
		"detail":"38 damage / 2.0 s swing / 2.1 m reach"},
	"sword_great": {"name":"Greatsword", "short":"Greatswd", "kind":"sword", "index":2, "price":340,
		"category":"2h", "grip":"2h", "slot":"main",
		"summary":"A deliberate two-handed cut",
		"detail":"50 damage / 3.0 s swing / 2.5 m reach"},
	"mace_iron": {"name":"Spiked Morningstar", "short":"Mornstar", "kind":"sword", "index":8, "price":290,
		"category":"2h", "grip":"2h", "slot":"main",
		"summary":"A brutal iron-shafted two-handed morningstar bristling with steel spikes",
		"detail":"46 damage / 2.2 s swing / 2.35 m reach / heavy two-handed blunt"},
	"mace_maul": {"name":"Spiked War Maul", "short":"War Maul", "kind":"sword", "index":9, "price":380,
		"category":"2h", "grip":"2h", "slot":"main",
		"summary":"A colossal spiked two-handed war maul forged to crush armor and bone",
		"detail":"58 damage / 2.65 s swing / 2.55 m reach / colossal two-handed blunt"},
	"dagger_iron": {"name":"Iron Dagger", "short":"Dagger", "kind":"dagger", "index":0, "price":70,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A short iron blade balanced for a quick stab",
		"detail":"14 damage / 0.5 s stab / 1.2 m reach / weak guard / +200% forward stab"},
	"sword_makeshift": {"name":"Makeshift Sword", "short":"Msh Sword", "kind":"sword", "index":7, "price":6,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A hammered scrap-iron blade lashed to a rough oak hilt",
		"detail":"10 damage / 1.0 s swing / 1.72 m reach / crude starter sword"},
	# The makeshift tier: what a prisoner actually carries out of the wood. Every
	# piece is worse than the cheapest forged steel, because the whole point of the
	# opening is that a body is not yet a fighter.
	"dagger_ironwood": {"name":"Ironwood Shiv", "short":"Iwd Shiv", "kind":"dagger", "index":1, "price":4,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A split ironwood stave whittled to a point and bound in gut",
		"detail":"10 damage / 0.55 s stab / 1.15 m reach / weak guard / +200% forward stab"},
	# A shaft is a carried piece, never a worn one. Arrows are unlimited, so no
	# bow reads this count and no keeper sells a bunch; the item remains for the
	# loot and delve books that can still pick a corpse's quiver clean.
	"arrow": {"name":"Arrow", "short":"Arrow", "kind":"arrow", "index":0, "price":2,
		"category":"ammo", "slot":"", "bundle":10, "material":"Shaft",
		"summary":"An ash shaft, an iron head and goose fletching",
		"detail":"A shaft off a fallen archer / bows no longer need one"},
	"club_makeshift": {"name":"Club", "short":"Club", "kind":"sword", "index":3, "price":4,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A knotted length of heartwood with the root still on it",
		"detail":"6 damage / 0.9 s swing / 1.7 m reach / one hand"},
	"branch_heavy": {"name":"Heavy Tree Branch", "short":"Hvy Branch", "kind":"sword", "index":4, "price":5,
		"category":"2h", "grip":"2h", "slot":"main",
		"summary":"A whole limb, bark and all, swung with both hands",
		"detail":"18 damage / 1.6 s swing / 2.0 m reach / two-handed"},
	"axe_makeshift": {"name":"Makeshift Axe", "short":"Msh Axe", "kind":"sword", "index":5, "price":18,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A hafted iron head lashed to a straight branch, still balanced to throw",
		"detail":"14 damage / 1.0 s swing / 1.75 m reach / x2 skill damage"},
	"shield_wood": {"name":"Wooden Shield", "short":"Wood Shld", "kind":"shield", "index":3, "price":5,
		"category":"shield", "slot":"off",
		"summary":"Planks off a hut wall, lashed to a forearm",
		"detail":"Off hand / raise to block frontal ranged attacks / pairs with a one-hander"},
	"bandage_linen": {"name":"Linen Bandage", "short":"Bandage", "kind":"bandage", "index":0, "price":6,
		"category":"misc", "slot":"", "heal":0.3, "supply":"bandage",
		"summary":"A strip of boiled linen, folded and tied off",
		"detail":"Field medicine / not worn / Z binds a wound"},
	# Field medicine is tracked by Warband.supplies, separately from equipment.
	"healing_potion": {"name":"Healing Potion", "short":"Potion", "kind":"potion", "index":1, "price":25,
		"category":"misc", "slot":"", "heal":50.0, "supply":"potion",
		"summary":"A stoppered draught, red as an open wound",
		"detail":"Field medicine / not worn / V drinks one for 50 health"},
	# Salvage goes into the collector's pack and is never worn.
	"wolf_pelt": {"name":"Wolf Pelt", "short":"Pelt", "kind":"material", "index":0, "price":12,
		"category":"misc", "slot":"", "material":"Hide",
		"summary":"A briar pelt, still warm off the ribs",
		"detail":"Supple hide, cut for leather and cloaks."},
	"wolf_bone": {"name":"Wolf Bone", "short":"Bone", "kind":"material", "index":1, "price":9,
		"category":"misc", "slot":"", "material":"Bone",
		"summary":"A long shank split for the marrow",
		"detail":"Stock for hafts and charms."},
	"wolf_tooth": {"name":"Wolf Tooth", "short":"Tooth", "kind":"material", "index":2, "price":14,
		"category":"misc", "slot":"", "material":"Fang",
		"summary":"One briar fang, yellow at the root",
		"detail":"A fang that can be strung as a ward."},
	"wolf_paw": {"name":"Wolf Paw", "short":"Paw", "kind":"material", "index":3, "price":16,
		"category":"misc", "slot":"", "material":"Trophy",
		"summary":"Four claws on a severed paw, corded to a leather loop",
		"detail":"A hunter's trophy."},
	# The watchers' own blood, drawn off a warden's body: the reagent the altar
	# works into steel. It is a carried item, not a wallet - the wallet is the
	# altar's Cruor, and the two are deliberately different things.
	"ichor_vial": {"name":"Warden's Ichor", "short":"Ichor", "kind":"material", "index":4, "price":60,
		"category":"misc", "slot":"", "material":"Reagent", "reagent":true,
		"summary":"Black ichor in a stoppered vial. It is still moving",
		"detail":"A reagent harvested from a fallen warden."},
	# The altar's first essence as a thing in a hand: what the Hollow's demons bleed
	# when they die, and what the watchers now gate demons through to harvest for
	# themselves. Below it is a carried piece in the delve inventory like any other;
	# the climb out renders it into the wallet's Ritual Tallow (`Warband.extract_delve`),
	# and a fall loses it with the rest. Its id is the wallet tier's own.
	"cruor_t1": {"name":"Ritual Tallow", "short":"Tallow", "kind":"material", "index":5, "price":10,
		"category":"misc", "slot":"", "material":"Essence",
		"summary":"Demon fat rendered down to a grey wax. It is warm",
		"detail":"Carried in the delve inventory / climbing out renders it into the altar's Ritual Tallow"},
	# The arena armory: the pieces the roguelite loop unlocks and the rack hands
	# out. They are ordinary catalog gear: personal packs, the roster and the rig read
	# them exactly like forged steel - with a `RogueliteWeapons` row above them
	# that gives each one its firing profile.
	"hatchet_makeshift": {"name":"Makeshift Hatchet", "short":"Hatchet", "kind":"sword", "index":5, "price":5,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A flint wedge lashed to a short haft, made to bite and made to throw",
		"detail":"14 damage / 1.0 s swing / 1.75 m reach / x2 skill damage / the arena's starter melee"},
	"xbow_heavy": {"name":"Heavy Crossbow", "short":"Hvy Xbow", "kind":"bow", "index":3, "price":360,
		"category":"bow", "grip":"bow", "slot":"main",
		"summary":"A windlass crossbow of iron and horn",
		"detail":"90 damage / 200 m/s / fires instantly / 3.11 s base cycle / pierces one body / 1.5x proc"},
	"xbow_auto": {"name":"Automatic Crossbow", "short":"Auto Xbow", "kind":"bow", "index":4, "price":320,
		"category":"bow", "grip":"bow", "slot":"main",
		"summary":"A crank-fed repeater that empties a magazine as fast as the hand turns",
		"detail":"16 damage / 70 m/s / fires instantly / 0.46 s base cycle / wide spread / 0.5x proc"},
	"throwing_axe": {"name":"Throwing Axe", "short":"Throw Axe", "kind":"sword", "index":5, "price":45,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A short-hafted axe balanced to turn end over end",
		"detail":"14 damage / 1.0 s swing / x2 skill damage / high gore"},
	"dagger_throwing": {"name":"Throwing Knife", "short":"Throw Knf", "kind":"dagger", "index":2, "price":60,
		"category":"1h", "grip":"1h", "slot":"main",
		"summary":"A thin balanced knife with a wrapped grip and no guard",
		"detail":"12 damage / fast stab / high throw speed"},
	"javelin_iron": {"name":"Iron Javelin", "short":"Javelin", "kind":"sword", "index":6, "price":280,
		"category":"2h", "grip":"2h", "slot":"main",
		"summary":"A full iron-headed shaft of ash, longer than a man is tall",
		"detail":"24 damage / slow swing / two-handed / thrown for stagger and gore"},
	"staff_fire": {"name":"Ember Staff", "short":"Ember Stf", "kind":"staff", "index":0, "price":240,
		"category":"staff", "grip":"staff", "slot":"main",
		"summary":"A charred staff crowned with a live ember",
		"detail":"Two-handed / casts from the main hand / locks the off hand"},
	"staff_bone": {"name":"Bone Staff", "short":"Bone Stf", "kind":"staff", "index":1, "price":320,
		"category":"staff", "grip":"staff", "slot":"main",
		"summary":"A tall staff of lashed bone and sinew",
		"detail":"Two-handed / heavier focus / locks the off hand"},
	"staff_makeshift": {"name":"Gnarled Staff", "short":"Gnrl Stf", "kind":"staff", "index":2, "price":5,
		"category":"staff", "grip":"staff", "slot":"main",
		"summary":"A crooked forest stave lashed with frayed twine",
		"detail":"10 melee damage / two-handed sweep / no innate spell — unlocks spells via Skill Chests"},
	"shield_buckler": {"name":"Buckler", "short":"Buckler", "kind":"shield", "index":0, "price":90,
		"category":"shield", "slot":"off",
		"summary":"A small steel boss for the off hand",
		"detail":"Off hand / raise to block frontal ranged attacks / pairs with a one-hander"},
	"shield_kite": {"name":"Kite Shield", "short":"Kite Shld", "kind":"shield", "index":1, "price":170,
		"category":"shield", "slot":"off",
		"summary":"A tall shield tapering to a point",
		"detail":"Off hand / raise to block frontal ranged attacks / pairs with a one-hander"},
	"shield_tower": {"name":"Tower Shield", "short":"Tower Shld", "kind":"shield", "index":2, "price":280,
		"category":"shield", "slot":"off",
		"summary":"A door of banded oak and iron",
		"detail":"Off hand / raise to block frontal ranged attacks / pairs with a one-hander"},
	"focus_tome": {"name":"Ash Tome", "short":"Tome", "kind":"focus", "index":0, "price":110,
		"category":"focus", "slot":"off", "focus":"tome",
		"summary":"A soot-stained book of quiet words",
		"detail":"Off hand only / a focus for one-handed kits"},
	"torch_hand": {"name":"Hand Torch", "short":"Torch", "kind":"torch", "index":0, "price":45,
		"category":"focus", "slot":"off", "focus":"torch",
		"summary":"A pitch-soaked brand, burning steadily",
		"detail":"Off hand only / lights the wood around you / no block"},
	"focus_skull": {"name":"Bone Skull", "short":"Skull", "kind":"focus", "index":1, "price":150,
		"category":"focus", "slot":"off", "focus":"skull",
		"summary":"A bleached skull bound in copper wire",
		"detail":"Off hand only / a heavy bone focus"},
	"focus_skull_life": {"name":"Skull of Life", "short":"Life Skull", "kind":"focus", "index":2, "price":260,
		"category":"focus", "slot":"off", "focus":"skull_life",
		"summary":"A skull with green coals sunk in its sockets",
		"detail":"Off hand only / +15 life on every kill"},
	"focus_skull_death": {"name":"Skull of Death", "short":"Death Skull", "kind":"focus", "index":3, "price":260,
		"category":"focus", "slot":"off", "focus":"skull_death",
		"summary":"A skull lit violet from the inside",
		"detail":"Off hand only / +150 stamina on every kill"},
	"armor_leather_head": {"name":"Leather Hood", "short":"L Hood", "kind":"head", "index":0, "set":0, "price":10,
		"category":"armor", "slot":"head",
		"summary":"A soft hood stained by the road",
		"detail":"No mobility penalty"},
	"armor_leather_chest": {"name":"Leather Jerkin", "short":"L Jerkin", "kind":"chest", "index":0, "set":0, "price":15,
		"category":"armor", "slot":"chest",
		"summary":"Cured hide over a wool shirt",
		"detail":"The road-worn ranger cut"},
	"armor_leather_hands": {"name":"Leather Gloves", "short":"L Gloves", "kind":"hands", "index":0, "set":0, "price":8,
		"category":"armor", "slot":"hands",
		"summary":"Close-fitting riding gloves",
		"detail":"Fingers stay free for the string"},
	"armor_leather_legs": {"name":"Leather Trousers", "short":"L Trousers", "kind":"legs", "index":0, "set":0, "price":12,
		"category":"armor", "slot":"legs",
		"summary":"Reinforced leather leggings",
		"detail":"Full stride"},
	"armor_leather_feet": {"name":"Leather Boots", "short":"L Boots", "kind":"feet", "index":0, "set":0, "price":10,
		"category":"armor", "slot":"feet",
		"summary":"Tall boots with cracked soles",
		"detail":"Quiet footing"},
	"armor_mail_head": {"name":"Mail Coif", "short":"M Coif", "kind":"head", "index":1, "set":1, "price":35,
		"category":"armor", "slot":"head",
		"summary":"Riveted rings draped over the shoulders",
		"detail":"Rings cover the neck"},
	"armor_mail_chest": {"name":"Mail Hauberk", "short":"M Hauberk", "kind":"chest", "index":1, "set":1, "price":55,
		"category":"armor", "slot":"chest",
		"summary":"A heavy hauberk split for riding",
		"detail":"Sleeves and skirt"},
	"armor_mail_hands": {"name":"Mail Mittens", "short":"M Mittens", "kind":"hands", "index":1, "set":1, "price":25,
		"category":"armor", "slot":"hands",
		"summary":"Ring mittens with leather palms",
		"detail":"Grip stays usable"},
	"armor_mail_legs": {"name":"Mail Chausses", "short":"M Chausses", "kind":"legs", "index":1, "set":1, "price":40,
		"category":"armor", "slot":"legs",
		"summary":"Riveted leg hose with leather straps",
		"detail":"Flexible across the knee"},
	"armor_mail_feet": {"name":"Mail Sabatons", "short":"M Sabatons", "kind":"feet", "index":1, "set":1, "price":25,
		"category":"armor", "slot":"feet",
		"summary":"Ring shoes over stitched leather soles",
		"detail":"Quiet under mail"},
	"armor_plate_head": {"name":"Warden Sallet", "short":"P Sallet", "kind":"head", "index":2, "set":2, "price":65,
		"category":"armor", "slot":"head",
		"summary":"Blackened steel sallet with a raised brow",
		"detail":"Open face for the bow"},
	"armor_plate_chest": {"name":"Warden Cuirass", "short":"P Cuirass", "kind":"chest", "index":2, "set":2, "price":90,
		"category":"armor", "slot":"chest",
		"summary":"Articulated breast, back and faulds",
		"detail":"The wardens’ blackened steel"},
	"armor_plate_hands": {"name":"Warden Gauntlets", "short":"P Gauntlets", "kind":"hands", "index":2, "set":2, "price":45,
		"category":"armor", "slot":"hands",
		"summary":"Articulated finger lames and cuff",
		"detail":"A closed grip around a hilt"},
	"armor_plate_legs": {"name":"Warden Cuisses", "short":"P Cuisses", "kind":"legs", "index":2, "set":2, "price":80,
		"category":"armor", "slot":"legs",
		"summary":"Cuisses, poleyns, greaves and tassets",
		"detail":"Heavy but planted"},
	"armor_plate_feet": {"name":"Warden Sabatons", "short":"P Sabatons", "kind":"feet", "index":2, "set":2, "price":40,
		"category":"armor", "slot":"feet",
		"summary":"Pointed steel lames over the foot",
		"detail":"Weighted heel"},
	"armor_cloth_head": {"name":"Emberweave Hood", "short":"C Hood", "kind":"head", "index":3, "set":3, "price":25,
		"category":"armor", "slot":"head",
		"summary":"A deep hood with a tattered mantle",
		"detail":"Shadow for the face"},
	"armor_cloth_chest": {"name":"Emberweave Robe", "short":"C Robe", "kind":"chest", "index":3, "set":3, "price":45,
		"category":"armor", "slot":"chest",
		"summary":"Layered cloth with wide sleeves",
		"detail":"Woven for long marches"},
	"armor_cloth_hands": {"name":"Emberweave Wraps", "short":"C Wraps", "kind":"hands", "index":3, "set":3, "price":20,
		"category":"armor", "slot":"hands",
		"summary":"Cloth wraps over fingerless gloves",
		"detail":"Chalk and candle wax"},
	"armor_cloth_legs": {"name":"Emberweave Skirt", "short":"C Skirt", "kind":"legs", "index":3, "set":3, "price":35,
		"category":"armor", "slot":"legs",
		"summary":"A long split skirt with a torn hem",
		"detail":"Moves with the stride"},
	"armor_cloth_feet": {"name":"Emberweave Boots", "short":"C Boots", "kind":"feet", "index":3, "set":3, "price":15,
		"category":"armor", "slot":"feet",
		"summary":"Soft boots with cloth cuffs",
		"detail":"Made for quiet steps"},
	"armor_makeshift_head": {"name":"Makeshift Antler Helm", "short":"Msh Helm", "kind":"head", "index":4, "set":4, "price":6,
		"category":"armor", "slot":"head",
		"summary":"A bark shell crowned with a split antler",
		"detail":"Salvage bones lashed over the crown"},
	"armor_makeshift_chest": {"name":"Makeshift Bark Cuirass", "short":"Msh Cuirass", "kind":"chest", "index":4, "set":4, "price":9,
		"category":"armor", "slot":"chest",
		"summary":"Laced bark plates over a cured hide vest",
		"detail":"The first thing the forest gives back"},
	"armor_makeshift_hands": {"name":"Makeshift Thorn Gauntlets", "short":"Msh Gauntlets", "kind":"hands", "index":4, "set":4, "price":5,
		"category":"armor", "slot":"hands",
		"summary":"Hide wraps studded with bone thorns",
		"detail":"Thorns out, fingers free"},
	"armor_makeshift_legs": {"name":"Makeshift Hide Leggings", "short":"Msh Leggings", "kind":"legs", "index":4, "set":4, "price":7,
		"category":"armor", "slot":"legs",
		"summary":"Hide leggings strapped with bark knee plates",
		"detail":"Kneel in the briar, get up again"},
	"armor_makeshift_feet": {"name":"Makeshift Root Boots", "short":"Msh Boots", "kind":"feet", "index":4, "set":4, "price":5,
		"category":"armor", "slot":"feet",
		"summary":"Bark soles held on by living root straps",
		"detail":"Split toe, quiet footing"},
	# The naked set: an old shirt and a pair of shorts, and bare skin everywhere
	# else. It is what the warband is wearing when the game opens, it guards
	# nothing, and the four empty-looking slots exist so a body can be undressed
	# back to skin after looting anything better.
	"armor_naked_head": {"name":"Bare head", "short":"Bare head", "kind":"head", "index":5, "set":5, "price":1,
		"category":"armor", "slot":"head",
		"summary":"Hair, and whatever the wood has left of it",
		"detail":"No cover at all"},
	"armor_naked_chest": {"name":"Old Shirt", "short":"Shirt", "kind":"chest", "index":5, "set":5, "price":1,
		"category":"armor", "slot":"chest",
		"summary":"A washed-out linen shirt, long past its owner",
		"detail":"No cover at all / stops nothing"},
	"armor_naked_hands": {"name":"Bare hands", "short":"Bare hands", "kind":"hands", "index":5, "set":5, "price":1,
		"category":"armor", "slot":"hands",
		"summary":"Rope burns, split knuckles, nothing else",
		"detail":"No cover at all"},
	"armor_naked_legs": {"name":"Tight Shorts", "short":"Shorts", "kind":"legs", "index":5, "set":5, "price":1,
		"category":"armor", "slot":"legs",
		"summary":"Coarse cloth cut off at the thigh",
		"detail":"No cover at all / full stride"},
	"armor_naked_feet": {"name":"Bare feet", "short":"Bare feet", "kind":"feet", "index":5, "set":5, "price":1,
		"category":"armor", "slot":"feet",
		"summary":"Soles hardened by every road in the wood",
		"detail":"No cover at all"},
	# Five unique endgame biome armor sets (Levels 20-60+):
	# 1. The Briarwood (set 6) — Thornwarden's Vestments
	"armor_briarwood_head": {"name":"Thornwarden Antler Cowl", "short":"Bri Helm", "kind":"head", "index":6, "set":6, "price":110,
		"category":"armor", "slot":"head",
		"summary":"Ironoak visor-cowl crowned with bleached stag antlers",
		"detail":"Carved in the heart of the Briarwood"},
	"armor_briarwood_chest": {"name":"Thornwarden Bark Cuirass", "short":"Bri Cuirass", "kind":"chest", "index":6, "set":6, "price":150,
		"category":"armor", "slot":"chest",
		"summary":"Living ironoak lamellar over mossy watcher weave",
		"detail":"Coiled with verdigris briars and Lich-bone"},
	"armor_briarwood_hands": {"name":"Thornwarden Vine Gauntlets", "short":"Bri Gauntlets", "kind":"hands", "index":6, "set":6, "price":95,
		"category":"armor", "slot":"hands",
		"summary":"Thorn-wrapped ironoak vambraces and bronze knuckles",
		"detail":"Roots tighten around every grip"},
	"armor_briarwood_legs": {"name":"Thornwarden Root Greaves", "short":"Bri Greaves", "kind":"legs", "index":6, "set":6, "price":135,
		"category":"armor", "slot":"legs",
		"summary":"Split mossy war-skirt over ironoak thigh plates",
		"detail":"Silent on damp loam and stone alike"},
	"armor_briarwood_feet": {"name":"Thornwarden Ironoak Boots", "short":"Bri Boots", "kind":"feet", "index":6, "set":6, "price":90,
		"category":"armor", "slot":"feet",
		"summary":"Ironoak-shod woodland sabatons with bronze spurs",
		"detail":"Clasp the earth like old roots"},
	# 2. The Hollow Beneath (set 7) — Devilbone Harness
	"armor_hollow_head": {"name":"Devilbone Horned Helm", "short":"Hol Helm", "kind":"head", "index":7, "set":7, "price":130,
		"category":"armor", "slot":"head",
		"summary":"Swept demon-horned wet basalt helm with ossuary brow",
		"detail":"Quenched in the weeping dark below"},
	"armor_hollow_chest": {"name":"Devilbone Basalt Cuirass", "short":"Hol Cuirass", "kind":"chest", "index":7, "set":7, "price":175,
		"category":"armor", "slot":"chest",
		"summary":"Ribbed basalt plate laced with ossuary bone over oxblood hide",
		"detail":"Veined with pale cavern luminescence"},
	"armor_hollow_hands": {"name":"Devilbone Claw Gauntlets", "short":"Hol Gauntlets", "kind":"hands", "index":7, "set":7, "price":110,
		"category":"armor", "slot":"hands",
		"summary":"Spiked basalt vambraces and bone-ridged war claws",
		"detail":"Shaped from gargoyle talons"},
	"armor_hollow_legs": {"name":"Devilbone Cavern Greaves", "short":"Hol Greaves", "kind":"legs", "index":7, "set":7, "price":155,
		"category":"armor", "slot":"legs",
		"summary":"Basalt-plated greaves with oxblood hide faulds",
		"detail":"Spiked bone poleyns guard every knee"},
	"armor_hollow_feet": {"name":"Devilbone Cloven Sabatons", "short":"Hol Sabatons", "kind":"feet", "index":7, "set":7, "price":105,
		"category":"armor", "slot":"feet",
		"summary":"Armored basalt war-boots with twin ridge plates",
		"detail":"Spurred with soot-stained demon bone"},
	# 3. Black Sanctuary (set 8) — Caldera Sovereign Regalia
	"armor_sanctuary_head": {"name":"Caldera Crowned Greathelm", "short":"San Helm", "kind":"head", "index":8, "set":8, "price":165,
		"category":"armor", "slot":"head",
		"summary":"Fluted obsidian cathedral helm with gilded spires",
		"detail":"Burned white-hot in the Sanctuary hearth"},
	"armor_sanctuary_chest": {"name":"Caldera Obsidian Cuirass", "short":"San Cuirass", "kind":"chest", "index":8, "set":8, "price":220,
		"category":"armor", "slot":"chest",
		"summary":"Gilded cathedral obsidian plate over crimson choir velvet",
		"detail":"Magma veins pulse beneath the gilt"},
	"armor_sanctuary_hands": {"name":"Caldera Gilded Gauntlets", "short":"San Gauntlets", "kind":"hands", "index":8, "set":8, "price":140,
		"category":"armor", "slot":"hands",
		"summary":"Articulated obsidian lames trimmed in sanctuary gold",
		"detail":"Forged to grip ember and iron alike"},
	"armor_sanctuary_legs": {"name":"Caldera Cathedral Greaves", "short":"San Greaves", "kind":"legs", "index":8, "set":8, "price":195,
		"category":"armor", "slot":"legs",
		"summary":"Fluted obsidian cuisses with crimson velvet faulds",
		"detail":"Gilded gothic wings flare at each knee"},
	"armor_sanctuary_feet": {"name":"Caldera Molten Sabatons", "short":"San Sabatons", "kind":"feet", "index":8, "set":8, "price":135,
		"category":"armor", "slot":"feet",
		"summary":"Pointed obsidian cathedral sabatons with ember ridges",
		"detail":"Walks unburned across caldera stone"},
	# 4. The Drowned Causeway (set 9) — Tideborn Corsair Plate
	"armor_causeway_head": {"name":"Tideborn Storm Tricorne", "short":"Cau Helm", "kind":"head", "index":9, "set":9, "price":140,
		"category":"armor", "slot":"head",
		"summary":"Iron-rimmed corsair storm-helm crusted with barnacles",
		"detail":"Salvaged from the Drowned Causeway"},
	"armor_causeway_chest": {"name":"Tideborn Sea-Iron Coat", "short":"Cau Coat", "kind":"chest", "index":9, "set":9, "price":185,
		"category":"armor", "slot":"chest",
		"summary":"Bolted ship-iron breastplate over waxed storm oilskin",
		"detail":"Anchor-fluke pauldrons cast in verdigris brass"},
	"armor_causeway_hands": {"name":"Tideborn Harpooner Grips", "short":"Cau Grips", "kind":"hands", "index":9, "set":9, "price":120,
		"category":"armor", "slot":"hands",
		"summary":"Salt-cured oilskin gauntlets with bolted sea-iron cuffs",
		"detail":"Never slips on wet hemp or iron"},
	"armor_causeway_legs": {"name":"Tideborn Oilskin Greaves", "short":"Cau Greaves", "kind":"legs", "index":9, "set":9, "price":165,
		"category":"armor", "slot":"legs",
		"summary":"Split corsair storm-coat over salt-pitted iron plates",
		"detail":"Weighted against the undertow"},
	"armor_causeway_feet": {"name":"Tideborn Ironsole Boots", "short":"Cau Boots", "kind":"feet", "index":9, "set":9, "price":115,
		"category":"armor", "slot":"feet",
		"summary":"Flared sea-captain deck boots with bolted iron toes",
		"detail":"Planted firm through crashing surge"},
	# 5. The Pale Gorge (set 10) — Glacier Valkyrie Aegis
	"armor_gorge_head": {"name":"Glacier Valkyrie Winghelm", "short":"Gor Helm", "kind":"head", "index":10, "set":10, "price":150,
		"category":"armor", "slot":"head",
		"summary":"Frosted silver-steel brow-helm with sapphire crystal wings",
		"detail":"Carved from the Pale Gorge summit"},
	"armor_gorge_chest": {"name":"Glacier Crystal Cuirass", "short":"Gor Cuirass", "kind":"chest", "index":10, "set":10, "price":200,
		"category":"armor", "slot":"chest",
		"summary":"Faceted sapphire crystal plate with alpine snow-fur mantle",
		"detail":"Sings with cold silver resonance"},
	"armor_gorge_hands": {"name":"Glacier Frostclaw Gauntlets", "short":"Gor Gauntlets", "kind":"hands", "index":10, "set":10, "price":130,
		"category":"armor", "slot":"hands",
		"summary":"Frosted silver gauntlets with sapphire wrist-fins",
		"detail":"Edges keen as sheer black ice"},
	"armor_gorge_legs": {"name":"Glacier Rime Greaves", "short":"Gor Greaves", "kind":"legs", "index":10, "set":10, "price":180,
		"category":"armor", "slot":"legs",
		"summary":"Frost-steel cuisses with fur-trimmed alpine war-skirt",
		"detail":"Faceted knee-shards split the wind"},
	"armor_gorge_feet": {"name":"Glacier Crampon Sabatons", "short":"Gor Sabatons", "kind":"feet", "index":10, "set":10, "price":125,
		"category":"armor", "slot":"feet",
		"summary":"Fur-collared glacial sabatons with steel ice-crampons",
		"detail":"Bite deep into mirror-slick ice"},
	# Three starter canvas outfits: distinct silhouettes with zero defense and
	# zero stat bonuses, issued in the Town Armory and replaced by real run gear.
	"armor_starter_staff_head": {"name":"Tattered Grey Scarf", "short":"Grey Rags", "kind":"head", "index":3, "set":3, "price":0,
		"category":"armor", "slot":"head", "starter_armor":true, "icon_id":"armor_cloth_head",
		"summary":"Moth-eaten grey rag scarf (Apprentice starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_staff_chest": {"name":"Tattered Grey Rags", "short":"Grey Rags", "kind":"chest", "index":3, "set":3, "price":0,
		"category":"armor", "slot":"chest", "starter_armor":true, "icon_id":"armor_cloth_chest",
		"summary":"Threadbare, grime-stained grey sackcloth rags (Apprentice starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_staff_hands": {"name":"Frayed Grey Wraps", "short":"Grey Wraps", "kind":"hands", "index":3, "set":3, "price":0,
		"category":"armor", "slot":"hands", "starter_armor":true, "icon_id":"armor_cloth_hands",
		"summary":"Dirty grey cloth wrist bindings (Apprentice starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_staff_legs": {"name":"Patched Grey Rags", "short":"Grey Legs", "kind":"legs", "index":3, "set":3, "price":0,
		"category":"armor", "slot":"legs", "starter_armor":true, "icon_id":"armor_cloth_legs",
		"summary":"Soot-stained, ragged grey trousers (Apprentice starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_staff_feet": {"name":"Worn Grey Foot-Wraps", "short":"Grey Boots", "kind":"feet", "index":3, "set":3, "price":0,
		"category":"armor", "slot":"feet", "starter_armor":true, "icon_id":"armor_cloth_feet",
		"summary":"Soiled grey rag foot-wraps (Apprentice starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_sword_head": {"name":"Rusted Levy Coif", "short":"Levy Coif", "kind":"head", "index":1, "set":1, "price":0,
		"category":"armor", "slot":"head", "starter_armor":true, "icon_id":"armor_mail_head",
		"summary":"Pitted, broken-link levy coif (Levy Footman starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_sword_chest": {"name":"Patched Levy Hauberk", "short":"Levy Shirt", "kind":"chest", "index":1, "set":1, "price":0,
		"category":"armor", "slot":"chest", "starter_armor":true, "icon_id":"armor_mail_chest",
		"summary":"Torn salvage chain worn thin (Levy Footman starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_sword_hands": {"name":"Worn Levy Gloves", "short":"Levy Gloves", "kind":"hands", "index":0, "set":0, "price":0,
		"category":"armor", "slot":"hands", "starter_armor":true, "icon_id":"armor_leather_hands",
		"summary":"Split palm footman gloves (Levy Footman starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_sword_legs": {"name":"Patched Levy Chausses", "short":"Levy Legs", "kind":"legs", "index":1, "set":1, "price":0,
		"category":"armor", "slot":"legs", "starter_armor":true, "icon_id":"armor_mail_legs",
		"summary":"Mismatched salvage leg rings (Levy Footman starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_sword_feet": {"name":"Worn Levy Boots", "short":"Levy Boots", "kind":"feet", "index":0, "set":0, "price":0,
		"category":"armor", "slot":"feet", "starter_armor":true, "icon_id":"armor_leather_feet",
		"summary":"Resoled march boots (Levy Footman starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_bow_head": {"name":"Scout's Bare Crown", "short":"Bare Crown", "kind":"head", "index":5, "set":5, "price":0,
		"category":"armor", "slot":"head", "starter_armor":true, "icon_id":"armor_naked_head",
		"summary":"Unencumbered sightlines for drawing a twig bow (Briar Scout starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_bow_chest": {"name":"Homespun Scout Shirt", "short":"Scout Shirt", "kind":"chest", "index":5, "set":5, "price":0,
		"category":"armor", "slot":"chest", "starter_armor":true, "icon_id":"armor_naked_chest",
		"summary":"Plain homespun tunic, worn at the elbows (Briar Scout starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_bow_hands": {"name":"Rough Hide Bracers", "short":"Hide Bracers", "kind":"hands", "index":0, "set":0, "price":0,
		"category":"armor", "slot":"hands", "starter_armor":true, "icon_id":"armor_leather_hands",
		"summary":"Scrap leather guard against string slap (Briar Scout starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_bow_legs": {"name":"Briar-Patched Leggings", "short":"Scout Legs", "kind":"legs", "index":4, "set":4, "price":0,
		"category":"armor", "slot":"legs", "starter_armor":true, "icon_id":"armor_makeshift_legs",
		"summary":"Thorn-patched hunting breeches (Briar Scout starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	"armor_starter_bow_feet": {"name":"Twigsman Trail Boots", "short":"Trail Boots", "kind":"feet", "index":4, "set":4, "price":0,
		"category":"armor", "slot":"feet", "starter_armor":true, "icon_id":"armor_makeshift_feet",
		"summary":"Root-strapped trail boots (Briar Scout starter)", "detail":"Starter garb / 0% armor / replaced by looted gear"},
	# The catalog supplies the name and likeness. Only a rolled run piece owns the stats.
	"ring_blood": {"name":"Blood Signet", "short":"Signet", "kind":"ring", "index":0, "price":0,
		"category":"jewelry", "slot":"ring",
		"summary":"A drop of blood sealed in silver",
		"detail":"The stone beats in time with the wearer's pulse."},
	"neck_ember": {"name":"Ember Amulet", "short":"Amulet", "kind":"neck", "index":0, "price":0,
		"category":"jewelry", "slot":"neck",
		"summary":"A branch of living fire on a golden chain",
		"detail":"The coals give off heat but never ash."},
}
## Saved inventories map retired IDs to the current piece before restoring copies.
const LEGACY_ITEM_ALIASES := {
	"dagger_makeshift": "dagger_ironwood",
}

## Campaign grants and restored copies both pass here. Run jewelry has no
## campaign equivalent; its rolled payload travels separately from the pack.
static func migrate_item_id(item_id: String) -> String:
	var id := str(LEGACY_ITEM_ALIASES.get(item_id, item_id))
	return "" if ITEMS.has(id) and ITEMS[id].category == "jewelry" else id

## The town's three keepers. They sell **medicine and nothing else**: bandages and
## healing draughts, bought out of the shared purse and pressed into the warband's
## own stock (`Warband.supplies`). Steel and armour are not for sale anywhere any
## more - a body's kit comes off the Weapon Rack's unlocks and out of a run's
## chests - so every counter here is one the player walks up to when the band is
## bleeding, not to go shopping for a sword.
const VENDORS := [
	{"name":"Storekeeper Orla", "tag":"STORE", "line":"Bandages and dried herbs, folded on the counter.", "stock":[
		"bandage_linen",
	]},
	{"name":"Smith Brann", "tag":"APOTHECARY", "line":"Draughts for a body that is done bleeding.", "stock":[
		"healing_potion",
	]},
	{"name":"Quartermaster Vey", "tag":"QUARTERMASTER", "line":"The band's medicine: dressings and draughts together.", "stock":[
		"bandage_linen","healing_potion",
	]},
]

var credits := STARTING_CREDITS
var save_path := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	credits = STARTING_CREDITS

## How many copies one visit to a keeper's shelf hands over. Ammunition is the
## only piece sold in a bunch; every other row is one piece at a time. Static
## because the warband and the keeper board both ask it without an instance.
static func item_bundle(id: String) -> int:
	return maxi(int((ITEMS.get(id, {}) as Dictionary).get("bundle", 1)), 1)

static func build_loadout(main_id: String, off_id: String, armor_pieces: Dictionary, starter_armor_mask: int = 0) -> Dictionary:
	if not EquipmentRules.allowed(ITEMS.get(main_id, {}), "main"):
		main_id = ""
	if not EquipmentRules.off_allowed(ITEMS.get(main_id, {}), ITEMS.get(off_id, {})):
		off_id = ""
	return _rig_loadout(main_id, off_id, armor_pieces, starter_armor_mask)

## Hostile grips come from their authored equipment, not the player slot rules.
static func build_enemy_loadout(main_id: String, off_id: String, armor_pieces: Dictionary) -> Dictionary:
	return _rig_loadout(main_id, off_id, armor_pieces, 0)

static func _rig_loadout(main_id: String, off_id: String, armor_pieces: Dictionary, starter_armor_mask: int = 0) -> Dictionary:
	var armor := {}
	for slot in ArmorData.SLOTS:
		armor[slot] = int(armor_pieces.get(slot, ArmorData.NONE))
	var main: Dictionary = ITEMS.get(main_id, {})
	var main_category := str(main.get("category", ""))
	var main_kind := str(main.get("kind", ""))
	var weapon := ""
	var bow := 0
	var sword := 0
	var staff := -1
	var dagger := 0
	if main_category == "bow":
		weapon = "bow"
		bow = int(main.get("index", 0))
	elif main_kind == "sword" and (main_category == "1h" or main_category == "2h"):
		weapon = "sword"
		sword = int(main.get("index", 0))
	elif main_kind == "dagger":
		weapon = "dagger"
		dagger = int(main.get("index", 0))
	elif main_category == "staff":
		weapon = "sword"
		sword = 2
		staff = int(main.get("index", 0))
	var off: Dictionary = ITEMS.get(off_id, {})
	var off_category := str(off.get("category", ""))
	var shield := false
	var focus := {}
	var off_weapon := {}
	if off_category == "shield":
		shield = true
	elif off_category == "focus":
		focus = {"kind":str(off.get("focus", "tome")), "index":int(off.get("index", 0))}
	elif off_category == "1h":
		var off_kind := str(off.get("kind", ""))
		if off_kind == "sword" or off_kind == "dagger":
			off_weapon = {"kind":off_kind, "index":int(off.get("index", 0))}
	var kit := {
		"main":main_id, "off":off_id, "weapon":weapon,
		"bow":bow, "sword":sword, "staff":staff, "dagger":dagger,
		"armor":armor, "starter_armor_mask":starter_armor_mask,
		"shield":shield, "focus":focus, "trinkets":{"off":off_id},
	}
	if not off_weapon.is_empty():
		kit["off_weapon"] = off_weapon
	return kit

func _note(message: String, data: Dictionary = {}) -> void:
	var log := get_node_or_null("/root/Log")
	if log != null:
		log.event("state", message, data)

func flush_purse() -> bool:
	return true

## Reset the session purse in memory. Nothing is written to disk.
func reset(_persist: bool = false) -> void:
	credits = STARTING_CREDITS
	changed.emit()

func add_credits(amount: int, _combat_receipt: bool = false) -> void:
	if amount == 0:
		return
	credits = maxi(0, credits + amount)
	changed.emit()

func save_state() -> bool:
	return false

func load_state() -> void:
	reset(false)
