"""Inventory enemy attack designs and launch the isolated production-controller capture.

Inventory is read-only outside attack-history-review/work. Rendering is opt-in:
  python tools/attack_history/enemy_catalog.py --inventory
  python tools/attack_history/enemy_catalog.py --capture --project PROJECT --ids enemy.blood.gullet.rupture --out OUTPUT
Historical projects must already be imported. This tool never imports or patches them.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

from capture_guard import run_renderer

ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / '.runtime/attack-history-review/work'
COMMITS = ['3d887df', '532c67d', '342b07c', '1f4462e', 'e11b006', '36331df', '14e3b88', '9c05fe3', 'bf08f64', '9a80ce3', '7ea201f']
AI_KINDS = {'melee_arc', 'melee_ring', 'melee_wave', 'barrage', 'volley', 'piercing_shot', 'projectile'}
FORMS = ['gullet', 'hook', 'strider', 'crown']
SPECIES = ['hollow_warden', 'ossuary_stalker', 'gallowsroot', 'hollow_runt']
SCHOOLS = {'astral': 'watchers', 'caldera': 'demons', 'mirror': 'clones'}


def text(path: str) -> str:
    return (ROOT / path).read_text(encoding='utf-8')


def git_text(commit: str, path: str) -> str:
    result = subprocess.run(['git', 'show', f'{commit}:{path}'], cwd=ROOT, capture_output=True, text=True, encoding='utf-8')
    return result.stdout if result.returncode == 0 else ''


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def ability_rows(source: str):
    # Each top-level catalog definition starts with id; nested effects do not.
    starts = list(re.finditer(r'"id"\s*:\s*"([a-z_]+)"', source))
    for i, match in enumerate(starts):
        block = source[match.start():starts[i + 1].start() if i + 1 < len(starts) else source.index('\n]', match.start())]
        effect = re.search(r'"effect"\s*:\s*\{\s*"kind"\s*:\s*"([a-z_]+)"', block)
        if not effect or effect[1] not in AI_KINDS or re.search(r'"path_damage"\s*:\s*true', block):
            continue
        item = re.search(r'"item"\s*:\s*"([^"]*)"', block)
        yield match[1], effect[1], item[1] if item else '', block


def probe(path: Path) -> dict:
    result = subprocess.run(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries',
                             'stream=nb_frames,r_frame_rate,duration', '-of', 'json', str(path)],
                            capture_output=True, text=True, check=True)
    return json.loads(result.stdout)['streams'][0]


def inventory() -> None:
    entries: dict[str, dict] = {}
    gaps = []

    def add(key, name, owners, action, spec, paths, *, category='attack', notes='', **capture):
        row = dict(key=key, name=name, side='enemy', category=category, owners=owners,
                   capture_kind='enemy_controller', capture_id=key, source_paths=paths,
                   notes=notes, historical_keys=[], capture=dict(action=action, spec=spec, **capture))
        entries[key] = row
        return row

    native_path = 'scripts/roguelite/bestiary_wildkin.gd'
    for species in ['wolf', 'hollow_warden', 'ossuary_stalker', 'gallowsroot']:
        for strike in (['overhead', 'slash', 'stab'] if species == 'hollow_warden' else ['native']):
            add(f'enemy.native.{species}.{strike}', f'{species.replace("_", " ").title()} — {strike}',
                [f'wild_{species}'], 'mob_attack', {'kind': 'native', 'species': species},
                [native_path, 'scripts/roguelite/wildkin_visual.gd', 'scripts/forest_mob_visual.gd'], strike=strike)
    for weapon in ['claw', 'sword', 'dagger', 'bow']:
        spec = {'kind': 'native', 'species': 'cinder_devil', 'weapon': weapon}
        add(f'enemy.cinder.{weapon}.attack', f'Cinder {weapon} — ordinary attack', [f'wild_cinder_{weapon}'],
            'mob_attack', spec, [native_path, 'scripts/roguelite/cinder_pack_visual.gd'], strike='bow' if weapon == 'bow' else 'native', distance=10 if weapon == 'bow' else 1.3)
        for move in ['step', 'slide', 'leap', 'dive']:
            if move == 'dive' and weapon == 'bow':
                continue  # Production bow never chooses its melee dive.
            add(f'enemy.cinder.{weapon}.{move}', f'Cinder {weapon} — {move}', [f'wild_cinder_{weapon}'],
                'maneuver', spec, [native_path, 'scripts/roguelite/cinder_pack_visual.gd'], category='ability', move=move.upper(), distance=5.0,
                notes='Weapon-specific silhouette retained. Leap/dive include the real landing/strike transition when in reach.')

    for species in ['hell_goat', 'succubus', 'spawn', 'beast', 'gargoyle']:
        strikes = ['native'] if species == 'beast' else ['diagonal_right', 'diagonal_left', 'stab' if species == 'spawn' else 'overhead']
        for strike in strikes:
            add(f'enemy.devil.{species}.{strike}', f'{species.replace("_", " ").title()} — {strike}', [f'devil_{species}'],
                'mob_attack', {'kind': 'devil', 'species': species}, ['scripts/devil_mob.gd', 'scripts/devil_mob_visual.gd'], strike=strike)
        if species != 'beast':
            row = add(f'enemy.devil.{species}.native_retired', f'{species.replace("_", " ").title()} — original creature attack', [species],
                      'native_clip_preview', {'kind': 'devil', 'species': species}, ['scripts/devil_mob.gd', 'scripts/devil_mob_visual.gd', f'assets/characters/devils/ironwood_{species}.glb'],
                      strike='native', historical_only=True, notes='Original retained authored GLB attack, before fitted ranger rig. Explicit historical presentation preview of selected source asset/clip; not a gameplay or collision verification.')
            row['historical_keys'] = ['native_creature_glb']

    watcher = text('scripts/warband/cage_watcher.gd')
    aliases = {'WARDEN_ID': SPECIES[0], 'STALKER_ID': SPECIES[1], 'GALLOWSROOT_ID': SPECIES[2], 'RUNT_ID': SPECIES[3]}
    grouped = {}
    per_species_index = dict.fromkeys(SPECIES, 0)
    pattern = r'\{"name": "([^"]+)", "species": (\w+).*?"main": "([^"]+)".*?"swing": (\w+)'
    for match in re.finditer(pattern, watcher, re.S):
        name, alias, weapon, _ = match.groups()
        species = aliases[alias]
        index = per_species_index[species]
        per_species_index[species] += 1
        grouped.setdefault((species, weapon), []).append((name, index))
    for (species, weapon), owners in grouped.items():
        for strike in ['overhead', 'diagonal_right', 'diagonal_left'] + (['stab'] if weapon == 'dagger_ironwood' else []):
            add(f'enemy.watcher.{species}.{weapon}.{strike}', f'{species.replace("_", " ").title()} / {weapon} — {strike}',
                ['watcher_' + name.lower().replace(' ', '_') for name, _ in owners], 'mob_attack',
                {'kind': 'watcher', 'species': species, 'variant_index': owners[0][1], 'weapon': weapon},
                ['scripts/warband/cage_watcher.gd', 'scripts/warband/watcher_visual.gd'], strike=strike,
                notes='Grouped same species, equipped piece and attack path; owner paint/build variations listed, not claimed as separate attack designs.')
    for species in SPECIES:
        for weapon in ['axe_makeshift', 'sword_short', 'dagger_iron']:
            for strike in ['overhead', 'diagonal_right', 'diagonal_left'] + ([] if weapon == 'axe_makeshift' else ['stab']):
                add(f'enemy.watcher.{species}.{weapon}.{strike}', f'{species.replace("_", " ").title()} / {weapon} — {strike}',
                    [f'wave_watcher_{species}_{weapon}'], 'mob_attack',
                    {'kind': 'watcher', 'species': species, 'variant_index': 0, 'weapon': weapon},
                    ['scripts/roguelite/run_director.gd', 'scripts/warband/cage_watcher.gd', 'scripts/warband/watcher_visual.gd'],
                    strike=strike, notes='Actual _watcher_arm field kit outside the static variant default; production arm() equips the source catalog weapon.')
    for species in SPECIES:
        add(f'enemy.watcher.{species}.bow', f'{species.replace("_", " ").title()} — twig bow',
            [f'archer_{species}', f'rite_archer_{species}'], 'mob_attack', {'kind': 'archer', 'species': species},
            ['scripts/warband/watcher_archer.gd', 'scripts/warband/watcher_visual.gd'], strike='bow', distance=10)
        for strike in ['overhead', 'diagonal_right', 'diagonal_left']:
            add(f'enemy.caster.{species}.{strike}', f'{species.replace("_", " ").title()} caster — club {strike}',
                [f'caster_{species}'], 'mob_attack', {'kind': 'caster', 'species': species},
                ['scripts/warband/watcher_caster.gd', 'scripts/warband/cage_watcher.gd'], strike=strike)

    for rite in ['fireball', 'hellfire_breath', 'ember_rain', 'fire_ray']:
        fire_owners = [f'caster_{species}' for species in SPECIES]
        if rite != 'hellfire_breath': fire_owners += [f'rite_archer_{species}' for species in SPECIES]
        if rite in ['fireball', 'ember_rain']: fire_owners += ['retired_delve_keeper_' + s for s in ['hell_goat', 'succubus', 'spawn', 'beast', 'gargoyle']]
        if rite != 'fire_ray': fire_owners.append('retired_gorehorn')
        add(f'enemy.demon_fire.{rite}', f'DemonFire — {rite.replace("_", " ").title()}', fire_owners,
            'fire', {'kind': 'caster', 'species': 'hollow_warden'}, ['scripts/warband/demon_fire.gd', 'scripts/devil_mob.gd', 'scripts/warband/watcher_caster.gd'],
            category='ability', rite=rite, distance=3.4 if rite == 'hellfire_breath' else 6.0, seconds=7.0,
            notes='Shared production DemonFire geometry; owner cast gestures/muzzles are separate capture variants. Current ordinary devils have no fire kit. Historical delve_demon keepers carried fireball/rain; Gorehorn also breath. Current bow deal excludes short-range breath.')
    for school, faction in SCHOOLS.items():
        path = f'scripts/roguelite/elites/{school}_rites.gd'
        for rite, label in re.findall(r'"([a-z_]+)":\s*\{"label":\s*"([^"]+)"', text(path)):
            spec = {'kind': 'clone', 'main': 'sword_arming'} if faction == 'clones' else {'kind': 'devil' if faction == 'demons' else 'watcher', 'species': 'hell_goat' if faction == 'demons' else 'hollow_warden'}
            add(f'enemy.elite.{rite}', label, [f'{faction}_elite', f'{faction}_boss'], 'elite', spec,
                [path, 'scripts/roguelite/elites/elite_conductor.gd', 'scripts/roguelite/elites/elite_rite.gd'], category='ability', rite=rite, school=faction, distance=7.22, seconds=6)

    clone_source = text('scripts/ranger_clone.gd')
    depth_text = clone_source.split('const DEPTH_KIT := [', 1)[1].split('const OFF_POOL', 1)[0]
    kits = [re.findall(r'"([a-z_]+)"', value) for value in re.findall(r'"main":\s*\[([^]]+)\]', depth_text)]
    weapons = sorted({item for kit in kits for item in kit})
    for weapon in weapons:
        cuts = ['bow'] if weapon.startswith('bow') else (['stab', 'diagonal_left', 'overhead'] if weapon.startswith('dagger') else ['diagonal_right', 'diagonal_left', 'overhead'] + ([] if weapon == 'sword_great' or weapon.startswith('staff') else ['stab']))
        for cut in cuts:
            add(f'enemy.clone.{weapon}.{cut}', f'Clone {weapon} — {cut}', [f'clone_depth_{i+1}_{weapon}' for i, kit in enumerate(kits) if weapon in kit],
                'clone_attack', {'kind': 'clone', 'main': weapon}, ['scripts/ranger_clone.gd', 'scripts/combat.gd', 'scripts/archer.gd'], strike=cut, distance=14 if cut == 'bow' else 1.2)
    sources = [('working-tree', text('scripts/ability_rules.gd'))]
    sources.extend((f'git-{commit}', git_text(commit, 'scripts/ability_rules.gd')) for commit in COMMITS)
    for path in ROOT.glob('.runtime/**/scripts/ability_rules.gd'):
        sources.append((path.parents[1].relative_to(ROOT).as_posix(), path.read_text(encoding='utf-8')))
    for profile, source in sources:
        if not source:
            continue
        for ability, kind, item, _ in ability_rows(source):
            key = f'enemy.clone.ability.{ability}'
            if key not in entries:
                add(key, f'Clone — {ability.replace("_", " ").title()}', ['ranger_clone'], 'clone_ability', {'kind': 'clone', 'main': item or 'sword_short'},
                    ['scripts/ranger_clone.gd', 'scripts/ability_rules.gd', 'scripts/vfx/enemy_ability_vfx.gd'], category='ability', ability=ability,
                    distance=6.0 if kind in {'projectile', 'barrage', 'volley', 'piercing_shot'} else 1.3,
                    historical_only=profile != 'working-tree', notes='AI_KINDS and !path_damage; actual clone runner and hostile effect callbacks. Historical source may not support later IDs.')
            entries[key]['historical_keys'].append(profile)

    for form, name in enumerate(FORMS):
        spec = {'kind': 'blood_spawn', 'form': form, 'seed': 478}
        owners = [f'blood_{name}', f'blood_{name}_swift', f'blood_{name}_hatchling']
        for action in ['bite', 'stroke']:
            add(f'enemy.blood.{name}.{action}', f'Blood Spawn {name.title()} — {action}', owners, 'blood_melee', spec,
                ['scripts/roguelite/blood_spawn.gd', 'scripts/roguelite/blood_spawn_visual.gd', 'assets/characters/blood_spawn/blood_spawn.json'], strike=action.upper(), distance=1.02,
                notes='Per-form contact path and animation retained. Swift/hatchling sizes and cadence are capture spec variants in the plan.')
        add(f'enemy.blood.{name}.rupture', f'Blood Spawn {name.title()} — fuse and rupture', [f'blood_{name}_volatile', f'blood_{name}_swift_volatile'],
            'blood_rupture', dict(spec, volatile=True), ['scripts/roguelite/blood_spawn.gd', 'scripts/roguelite/blood_spawn_fx.gd', 'scripts/roguelite/blood_spawn_rupture.gdshader'],
            category='ability', distance=1.4, seconds=4.0, notes='Includes real proximity fuse, lethal blast transaction and full visual decay. Exact old membrane/droplets survive in HEAD and saved projects, not reconstructed.')
        add(f'enemy.blood.{name}.slain', f'Blood Spawn {name.title()} — slain during fuse', [f'blood_{name}_volatile'],
            'blood_slain', dict(spec, volatile=True), ['scripts/roguelite/blood_spawn.gd', 'scripts/roguelite/blood_spawn_visual.gd'], distance=1.4,
            notes='Source explicitly says slain in fuse is clean death, NO explosion. Kept separately so death is never mislabeled rupture.')
    for action in ['bite', 'stroke', 'summon', 'arrival']:
        add(f'enemy.brood_matriarch.{action}', f'Brood Matriarch — {action}', ['maw_matriarch'],
            'brood' if action in ['summon', 'arrival'] else 'blood_melee', {'kind': 'blood_spawn', 'form': 0, 'matriarch': True, 'seed': 478},
            ['scripts/roguelite/blood_spawn.gd', 'scripts/roguelite/blood_spawn_brood.gd', 'scripts/roguelite/blood_spawn_fx.gd'],
            category='ability' if action in ['summon', 'arrival'] else 'attack', strike=action.upper(), distance=3.3 if action in ['summon', 'arrival'] else 2.5, seconds=8 if action in ['summon', 'arrival'] else 5,
            notes='Arrival means real newborn CRAWL receipt/arrival effect, not a fabricated mother entrance. Summon keeps all ten actual child constructors.')

    # The old dagger brain alternated both diagonals, unlike today's stab-heavy kit.
    add('enemy.clone.dagger_iron.diagonal_right_retired', 'Clone iron dagger — retired right diagonal',
        ['legacy_depth_clone'], 'clone_attack', {'kind': 'clone', 'main': 'dagger_iron'},
        ['scripts/ranger_clone.gd', 'scripts/combat.gd', 'scripts/archer.gd'], strike='diagonal_right',
        historical_only=True, distance=0.8, notes='7ea201f legacy clone _blade_step explicitly alternates both diagonals; later dagger vocabulary retires this stroke.')
    # Retired arena depth authority: four procedural ladder bodies and five
    # imported court bodies, each with its own depth warning/emergence receipt.
    for role in ['imp', 'devil', 'bonefiend', 'brute', 'hell_goat', 'succubus', 'spawn', 'beast', 'gargoyle']:
        weapons_here = ['claw', 'dagger', 'sword'] if role in ['imp', 'devil', 'bonefiend', 'brute'] else ['claw']
        for weapon in weapons_here:
            for action in ['attack', 'arrival']:
                add(f'enemy.depth.{role}.{weapon}.{action}', f'Retired depth {role} / {weapon} — {action}',
                    [f'delve_depth_{role}_{weapon}'], 'depth_' + action,
                    {'kind': 'depth', 'role': role, 'weapon': weapon, 'depth': 1},
                    ['scripts/delve_devil.gd', 'scripts/devil_visual.gd', 'scripts/devil_mob_visual.gd'],
                    category='ability' if action == 'arrival' else 'attack', historical_only=True, distance=1.2,
                    notes='Recovered actual 7ea201f/9a80ce3 depth controller. Red warning disc, timed STRIKE and arrival ring/column/light are source-owned; no approximation on modern actors.')
    add('enemy.blood.legacy_bloommouth_rupture', 'Blood Spawn — historical Bloommouth rupture',
        [f'blood_{name}_volatile' for name in FORMS], 'blood_rupture',
        {'kind': 'blood_spawn', 'form': 0, 'volatile': True, 'seed': 478},
        ['scripts/roguelite/blood_spawn.gd', 'scripts/roguelite/blood_spawn_fx.gd', 'scripts/roguelite/blood_spawn_rupture.gdshader'],
        category='ability', historical_only=True, distance=1.4, seconds=4,
        notes='Shared old membrane-and-droplet explosion across volatile forms. Published Bloommouth sequence selects a real volatile but does not stamp its form; do not call that specific body a Gullet.')
    for entry in entries.values():
        if entry['capture']['action'] == 'clone_attack' and entry['capture'].get('strike') != 'bow':
            entry['capture']['distance'] = 0.8
    for species in ['hell_goat', 'succubus', 'spawn', 'beast', 'gargoyle']:
        for entry in entries.values():
            if entry['key'].startswith(f'enemy.devil.{species}.'):
                entry['owners'].append('retired_delve_keeper_' + species)
                if species == 'hell_goat': entry['owners'].append('retired_gorehorn')
    defense_weapons = weapons + ['shield_buckler', 'shield_kite', 'shield_tower']
    for weapon in defense_weapons:
        actions = ['sidestep'] if weapon.startswith('bow') else ['guard', 'block', 'sidestep']
        if not weapon.startswith(('bow', 'dagger', 'shield')):
            actions.append('parry')
        for action in actions:
            add(f'enemy.clone.{weapon}.{action}', f'Clone {weapon} — {"weak block" if action == "block" and weapon.startswith("dagger") else action}',
                ['ranger_clone_' + weapon], 'clone_defense', {'kind': 'clone', 'main': weapon},
                ['scripts/ranger_clone.gd', 'scripts/combat.gd', 'scripts/dodge_step.gd', 'scripts/archer.gd'],
                category='ability', defense=action, distance=0.85, seconds=3.2,
                notes='Native combat guard/block/parry or grounded combat sidestep. Shields never parry; daggers only weak-block. Deterministic native trigger, actual opposing strike required for block/parry.')
    guard_kits = dict(grouped)
    for species in SPECIES:
        for weapon in ['axe_makeshift', 'sword_short', 'dagger_iron']:
            guard_kits[(species, weapon)] = [(f'Wave {species} {weapon}', 0)]
    for (species, weapon), owners in guard_kits.items():
        add(f'enemy.watcher.{species}.{weapon}.brace', f'{species.replace("_", " ").title()} / {weapon} — brace',
            [name for name, _ in owners], 'mob_brace', {'kind': 'watcher', 'species': species, 'variant_index': owners[0][1], 'weapon': weapon},
            ['scripts/warband/cage_watcher.gd', 'scripts/warband/watcher_visual.gd'], category='ability', distance=2.2, seconds=3.2,
            notes='Actual native brace timer and authored guard pose; no fabricated guard on unsupported creatures.')
    for species in ['hell_goat', 'succubus', 'spawn', 'gargoyle']:
        add(f'enemy.devil.{species}.duelist_guard', f'{species.replace("_", " ").title()} — duelist guard',
            ['retired_delve_keeper_' + species] + (['retired_gorehorn'] if species == 'hell_goat' else []),
            'mob_brace', {'kind': 'devil', 'species': species, 'duelist': True},
            ['scripts/devil_mob.gd', 'scripts/devil_mob_visual.gd'], category='ability', distance=2.2, seconds=3.2,
            notes='Source-supported duelist profile guard, not a claim ordinary frontier/wave devils choose it. Native quadrupeds without guard clips are excluded.')
    candidates = []
    for folder in ['elite-film', 'volume-elite']:
        for path in sorted((ROOT / '.runtime' / folder).glob('*.mp4')):
            key = 'enemy.elite.' + path.stem
            if key not in entries:
                continue
            stream = probe(path)
            candidates.append(dict(catalog_key=key, source_profile=folder, media_path=path.relative_to(ROOT).as_posix(), manifest_path=None,
                view='historical_campaign_camera', start_frame=0, end_frame_exclusive=int(stream['nb_frames']), fps=60,
                source_commit=None, source_project=None, source_pack=None, provenance=f'.runtime/{folder}/' + ('elite.log' if folder == 'elite-film' else 'godot.log'),
                notes='Existing authored per-rite motion edit. Full file interval verified with ffprobe; original warning/active clocks remain in log. No source commit stamp survives; do not infer HEAD.', probe=stream))
    blob_frames = sorted((ROOT / '.runtime/blood-burst-proof').glob('rupture_*.jpg'))
    if len(blob_frames) == 164 and all(p.name == f'rupture_{i:04d}.jpg' for i, p in enumerate(blob_frames)):
        candidates.append(dict(catalog_key='enemy.blood.legacy_bloommouth_rupture', source_profile='blood-burst-proof', media_path='.runtime/blood-burst-proof/rupture_%04d.jpg',
            media_kind='image_sequence', manifest_path='.runtime/blood-burst-proof/replay.log', view='historical_campaign_camera', start_frame=0, end_frame_exclusive=164,
            fps=60, source_commit=None, source_project=None, source_pack=None, provenance='.runtime/blood-burst-proof/replay.log',
            evidence=[{'session': '01a24180-6327', 'entry': '27a9adca', 'at': '2026-12-04T18:08:00Z', 'kind': 'original_controller_capture_driver', 'recovered_artifact': 'local://blob-original-capture.gd'},
                      {'session': '01a24180-6327', 'entry': '1b29b479', 'at': '2026-12-04T18:09:49Z', 'kind': 'published_encoder', 'fps': 60, 'published_name': 'bloommouth'}],
            notes='Original driver captures each frame_post_draw from a real volatile BloodSpawn encounter, records the rupture callback, and confirms bystander damage. Archived published encoder establishes 60fps. Form was not logged; family identity is verified, individual form unspecified.',
            timing_verified=True, owner_identity_verified=True, owner_identity='blood_spawn_volatile', form_identity_verified=False, impact_frame=123))
    hostile = ROOT / '.runtime/kinetics-hostile-pack'
    if (hostile / 'reel.avi').exists():
        for rite, start, end in [('fireball', 33, 105), ('hellfire_breath', 142, 218), ('ember_rain', 254, 359), ('fire_ray', 392, 444)]:
            candidates.append(dict(catalog_key=f'enemy.demon_fire.{rite}', source_profile='kinetics-hostile-pack', media_path='.runtime/kinetics-hostile-pack/reel.avi',
                manifest_path='.runtime/kinetics-hostile-pack/frames.json', view='historical_field_camera', start_frame=start, end_frame_exclusive=end, fps=60,
                source_commit=None, source_project=None, source_pack=None, provenance='.runtime/kinetics-hostile-pack/godot.log',
                notes='Exact retained tell..tail marker window, NOT complete windup/decay. Frame clock needs screenshot-to-video alignment before final trim.', timing_verified=False))

    for candidate in candidates:
        candidate['capture_mode'] = 'retained_production_controller_recording'
    old_sources = []
    fxpath = 'scripts/roguelite/blood_spawn_fx.gd'
    shaderpath = 'scripts/roguelite/blood_spawn_rupture.gdshader'
    for commit in COMMITS:
        fx = git_text(commit, fxpath)
        if fx:
            old_sources.append({'profile': 'git-' + commit, 'fx_sha256': digest(fx.encode()), 'shader_sha256': digest(git_text(commit, shaderpath).encode()), 'membrane': 'func _membrane' in fx})
    for path in ROOT.glob('.runtime/**/scripts/roguelite/blood_spawn_fx.gd'):
        data = path.read_bytes()
        old_sources.append({'profile': path.parents[2].relative_to(ROOT).as_posix(), 'fx_sha256': digest(data), 'membrane': b'func _membrane' in data,
                            'shader_sha256': digest(path.with_name('blood_spawn_rupture.gdshader').read_bytes()) if path.with_name('blood_spawn_rupture.gdshader').exists() else None})
    gaps.extend([
        {'key': 'retired_enemy_controller', 'reason': '7ea201f and 9a80ce3 contain scripts/enemy.gd (wolf/cinder), removed later. Driver explicitly adapts to it. Original warning marker and source visual scripts must stay with that project.'},
        {'key': 'retired_native_devil_glb', 'reason': 'Original authored creature attacks are retained as explicit historical presentation previews of the selected project GLB and clip, never a fitted-rig approximation.'},
        {'key': 'unstamped_montages', 'reason': 'media/maw-matriarch.mp4, media/bestiary-and-compacts.mp4, media/elite-encounters.mp4 and .runtime/maw-{film,delivered}/birth.avi retain motion but no exact attack intervals/source manifests; preserved as untrimmed sources in plan.'},
        {'key': 'enemy_vfx_stills', 'reason': '.runtime/enemy-vfx/{forest,cave} and kinetics-hostile-{before,after,corrected} contain phase stills, not complete motion. They cannot substitute for source renders.'},
    ])
    plan = {'schema': 1, 'driver': 'tools/attack_history/enemy_capture.gd', 'catalog': '.runtime/attack-history-review/work/enemy_catalog.json',
            'frame_convention': 'zero-based drawn frame; end_frame_exclusive', 'seed': 478, 'fps': 60,
            'capture_command': 'python tools/attack_history/enemy_catalog.py --capture --project PROJECT --ids CATALOG_KEY[,CATALOG_KEY] --out OUTPUT --profile SOURCE_PROFILE',
            'validation_command': '.runtime/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --script tools/attack_history/enemy_capture.gd --check-only',
            'exact_old_blob_sources': old_sources,
            'owner_variants': {'blood_melee': [{'fast': False}, {'fast': True}, {'hatchling': True}], 'blood_rupture': [{'fast': False}, {'fast': True}],
                'demon_fire': [{'kind': 'caster', 'species': s} for s in SPECIES] + [{'kind': 'archer', 'species': s} for s in SPECIES]},
            'owner_override_environment': 'IRONWOOD_HISTORY_SPEC JSON object; use one take per owner/rank/cadence variant and record the override, not a new design ID',
            'rank_variants': ['normal', 'elite', 'boss'],
            'untrimmed_motion': [p for p in ['media/maw-matriarch.mp4', 'media/bestiary-and-compacts.mp4', 'media/elite-encounters.mp4', '.runtime/maw-film/birth.avi', '.runtime/maw-delivered/birth.avi'] if (ROOT / p).exists()],
            'gaps': gaps, 'coverage': {k: {'status': 'existing_motion' if any(c['catalog_key'] == k and c.get('timing_verified', True) for c in candidates) else 'render_required',
                                           'historical_only': v['capture'].get('historical_only', False)} for k, v in entries.items()}}
    WORK.mkdir(parents=True, exist_ok=True)
    for name, data in [('enemy_catalog', {'schema': 1, 'entries': list(entries.values()), 'gaps': gaps}), ('enemy_candidates', {'schema': 1, 'candidates': candidates}), ('enemy_capture_plan', plan)]:
        (WORK / f'{name}.json').write_text(json.dumps(data, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'entries': len(entries), 'candidates': len(candidates), 'old_blob_sources': len(old_sources)}))


def capture(args) -> None:
    pack = args.pack.expanduser().resolve(strict=True) if args.pack else None
    project = None if pack else args.project.expanduser().resolve(strict=True)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    engine = Path(args.engine).resolve() if args.engine else ROOT / '.runtime/godot/Godot_v4.7.2-stable_win64_console.exe'
    # Supervise the renderer, not Windows' potentially early-exiting console forwarder.
    if engine.name.endswith('_console.exe'):
        renderer = engine.with_name(engine.name.removesuffix('_console.exe') + '.exe')
        if renderer.is_file():
            engine = renderer
    driver = ROOT / 'tools/attack_history/enemy_capture.gd'
    driver_bytes = driver.read_bytes()
    catalog = WORK / 'enemy_catalog.json'
    if not catalog.exists():
        raise SystemExit('Run --inventory first; capture never silently regenerates the catalog.')
    selected = args.ids.split(',')
    with tempfile.TemporaryDirectory(prefix='enemy-history-') as user:
        env = os.environ.copy()
        env.update(APPDATA=user, LOCALAPPDATA=user, XDG_DATA_HOME=user, XDG_CONFIG_HOME=user,
                   XDG_CACHE_HOME=user, HOME=user, IRONWOOD_MOUSE_CAPTURE='0',
                   IRONWOOD_HISTORY_PROFILE_ROOT=user, IRONWOOD_HISTORY_OUT=str(out), IRONWOOD_HISTORY_IDS=args.ids,
                   IRONWOOD_HISTORY_CATALOG=str(catalog), IRONWOOD_HISTORY_SOURCE=args.profile)
        # An empty runtime directory prevents disk resources from overlaying a PCK.
        # Only this review driver and the external selector catalog come from here.
        runtime = Path(user) if pack else project
        external_driver = Path(user) / 'enemy_capture.gd'
        external_driver.write_bytes(driver_bytes)
        source = {'project': str(project) if project else None, 'pack': str(pack) if pack else None,
                  'profile': args.profile, 'ids': selected, 'driver_sha256': digest(driver_bytes),
                  'catalog_sha256': digest(catalog.read_bytes()), 'spec_override': env.get('IRONWOOD_HISTORY_SPEC', ''), 'files': {}}
        if pack:
            with pack.open('rb') as stream:
                source['pck_sha256'] = hashlib.file_digest(stream, 'sha256').hexdigest()
        else:
            catalog_data = json.loads(catalog.read_text(encoding='utf-8'))
            paths = {'project.godot', 'scripts/ability_rules.gd', 'scripts/ranger_clone.gd', 'scripts/devil_mob.gd',
                     'scripts/warband/demon_fire.gd', 'scripts/roguelite/blood_spawn.gd', 'scripts/roguelite/blood_spawn_fx.gd',
                     'scripts/roguelite/blood_spawn_rupture.gdshader'}
            for entry in catalog_data['entries']:
                if entry['key'] in selected:
                    paths.update(entry['source_paths'])
            for folder in ['scripts/vfx', 'shaders', 'scripts/world/shaders', 'scripts/roguelite/elites']:
                for p in (project / folder).rglob('*'):
                    if p.is_file() and p.suffix in {'.gd', '.gdshader', '.tres'}:
                        paths.add(p.relative_to(project).as_posix())
            for rel in sorted(paths):
                p = project / rel
                if p.exists():
                    source['files'][rel] = digest(p.read_bytes())
        (out / 'source.json').write_text(json.dumps(source, indent=2) + '\n', encoding='utf-8')
        command = [str(engine), '--path', str(runtime), '--resolution', args.size,
                   '--fixed-fps', '60', '--write-movie', str(out / 'enemy.avi'), '--disable-vsync']
        if pack:
            command += ['--main-pack', str(pack)]
        command += ['--script', str(external_driver)]
        log_path = out / 'godot.log'
        try:
            with log_path.open('w', encoding='utf-8') as log:
                result = run_renderer(command, cwd=runtime, env=env, log=log, timeout=args.timeout)
        except subprocess.TimeoutExpired:
            raise SystemExit(f'Enemy capture timed out; inspect {log_path}') from None
        manifest_path = out / 'manifest.json'
        if manifest_path.exists():
            captured = json.loads(manifest_path.read_text(encoding='utf-8'))
            source['case_availability'] = [{key: case.get(key) for key in
                ['catalog_key', 'capture_mode', 'gameplay_verified', 'normal_loadout_available', 'availability_note']}
                for case in captured.get('cases', [])]
            (out / 'source.json').write_text(json.dumps(source, indent=2) + '\n', encoding='utf-8')
        validate_capture(out, selected, args.profile, result.returncode)


def validate_capture(out: Path, selected: list[str], profile: str, returncode: int) -> None:
    log_path = out / 'godot.log'
    log_text = log_path.read_text(encoding='utf-8', errors='replace')
    errors = re.search(r'\b(?:(?:SCRIPT|SHADER)\s+ERROR|ERROR)\s*:', log_text, re.IGNORECASE)
    signoff = re.search(r'^ENEMY_HISTORY cases=(\d+) failed=false\s*$', log_text, re.MULTILINE)
    if returncode or errors or signoff is None or int(signoff[1]) != len(selected):
        raise SystemExit(f'Enemy capture did not sign off cleanly (exit {returncode}); inspect {log_path}\n{log_text[-6000:]}')
    manifest_path = out / 'manifest.json'
    try:
        manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    except (OSError, ValueError) as exc:
        raise SystemExit(f'Enemy capture lacks a valid manifest: {manifest_path}: {exc}') from None
    if not isinstance(manifest, dict):
        raise SystemExit(f'Enemy capture manifest is not an object: {manifest_path}')
    cases = manifest.get('cases', [])
    if (not isinstance(cases, list) or len(cases) != len(selected)
            or any(not isinstance(case, dict) for case in cases)
            or sorted(case.get('catalog_key', '') for case in cases) != sorted(selected)
            or manifest.get('source_profile') != profile or manifest.get('fps') != 60):
        raise SystemExit(f'Enemy capture manifest does not match the requested take: {manifest_path}')
    for case in cases:
        start, end = case.get('start_frame'), case.get('end_frame_exclusive')
        visibility = case.get('fixture_visibility')
        if (case.get('status') != 'captured' or case.get('action_receipts_verified') is not True
                or not isinstance(visibility, dict) or visibility.get('passed') is not True
                or not isinstance(start, int) or not isinstance(end, int) or not 0 <= start < end):
            raise SystemExit(f'Enemy capture lacks verified visual/action/frame coverage for {case.get("catalog_key")}: {manifest_path}')
    movie = out / 'enemy.avi'
    if not movie.is_file() or movie.stat().st_size == 0:
        raise SystemExit(f'Enemy capture signed off without movie data: {movie}')


def extract_case_proof(folder: Path, case: dict) -> dict:
    first, end = case['start_frame'], case['end_frame_exclusive']
    frame = first + 20
    events = case.get('events', [])
    if case['action'] == 'maneuver':
        frame = first + 10
    elif case['action'] == 'clone_defense' and case['catalog_key'].endswith('.sidestep'):
        frame = first + 8
    elif case['action'] == 'brood':
        births = [e['frame'] for e in events if e['kind'] == 'hatchling_born']
        if births: frame = births[min(4, len(births) - 1)] + 8
    else:
        for event in events:
            kind, detail = event['kind'], event.get('detail', {})
            if (kind in ['ruptured', 'melee_contact', 'target_damage', 'ability_cue', 'block', 'parry']
                    or kind == 'elite_stage' and detail.get('op') == 'release'
                    or kind == 'fire_stage' and detail.get('cue') == 'release'):
                frame = event['frame'] + (12 if kind in ['ruptured', 'elite_stage'] else 4)
                break
    frame = min(end - 1, max(first, frame))
    image = folder / (case['catalog_key'] + '-proof.jpg')
    subprocess.run(['ffmpeg', '-v', 'error', '-i', str(folder / 'enemy.avi'), '-vf',
                    f'select=eq(n\\,{frame})', '-frames:v', '1', str(image)], check=True, timeout=20)
    return {'image': image.relative_to(ROOT).as_posix(), 'frame': frame, 'basis': 'actual recorded action receipt or maneuver phase', 'visually_reviewed': False}


def archive_capture(args) -> None:
    """Execute explicit source/action obligations; never manufacture source versions."""
    plan_path = args.archive_plan.resolve(strict=True)
    plan = json.loads(plan_path.read_text(encoding='utf-8'))
    results_path = plan_path.with_name(plan_path.stem + '_results.json')
    results = json.loads(results_path.read_text(encoding='utf-8')) if results_path.exists() else {'schema': 1, 'plan': str(plan_path), 'tasks': [], 'completed': [], 'unsupported': []}
    attempted = {row['task_id'] for row in results['tasks']}
    count = 0
    for task in plan['tasks']:
        if task['task_id'] in attempted:
            continue
        if count >= args.task_limit:
            break
        count += 1
        options = argparse.Namespace(**vars(args))
        options.project = ROOT / task.get('project', '.')
        options.pack = ROOT / task['pack'] if task.get('pack') else None
        options.profile = task['profile']
        options.ids = ','.join(task['ids'])
        options.out = ROOT / '.runtime/attack-history-review/captures/enemy-attempts' / task['task_id']
        options.out.mkdir(parents=True, exist_ok=False)
        failure = ''
        try:
            capture(options)
        except SystemExit as exc:
            failure = str(exc)
        manifest_path = options.out / 'manifest.json'
        manifest = json.loads(manifest_path.read_text(encoding='utf-8')) if manifest_path.exists() else {'cases': []}
        log = (options.out / 'godot.log').read_text(encoding='utf-8', errors='replace') if (options.out / 'godot.log').exists() else ''
        script_error = bool(re.search(r'\b(?:(?:SCRIPT|SHADER)\s+ERROR|ERROR)\s*:', log, re.IGNORECASE))
        signoff = re.search(r'^ENEMY_HISTORY cases=(\d+) failed=(?:true|false)\s*$', log, re.MULTILINE)
        recorded = re.search(r'^(\d+) frames at 60 FPS ', log, re.MULTILINE)
        complete_movie = (signoff is not None and int(signoff[1]) == len(task['ids'])
                          and recorded is not None and 'Done recording movie at path:' in log)
        frame_count = int(recorded[1]) if recorded else 0
        good, bad = [], []
        for case in manifest.get('cases', []):
            if case.get('fixture_frame'):
                case['fixture_frame'] = Path(case['fixture_frame']).name
            accepted = (complete_movie and not script_error and case.get('status') == 'captured'
                        and case.get('action_receipts_verified') is True and case.get('fixture_visibility', {}).get('passed') is True
                        and isinstance(case.get('start_frame'), int)
                        and case['start_frame'] < case.get('end_frame_exclusive', -1) <= frame_count)
            (good if accepted else bad).append(case)
        seen = {case.get('catalog_key') for case in manifest.get('cases', [])}
        bad.extend({'catalog_key': key, 'status': 'failed', 'error': failure or 'No completed case manifest'} for key in task['ids'] if key not in seen)
        if bad:
            destination = ROOT / '.runtime/attack-history-review/captures/failed/enemy-archive' / task['task_id']
            destination.parent.mkdir(parents=True, exist_ok=True)
            options.out.replace(destination)
        else:
            destination = ROOT / '.runtime/attack-history-review/captures/final/enemy-archive' / task['task_id']
            destination.parent.mkdir(parents=True, exist_ok=True)
            options.out.replace(destination)
        if manifest.get('cases'):
            (destination / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
        final = ROOT / '.runtime/attack-history-review/captures/final/enemy-archive' / task['task_id']
        if bad and good:
            final.mkdir(parents=True, exist_ok=False)
            for name in ['enemy.avi', 'source.json', 'godot.log']:
                os.link(destination / name, final / name)
            for image in destination.glob('*_fixture.jpg'):
                os.link(image, final / image.name)
            subset = dict(manifest, cases=good, excluded_failed_keys=[case['catalog_key'] for case in bad])
            (final / 'manifest.json').write_text(json.dumps(subset, indent=2) + '\n', encoding='utf-8')
        for case in good:
            proof = extract_case_proof(final, case)
            results['completed'].append({'catalog_key': case['catalog_key'], 'source_profile': task['profile'], 'task_id': task['task_id'],
                'design_groups': task.get('design_groups', {}).get(case['catalog_key'], []),
                'media_path': (final / 'enemy.avi').relative_to(ROOT).as_posix(),
                'manifest_path': (final / 'manifest.json').relative_to(ROOT).as_posix(),
                'source_manifest': (final / 'source.json').relative_to(ROOT).as_posix(),
                'start_frame': case['start_frame'], 'end_frame_exclusive': case['end_frame_exclusive'], 'fps': 60,
                'capture_mode': case['capture_mode'], 'status': 'completed', 'proof': proof,
                'gameplay_verified': case.get('gameplay_verified', case['capture_mode'] == 'production_controller'),
                'normal_loadout_available': case.get('normal_loadout_available', case['capture_mode'] == 'production_controller'),
                'availability_note': case.get('availability_note', '')})
        for case in bad:
            results['unsupported'].append({'catalog_key': case['catalog_key'], 'source_profile': task['profile'],
                'task_id': task['task_id'], 'design_groups': task.get('design_groups', {}).get(case['catalog_key'], []),
                'status': case.get('status', 'failed'), 'reason': case.get('error', failure),
                'evidence': destination.relative_to(ROOT).as_posix()})
        results['tasks'].append({'task_id': task['task_id'], 'completed': len(good), 'failed': len(bad), 'source_profile': task['profile']})
        results_path.write_text(json.dumps(results, indent=2) + '\n', encoding='utf-8')
        refresh_coverage()
        print(f'ENEMY_ARCHIVE_BATCH {task["task_id"]} completed={len(good)} failed={len(bad)}', flush=True)


def refresh_coverage() -> dict:
    completed, unsupported, pending, reused = [], [], [], []
    for path in sorted(WORK.glob('enemy_archive_*.json')):
        if path.name.endswith('_results.json'):
            continue
        plan = json.loads(path.read_text(encoding='utf-8'))
        tasks = plan.get('tasks')
        if not isinstance(tasks, list):
            continue
        result_path = path.with_name(path.stem + '_results.json')
        result = json.loads(result_path.read_text(encoding='utf-8')) if result_path.exists() else {}
        completed.extend(result.get('completed', []))
        unsupported.extend(result.get('unsupported', []))
        unsupported.extend(plan.get('unsupported', []))
        unsupported.extend(plan.get('mutable_dependency_gaps', []))
        reused.extend(plan.get('reused', []))
        tried = {task['task_id'] for task in result.get('tasks', [])}
        pending.extend({'catalog_key': key, 'source_profile': task['profile'], 'task_id': task['task_id'],
                        'design_groups': task.get('design_groups', {}).get(key, []), 'plan': path.name}
                       for task in tasks if task['task_id'] not in tried for key in task['ids'])
    invalid_path = WORK / 'enemy_capture_invalidations.json'
    if invalid_path.exists():
        invalidations = json.loads(invalid_path.read_text(encoding='utf-8'))['invalidations']
        excluded = {(row['task_id'], row['catalog_key']) for row in invalidations}
        completed = [row for row in completed if (row['task_id'], row['catalog_key']) not in excluded]
        unsupported.extend(dict(row, status='invalidated_capture') for row in invalidations)
    covered = {row['catalog_key'] for row in completed + reused}
    catalog = json.loads((WORK / 'enemy_catalog.json').read_text(encoding='utf-8'))['entries']
    coverage = {'schema': 1, 'complete': not pending,
        'summary': {'completed_source_actions': len(completed), 'reused_current_takes': len(reused),
                    'unsupported_or_failed_attempts': len(unsupported), 'pending_source_actions': len(pending),
                    'catalog_keys_with_verified_new_or_reused_capture': len(covered), 'catalog_keys': len(catalog)},
        'completed': completed, 'reused': reused, 'unsupported': unsupported, 'pending': pending,
        'catalog_without_verified_capture': [row['key'] for row in catalog if row['key'] not in covered],
        'retained_recording_candidates': 'enemy_candidates.json', 'visual_inspections': 'enemy_visual_review.json',
        'scope_note': 'Source review buckets are obligations, not automatic distinct visual version claims. Historical preview modes never assert normal AI availability.'}
    target = WORK / 'enemy_archive_status.json'
    with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=WORK, prefix='enemy-status-', suffix='.tmp', delete=False) as stream:
        json.dump(coverage, stream, indent=2)
        stream.write('\n')
        temporary = stream.name
    os.replace(temporary, target)
    return coverage


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--inventory', action='store_true')
    mode.add_argument('--capture', action='store_true')
    mode.add_argument('--archive-plan', type=Path, help='Run explicit bounded source/action batches, resuming completed task IDs')
    mode.add_argument('--coverage', action='store_true', help='Refresh consolidated completed/unsupported/pending source/action records')
    parser.add_argument('--project', type=Path, default=ROOT)
    parser.add_argument('--pack', type=Path, help='Historical PCK rendering authority; ignores --project and uses an empty isolated runtime')
    parser.add_argument('--out', type=Path, default=ROOT / '.runtime/attack-history-review/enemy-current')
    parser.add_argument('--ids', default='')
    parser.add_argument('--profile', default='working-tree')
    parser.add_argument('--engine')
    parser.add_argument('--size', default='960x540')
    parser.add_argument('--timeout', type=int, default=3600)
    parser.add_argument('--task-limit', type=int, default=8, help='Maximum bounded archive batches in this invocation')
    args = parser.parse_args()
    if args.inventory:
        inventory()
    elif args.coverage:
        print(json.dumps(refresh_coverage()['summary']))
    elif args.archive_plan:
        archive_capture(args)
    else:
        if not args.ids:
            parser.error('--capture requires explicit --ids; broad rendering is scheduled by the integrator')
        ids = args.ids.split(',')
        if len(ids) != len(set(ids)) or any(not key or key != key.strip() for key in ids):
            parser.error('--ids must contain unique, nonempty catalog keys without surrounding whitespace')
        capture(args)


if __name__ == '__main__':
    main()
