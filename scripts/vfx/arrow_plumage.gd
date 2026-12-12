extends RefCounted
## The nock's flash is not the flight. Dress only a shaft the skill actually fired.
const ActionInk = preload("res://scripts/vfx/action_ink.gd")
const PlayerRibbon = preload("res://scripts/vfx/player_flight_ribbon.gd")
const Ribbon = preload("res://scripts/vfx/flight_ribbon.gd")
const MeshAbility = preload("res://scripts/vfx/mesh_ability_vfx.gd")
# Lacquered streak and the softer air it sheds, in the carrier's school colours.
const PALETTE := {
	"barrage": [Color("ffe1a7"), Color("819a99")],
	"rain_of_ash": [Color("ff772c"), Color("63535c")],
	"triple_volley": [Color("ffdf86"), Color("d4b07a")],
	"snap_shot": [Color("98ff45"), Color("3f8c31")],
	"twin_nock": [Color("67e2ec"), Color("9bb5c4")],
	"skewer": [Color("ff5d33"), Color("ab6355")],
	"piercing_shot": [Color("ffe8ae"), Color("c7aa80")],
	"heron_flight": [Color("6afa96"), Color("539c70")],
	"belfry_bolt": [Color("70ddff"), Color("467ab3")],
	"rime_fan": [Color("65ddff"), Color("448be8")],
	"briar_volley": [Color("62eb44"), Color("1d9b52")],
}

static func tint(id: String, index: int) -> Color:
	var base: Color = PALETTE[id][0]
	match id:
		"twin_nock": return base if index % 2 == 0 else Color("e6f8ff")
		"rime_fan": return Color("c2faff") if index % 3 == 1 else base
		"briar_volley": return base if index % 2 == 0 else Color("bbff48")
		"heron_flight": return base.lerp(Color("ebfcf3"), float(posmod(index, 3)) * 0.33)
		"rain_of_ash": return base.lerp(Color("ffbd56"), float(posmod(index, 4)) * 0.18)
		"triple_volley": return base.lerp(Color("fff2da"), float(posmod(index, 3)) * 0.34)
		"barrage": return base.lerp(Color("ffad60"), float(posmod(index, 3)) * 0.26)
	return base

static func streak(parent: Node, id: String, index: int) -> PlayerRibbon.Streak:
	var fan := id in ["barrage", "rain_of_ash", "triple_volley", "heron_flight", "twin_nock", "rime_fan", "briar_volley"]
	return PlayerRibbon.take(parent, tint(id, index), PALETTE[id][1], PlayerRibbon.Style.FAN if fan else PlayerRibbon.Style.SHAFT, index, id)

static func hostile_streak(parent: Node, id: String, index: int) -> Ribbon.Streak:
	var fan := id in ["barrage", "rain_of_ash", "triple_volley", "heron_flight", "twin_nock", "rime_fan", "briar_volley"]
	return Ribbon.take(parent, tint(id, index), PALETTE[id][1], Ribbon.Style.FAN if fan else Ribbon.Style.SHAFT, index, id)

static func hostile_flight(parent: Node3D, id: String, index: int) -> MeshInstance3D:
	var shape := "sharp_splinter"
	if id in ["piercing_shot", "skewer", "belfry_bolt", "briar_volley"]: shape = "energy_spike"
	elif id == "rime_fan": shape = "crystal_shard"
	var core := MeshAbility.Fx.flight(parent, tint(id, index), shape)
	core.scale = Vector3(0.18, 0.18, 0.48)
	return core

static func contact(parent: Node3D, id: String, at: Vector3, normal: Vector3, terrain := false) -> void:
	if ActionInk.has_event(id, "impact"):
		ActionInk.impact(parent, id, at, normal, "impact", 1.0, terrain)

static func hostile_contact(parent: Node3D, id: String, at: Vector3, normal: Vector3, terrain := false) -> void:
	MeshAbility.contact(parent, id, at, normal, 0.55, false, terrain)
