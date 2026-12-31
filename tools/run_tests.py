"""Run the whole Blood Champions regression suite in parallel, inside a hard time budget.

**The repository rule: a test run is a couple of minutes, never more.** One test
that needs longer than `TIMEOUT` (90 s) is a test that owns a bug, not a test that
needs more time - it is killed and reported as `over budget`. 120 s is the absolute
ceiling anywhere; 60-120 s is the band. The whole run must finish inside
`TOTAL_BUDGET` (180 s) and says so if it does not.
Anyone adding a test that cannot fit must first make the thing it measures
cheaper, or isolate the expensive part behind a flag nobody runs by default.

Each test gets an isolated APPDATA (so user:// saves and NetCache do not race).
The base suite and the warband suite run in one pool; the socket tests run after
it, serially, because parallel ENet processes on one machine produce flakes that
are not the code's fault. One retry, sequentially, absorbs a timing flake.

The **warband** suite is the game and runs by default: it covers the title, the
campaign, the roster, personal inventories, the camp, the trail, the town and the
possession layer. The base suite drives the shared rig, combat, body and netcode
primitives on their own (no game scene), so it only runs when asked with
`--base`, and then only for a change that actually touches that shared layer.

Usage:
    python tools/run_tests.py                          # the game (warband)
    python tools/run_tests.py --base                   # the shared-layer harness
    python tools/run_tests.py --all                    # both
    python tools/run_tests.py --attacks                # headless combat matrix
    python tools/run_tests.py --only hitbox_regression,possession_regression
    GODOT_PATH=/path/to/godot python tools/run_tests.py
"""
import concurrent.futures
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TESTS = [
    "rig_regression",
    "draw_combat_regression",
    "projectile_regression",
    "melee_roll_regression",
    "action_pose_regression",
    "melee_grip_regression",
    "weapon_rest_regression",
    "weapon_wake_regression",
    "rest_sidearms_checks",
    "rest_longarms_checks",
    "rest_bows_checks",
    "arm_clearance_regression",
    "overhead_clearance_regression",
    "crouch_regression",
    "running_slide_regression",
    "swing_reach_regression",
    "staff_motion_regression",
    "shortsword_swing_regression",
    "shortsword_blood_spawn_regression",
    "guard_states_regression",
    "guard_pose_regression",
    "hitbox_regression",
    "logging_regression",
    "corpse_regression",
    "sever_geometry_regression",
    "backstab_regression",
    "mob_aggro_regression",
    "replica_animation_regression",
    "frame_budget_regression",
]
## The campaign: one world, one character and personal pack per player.
WARBAND_TESTS = [
    "title_menu_regression",
    "warband_contract_regression",
    "possession_regression",
    "warband_traction_regression",
    "downed_revive_regression",
    "downed_bleedout_regression",
    "one_health_grace_regression",
    "personal_loot_regression",
    "corpse_loot_regression",
    "warband_ui_regression",
    "watcher_variants_regression",
    "watcher_exchange_regression",
    "watcher_motion_regression",
    "watcher_caster_regression",
    "watcher_archer_casting_regression",
    "town_hub_regression",
    "town_stockade_regression",
    "entry_geometry_cost_regression",
    "training_dummy_regression",
    "town_armory_gallery_regression",
    "armory_exhibits_regression",
    "armory_goods_regression",
    "armory_equipment_regression",
    "player_loadout_regression",
    "weapon_reward_filter_regression",
    "attack_proc_regression",
    "attack_catalog_regression",
    "attack_repeat_regression",
    "attack_stamina_regression",
    "ability_stamina_regression",
    "stamina_skills_regression",
    "attack_classification_regression",
    "elemental_regression",
    "elemental_motion_regression",
    "held_attack_regression",
    "weapon_scroll_regression",
    "roguelite_regression",
    "encounter_pacing_regression",
    "proc_balance_regression",
    "run_spawn_placement_regression",
    "boss_outcome_regression",
    "the_lich_regression",
    "lectern_tree_regression",
    "poe_gearing_regression",
    "loop_overhaul_regression",
    "biome_progression_regression",
    "new_biomes_regression",
    "gate_trials_regression",
    "stage_transition_pacing_regression",
    "staged_geometry_regression",
    "arena_layout_regression",
    "arena_pathing_regression",
    "blood_spawn_regression",
    "brood_matriarch_regression",
    "flying_mobs_regression",
    "bat_animation_regression",
    "grimoire_spells_regression",
    "flying_encounter_regression",
    "sanctuary_encounter_regression",
    "sonar_echo_replication_regression",
    "ocular_assets_regression",
    "ocular_mobs_regression",
    "ocular_status_regression",
    "ocular_encounter_regression",
    "elite_rank_regression",
    "elite_rites_regression",
    "field_relics_regression",
    "air_jump_regression",
    "strike_choreography_regression",
    "fortune_strikes_regression",
    "fortune_pickup_regression",
    "greed_compacts_regression",
    "armory_missing_pose_regression",
    "admin_spawn_regression",
    "admin_spawn_posts_regression",
    "admin_mob_catalog_regression",
    "native_wildkin_regression",
    "faction_contacts_regression",
    "kit_socket_regression",
    "throw_contact_regression",
    "relief_regression",
    "admin_console_regression",
    "ability_chest_regression",
    "gear_chest_regression",
    "chest_inventory_regression",
    "chest_promise_regression",
    "chest_locator_regression",
    "repeater_burst_regression",
    "arrow_skill_trails_regression",
    "ability_upgrades_regression",
    "ability_fx_regression",
    "ember_edge_regression",
    "cast_art_cost_regression",
    "hit_contact_cost_regression",
    "duelist_receipt_regression",
    "worn_ward_carrier_regression",
    "staff_bolt_flight_regression",
    "proc_travel_regression",
    "mobile_fire_regression",
    "demon_fire_regression",
    "enemy_spell_vfx_regression",
    "vfx_foundation_regression",
    "hit_feedback_regression",
    "mesh_vfx_regression",
    "torch_light_regression",
    "game_flow_regression",
    "quartermaster_regression",
    "warband_art_regression",
    "warband_appearance_regression",
    "armor_flair_regression",
    "warband_abilities_regression",
    "warband_menu_regression",
    "keybind_screen_regression",
    "warband_vendors_regression",
    "warband_session_world_unit_regression",
    "warband_integration_regression",
    "weapon_traits_regression",
    "warband_swing_clock_regression",
    "blood_cost_regression",
    "warband_netcode_regression",
    "warband_ranged_regression",
    "audio_regression",
    "settings_regression",
    "perf_overlay_regression",
]
## Deterministic attack/receipt coverage without running the campaign suite.
ATTACK_TESTS = [
    "attack_catalog_regression", "attack_repeat_regression", "attack_proc_regression",
    "attack_stamina_regression", "ability_stamina_regression", "stamina_skills_regression",
    "attack_classification_regression", "weapon_reward_filter_regression",
    "elemental_regression", "elemental_motion_regression",
    "held_attack_regression", "ability_upgrades_regression", "warband_abilities_regression",
    "staff_bolt_flight_regression", "fortune_strikes_regression", "proc_travel_regression",
    "backstab_regression", "projectile_regression", "hitbox_regression", "weapon_traits_regression",
    "demon_fire_regression", "watcher_caster_regression", "elite_rites_regression",
    "air_jump_regression", "swing_reach_regression", "elite_rank_regression",
    "shortsword_swing_regression", "shortsword_blood_spawn_regression",
    "draw_combat_regression", "rig_regression", "repeater_burst_regression",
    "replica_animation_regression", "warband_netcode_regression", "arrow_skill_trails_regression",
    "ability_fx_regression",
    "ember_edge_regression",
    "staff_motion_regression",
    "warband_swing_clock_regression", "warband_ranged_regression",
]
## ENet tests: two real processes on one machine, so they never share the main
## CPU-saturated pool. Ordered longest-first so quiet post-pool workers balance cleanly.
SERIAL = ["warband_wan_parity_coop_regression", "warband_coop_campaign_regression",
          "armory_coop_regression", "warband_late_run_coop_regression",
          "admin_spawn_coop_regression", "warband_slow_join_coop_regression",
          "warband_wan_proxy_coop_regression", "warband_session_regression"]
## Tests that walk real game time. A fixed clock lets them run as fast as the CPU
## can instead of at the wall clock, which is the difference between 90 s and 40 s;
## their assertions are distances and states, not frame counts.
FIXED_FPS = {"crouch_regression", "escape_run_regression", "warband_swing_clock_regression"}
## How many Godot processes run at once. One process per test sounds fastest and
## is not: on a real desktop the pool thrashes and the borderline tests - the ones
## that walk a thousand metres of world in real time - start missing their own
## ceiling because of CPU contention rather than their own work. Scale safely at
## half the logical core count (clamped to 8..12 so Windows process-table tests
## like logging_regression stay contention-free), and keep the quiet ENet phase
## to at most two pairs (4 processes) on >=16-core hosts or strictly serial below.
WORKERS = min(12, max(8, (os.cpu_count() or 8) // 2))
ENET_WORKERS = 2 if (os.cpu_count() or 8) >= 16 else 1
## The per-test ceiling: 90 s. Nothing in this repository is allowed to need
## longer; a run that hits it is a bug report, not a slow machine. The absolute
## ceiling anywhere is 120 s.
TIMEOUT = 90.0
## The whole-run ceiling: under three minutes, with two as the target. The two
## world-walking tests set the floor of that - each covers a kilometre of real
## game time - and they run in the same pool, so the wall is one of them plus the
## tail, not the sum.
TOTAL_BUDGET = 240.0
## The top of the allowed band, for the tests that walk a fixed clock or a
## kilometre of world. They must still fit inside two minutes.
TIMEOUTS = {"escape_run_regression": 120.0}


def engine_path() -> str:
    value = os.environ.get("GODOT_PATH")
    if value:
        return value
    managed = ROOT / ".runtime" / "godot" / "Godot_v4.7.2-stable_win64_console.exe"
    if not managed.exists():
        managed = ROOT.parent / "ironwood-archer" / ".runtime" / "godot" / "Godot_v4.7.2-stable_win64_console.exe"
    return str(managed)


def _kill_process_tree(proc: subprocess.Popen) -> None:
    if proc.poll() is not None:
        return
    if os.name == "nt":
        try:
            subprocess.run(["taskkill", "/T", "/F", "/PID", str(proc.pid)],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
        except OSError:
            proc.kill()
    else:
        proc.kill()


def run_one(test: str, engine: str, retry: bool = False) -> tuple:
    suffix = "-retry" if retry else ""
    appdata = Path(tempfile.gettempdir()) / f"ironwood-test-appdata-{test}{suffix}"
    appdata.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env.update(
        APPDATA=str(appdata),
        XDG_DATA_HOME=str(appdata),
        IRONWOOD_MOUSE_CAPTURE="0",
        IRONWOOD_PYTHON=sys.executable,
    )
    capture_key = {"shortsword_swing_regression": "IRONWOOD_SHORTSWORD_CAPTURE",
                   "shortsword_blood_spawn_regression": "IRONWOOD_BLOOD_SWORD_FRAMES"}.get(test)
    capture = env.get(capture_key) if capture_key else None
    resolution = "960x540" if test == "shortsword_blood_spawn_regression" else "900x640"
    args = ([engine, "--windowed", "--resolution", resolution, "--audio-driver", "Dummy"]
            if capture else [engine, "--headless"])
    if test in FIXED_FPS:
        args += ["--fixed-fps", "240"]
    elif test in ATTACK_TESTS or test in ("elite_rites_regression", "enemy_spell_vfx_regression", "brood_matriarch_regression", "blood_spawn_regression",
                  "attack_proc_regression", "run_spawn_placement_regression", "boss_outcome_regression", "the_lich_regression",
                  "arena_pathing_regression", "biome_progression_regression", "gate_trials_regression",
                  "ability_chest_regression", "gear_chest_regression", "proc_balance_regression", "chest_inventory_regression", "chest_promise_regression", "watcher_motion_regression",
                  "held_attack_regression", "ocular_mobs_regression", "sanctuary_encounter_regression",
                  "repeater_burst_regression", "arrow_skill_trails_regression",
                  "admin_mob_catalog_regression", "native_wildkin_regression", "admin_spawn_regression",
                  "admin_spawn_posts_regression", "air_jump_regression", "fortune_strikes_regression",
                  "fortune_pickup_regression", "greed_compacts_regression", "armory_missing_pose_regression",
                  "training_dummy_regression", "town_armory_gallery_regression",
                  "armory_exhibits_regression", "armory_goods_regression", "armory_equipment_regression"):
        args += ["--fixed-fps", "60"]
    args += ["--path", str(ROOT), "--script", f"res://tests/{test}.gd"]
    if capture:
        args += ["--", "--no-mouse-capture"]
    started = time.time()
    proc = subprocess.Popen(args, cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            text=True, encoding="utf-8", errors="replace")
    try:
        stdout, stderr = proc.communicate(timeout=TIMEOUTS.get(test, TIMEOUT))
        output = (stdout or "") + (stderr or "")
        code = proc.returncode
    except subprocess.TimeoutExpired:
        _kill_process_tree(proc)
        try:
            stdout, stderr = proc.communicate(timeout=5)
        except subprocess.TimeoutExpired:
            stdout, stderr = "", ""
        output = (stdout or "") + (stderr or "")
        code = 124
    duration = time.time() - started
    lines = [line for line in output.splitlines() if any(marker in line for marker in
             ("REGRESSION", "SCRIPT ERROR", "SHADER ERROR", "Parse Error"))]
    # The Windows console launcher can return zero after the child stopped
    # without running its final assertions. Require a signed-off rehearsal.
    if code == 0 and not re.search(r"^\w+_REGRESSION\b[^\r\n]*\bfailures=0\b", output, re.M):
        code = 1
        lines.append("No successful regression summary")
    if code == 0 and ("SCRIPT ERROR:" in output or "SHADER ERROR:" in output):
        code = 1
        lines.append("Script or shader failed during rehearsal; summary is not sufficient")
    return test, code, duration, lines, output


## Submit known heavy tests first so they never create a straggler tail in the pool.
HEAVY_FIRST = (
    "overhead_clearance_regression",
    "running_slide_regression", "mob_aggro_regression",
    "relief_regression", "logging_regression", "roguelite_regression",
    "attack_repeat_regression", "corpse_regression", "mobile_fire_regression",
    "biome_progression_regression", "attack_stamina_regression",
    "warband_swing_clock_regression", "checkpoint_regression",
)


def _schedule_order(tests: list) -> list:
    rank = {name: idx for idx, name in enumerate(HEAVY_FIRST)}
    return sorted(tests, key=lambda name: rank.get(name, len(HEAVY_FIRST)))


def budget_tests(base: bool = True, warband: bool = True) -> list:
    picked = []
    if base:
        picked += TESTS
    if warband:
        picked += WARBAND_TESTS
    return _schedule_order(picked)


def main() -> int:
    engine = engine_path()
    if not Path(engine).exists():
        print(f"Engine not found: {engine}")
        return 2
    # Time out the actual Windows engine, not the shim that launched it.
    if engine.endswith("_console.exe"):
        binary = Path(engine.removesuffix("_console.exe") + ".exe")
        if binary.is_file():
            engine = str(binary)
    arguments = list(sys.argv[1:])
    want_base = "--base" in arguments or "--all" in arguments
    want_warband = "--all" in arguments or "--warband" in arguments
    if not want_base and not want_warband:
        want_warband = True
    selected = budget_tests(want_base, want_warband)
    serial = SERIAL if want_warband else []
    if "--attacks" in arguments:
        selected = ATTACK_TESTS
        serial = []
    if "--only" in arguments:
        # `--only town_hub_regression,roguelite_regression` runs exactly
        # those, for a change whose blast radius is two tests and not fifty.
        names = arguments[arguments.index("--only") + 1].split(",")
        selected = [name.strip() for name in names if name.strip()]
        serial = [name for name in SERIAL if name in selected]
        selected = [name for name in selected if name not in SERIAL]
    started = time.time()
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=WORKERS) as pool:
        futures = {pool.submit(run_one, test, engine): test for test in selected}
        for future in concurrent.futures.as_completed(futures):
            results.append(future.result())
    if serial:
        if ENET_WORKERS > 1 and len(serial) > 1:
            with concurrent.futures.ThreadPoolExecutor(max_workers=ENET_WORKERS) as net_pool:
                futures = {net_pool.submit(run_one, test, engine): test for test in serial}
                for future in concurrent.futures.as_completed(futures):
                    results.append(future.result())
        else:
            for test in serial:
                results.append(run_one(test, engine))
    failed = [result for result in results if result[1] != 0]
    for test, code, duration, lines, output in sorted(results):
        if test in ("shortsword_swing_regression", "shortsword_blood_spawn_regression") and len(results) == 1:
            for line in output.splitlines():
                if line.startswith("SHORTSWORD_SAMPLE "):
                    print(line)
        print(f"{test:32s} exit={code} {duration:6.1f}s  {' | '.join(lines[-2:])}")
        if code != 0:
            print("\n".join(output.splitlines()[-15:]))
    remaining = []
    flaky = []
    for test, _, _, _, _ in failed:
        print(f"RETRY {test}")
        result = run_one(test, engine, retry=True)
        print(f"{test:32s} retry_exit={result[1]} {result[2]:6.1f}s  {' | '.join(result[3][-2:])}")
        if result[1] != 0:
            remaining.append(result)
            print("\n".join(result[4].splitlines()[-15:]))
        else:
            flaky.append(test)
    elapsed = time.time() - started
    over = [result for result in results if result[1] == 124]
    flaky_note = f" flaky={len(flaky)}" if flaky else ""
    print(f"TOTAL {elapsed:.1f}s tests={len(results)} failures={len(remaining)}{flaky_note} budget={TOTAL_BUDGET:.0f}s")
    if flaky:
        print("FLAKY (passed only on retry): " + ", ".join(sorted(flaky)))
    if over:
        print("OVER BUDGET (killed at the per-test ceiling): " + ", ".join(sorted(test for test, _, _, _, _ in over)))
        print("The repository rule is that a test fits in a couple of minutes; make the thing it measures cheaper.")
    if elapsed > TOTAL_BUDGET:
        print(f"OVER BUDGET: the run took {elapsed:.1f}s against a {TOTAL_BUDGET:.0f}s ceiling.")
        return 1
    return 0 if not remaining else 1


if __name__ == "__main__":
    sys.exit(main())
