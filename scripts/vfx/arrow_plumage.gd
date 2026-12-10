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
	"snap_shot": [Color("e1f5ff"), Color("91a2b6")],
	"twin_nock": [Color("67e2ec"), Color("9bb5c4")],
	"skewer": [Color("ff5d33"), Color("ab6355")],
	"piercing_shot": [Color("ffe8ae"), Color("c7aa80")],
	"heron_flight": [Color("a3f7d0"), Color("90bbbb")],
	"belfry_bolt": [Color("ffae53"), Color("625d64")],
}

static func tint(id: String, index: int) -> Color:
	var base: Color = PALETTE[id][0]
	match id:
		"twin_nock": return base if index % 2 == 0 else Color("e6f8ff")
		"heron_flight": return base.lerp(Color("ebfcf3"), float(posmod(index, 3)) * 0.33)
		"rain_of_ash": return base.lerp(Color("ffbd56"), float(posmod(index, 4)) * 0.18)
		"triple_volley": return base.lerp(Color("fff2da"), float(posmod(index, 3)) * 0.34)
		"barrage": return base.lerp(Color("ffad60"), float(posmod(index, 3)) * 0.26)
	return base

static func streak(parent: Node, id: String, index: int) -> PlayerRibbon.Streak:
	var fan := id in ["barrage", "rain_of_ash", "triple_volley", "heron_flight", "twin_nock"]
	return PlayerRibbon.take(parent, tint(id, index), PALETTE[id][1], PlayerRibbon.Style.FAN if fan else PlayerRibbon.Style.SHAFT, index, id)

static func hostile_streak(parent: Node, id: String, index: int) -> Ribbon.Streak:
	var fan := id in ["barrage", "rain_of_ash", "triple_volley", "heron_flight", "twin_nock"]
	return Ribbon.take(parent, tint(id, index), PALETTE[id][1], Ribbon.Style.FAN if fan else Ribbon.Style.SHAFT, index, id)

static func hostile_flight(parent: Node3D, id: String, index: int) -> MeshInstance3D:
	var core := MeshAbility.Fx.flight(parent, tint(id, index),
		"energy_spike" if id in ["piercing_shot", "skewer", "belfry_bolt"] else "sharp_splinter")
	core.scale = Vector3(0.18, 0.18, 0.48)
	return core

static func contact(parent: Node3D, id: String, at: Vector3, normal: Vector3, terrain := false) -> void:
	if ActionInk.has_event(id, "impact"):
		ActionInk.impact(parent, id, at, normal, "impact", 1.0, terrain)

static func hostile_contact(parent: Node3D, id: String, at: Vector3, normal: Vector3, terrain := false) -> void:
	MeshAbility.contact(parent, id, at, normal, 0.55, false, terrain)
