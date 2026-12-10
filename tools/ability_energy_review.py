"""Edit completed spell_rehearsal.py movies; never starts the game.

  python tools/ability_energy_review.py BEFORE AFTER
  python tools/ability_energy_review.py BEFORE AFTER --only greatsword_overhead
  python tools/ability_energy_review.py --assemble

BEFORE and AFTER are take directories (one manifest/movie or one such child per
ID). --only also accepts a single matched pair of ID directories. Collect all
55 reviewed MP4s in media/ability-performances/ before running --assemble. Assembly
copies their H.264 pictures; it joins decoded AAC on exact sample boundaries
and encodes one continuous soundtrack, not 55 runs of AAC encoder priming.
Requires ffmpeg (libx264, AAC), ffprobe on PATH and Pillow for editing titles.
"""
import argparse
from dataclasses import dataclass
import errno
from fractions import Fraction
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
FPS, RATE = 60, 48000
PANEL_W, PANEL_H, GAP = 768, 432, 8
W, H, TOP = PANEL_W * 2 + GAP, 576, 84
RECIPE = 'performed-actions/2'
CUTS = 'ability-performances'
MASTER = f'{CUTS}.mp4'
# Editorial running order is also the delivery checklist. A pair of equally
# incomplete manifests must not turn into a successful full review.
SECTIONS = {
    'Heavy forms': 'greatsword_overhead heavy_swing meridian_fall ground_breaker executioner wide_sweep spin_slash fault_stamp cairn_choir amber_hew reedwake',
    'Blade work': 'quick_cut crosscut double_slash silk_reprise lunge_thrust butchers_cut gut_hook three_strike quick_stab needle_rush knife_work moth_stitch backstab',
    'Shield work': 'shield_shove shield_bash shield_charge shield_slam rim_hook tidegate rebuke',
    'Bow & crossbow': 'snap_shot piercing_shot skewer twin_nock triple_volley barrage rain_of_ash heron_flight belfry_bolt',
    'Staff work': 'fireball cinder_lance fire_ray grave_bloom bone_spear splinter_bolt orrery_seed ember_ward',
    'Movement & wards': 'dash focus energy_shield stone_skin',
    'Field medicine': 'bandage healing_potion',
}
GROUP = {key: group for group, ids in SECTIONS.items() for key in ids.split()}
TITLES = {'butchers_cut': "Butcher’s Cut", 'triple_volley': 'Triple Fan Volley',
          'piercing_shot': 'Long Piercing Shot', 'lunge_thrust': 'Lunging Thrust',
          'spin_slash': 'Spinning AoE Spin', 'shield_bash': 'Headbutt',
          'shield_slam': 'Ground Shield Slam'}
LOOK = {'Heavy forms': 'Watch the load, contact and return to guard.',
        'Blade work': 'Follow the striking hand through the recovery.',
        'Shield work': 'Follow the shield rim and the planted foot.',
        'Bow & crossbow': 'Watch the release hand, then the shaft.',
        'Staff work': 'Read the casting hand against the effect.',
        'Movement & wards': 'Compare the silhouette at the press and release.',
        'Field medicine': 'Watch the hands through channel completion.'}
NOTES = {'greatsword_overhead': 'Watch the crown hold, knee tuck and loaded catch.',
         'crosscut': 'The blue diagonal stays for the gold return.',
         'knife_work': 'Three punctures: low, high, low.',
         'rim_hook': 'The buckler catches sideways; the sword stays tucked.',
         'fire_ray': 'Follow the held ray through the interrupt.'}


def check(ok, message):
    if not ok:
        raise ValueError(message)


def title(key):
    return TITLES.get(key, key.replace('_', ' ').title())


def invoke(args, cwd=None, stdout=subprocess.PIPE):
    run = subprocess.run(args, cwd=cwd, stdout=stdout, stderr=subprocess.PIPE,
                         stdin=subprocess.DEVNULL, check=False)
    # In particular, ffprobe may return zero after a decoder error.
    if run.returncode or run.stderr.strip():
        raise ValueError(f'{args[0]}: {run.stderr.decode(errors="replace").strip() or run.returncode}')
    return run.stdout


def ffmpeg(args, cwd, stdout=subprocess.DEVNULL):
    return invoke(['ffmpeg', '-v', 'error', '-nostdin', '-xerror', '-y', *args], cwd, stdout)


def probe(path, decode=False):
    return json.loads(invoke(['ffprobe', '-v', 'error', *(['-count_frames'] if decode else []),
                              '-show_streams', '-show_format', '-show_chapters', '-of', 'json', str(path)]))


def av(info):
    return tuple(next(s for s in info['streams'] if s['codec_type'] == kind) for kind in ('video', 'audio'))


def exactly(s, field, value):
    check(Fraction(s[field]) == value, f'{field}: expected {value}, got {s[field]}')


def ticks(s):
    return int(s['duration_ts']) * Fraction(s['time_base'])


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()


@dataclass
class Take:
    movie: Path
    row: dict
    setup: dict
    source: str
    size: tuple
    rate: int
    first: int
    press: int
    end: int  # inclusive


def load(folder):
    manifest = json.loads((folder / 'manifest.json').read_text(encoding='utf-8'))
    source = json.loads((folder / 'source.json').read_text(encoding='utf-8'))
    driver = source['driver_sha256']
    check(re.fullmatch('[0-9a-f]{64}', driver), 'missing/invalid driver fingerprint')
    if source.get('pack'):
        check(re.fullmatch('[0-9a-f]{64}', source['pck_sha256']), 'missing/invalid PCK fingerprint')
    # Keep local paths out of the published metadata; retain a cohort identity
    # so an assembly cannot casually mix projects/packs or swap before/after.
    origin = digest(source.get('pck_sha256') or source.get('project') or 'working tree')
    setup = {k: manifest[k] for k in ('seed', 'stage', 'fps', 'resolution')}
    setup['driver_sha256'] = driver
    check(type(setup['seed']) is int and setup['stage'] and setup['fps'] == FPS, 'bad capture setup')
    if 'catalog' in manifest:
        check(sorted(manifest['catalog']) == sorted(GROUP), 'catalog is not the playable review roster')
    log = folder / 'godot.log'
    if log.exists():
        text = log.read_text(encoding='utf-8', errors='replace')
        check('REHEARSAL_OK ' in text and 'ERROR:' not in text, 'unsuccessful capture log')
    movie = folder / 'rehearsal.avi'
    info = probe(movie, decode=True)
    v, a = av(info)
    check(info['format']['format_name'] == 'avi' and v['codec_name'] == 'mjpeg'
          and a['codec_name'].startswith('pcm_'), 'expected Godot MJPEG + PCM AVI')
    for s in (v, a):
        exactly(s, 'start_time', 0)
    exactly(v, 'avg_frame_rate', FPS)
    exactly(v, 'r_frame_rate', FPS)
    frames = int(v['nb_read_frames'])
    rate = int(a['sample_rate'])
    check(frames == int(v['nb_frames']) and ticks(v) * FPS == frames, 'AVI header/decoded frame count mismatch')
    check(rate % FPS == 0 and int(a['nb_frames']) >= frames * (rate // FPS), 'short or non-frame-aligned PCM')
    size = (v['width'], v['height'])
    check(len(setup['resolution']) == 2 and min(*size, *setup['resolution']) > 0, 'invalid dimensions')
    if 'movie_resolution' in manifest:
        check(tuple(manifest['movie_resolution']) == size, 'manifest movie_resolution differs from AVI')
    if 'movie_frames' in manifest:
        check(manifest['movie_frames'] == frames, 'manifest movie_frames differs from decoded AVI')
    rows = manifest['takes']
    check(isinstance(rows, list) and rows, 'empty manifest')
    if source.get('ids'):
        check(sorted(x.strip() for x in source['ids'].split(',')) == sorted(r['id'] for r in rows),
              'requested IDs differ from successful takes')
    previous = -1
    for r in rows:
        key, press, end = r['id'], r['press_draw'], r['end_draw']
        first = r.get('start_draw', max(previous + 1, press - 18))
        check(key in GROUP and all(type(n) is int for n in (first, press, end))
              and previous < first <= press < end < frames, f'{key}: invalid or overlapping take bounds')
        check(all(isinstance(r[k], str) for k in ('main', 'off', 'view')) and r['view'], f'{key}: missing kit/view')
        if r['view'] == 'energy' or source.get('energy_review'):
            check(r['view'] == 'energy' and r['outcome']['verified'] is True and 'start_draw' in r
                  and press <= r['action_end_draw'] <= end - 30, f'{key}: incomplete energy outcome or tail')
            check(press - first >= 18 and any(e['beat'] == 'press' and e['draw'] == press for e in r['samples'])
                  and any(e['beat'] == 'tail' and e['draw'] == end for e in r['samples']),
                  f'{key}: missing preroll, press or final sample')
            paid = r['outcome']['paid_ticks']
            check(all(press <= hit['draw'] <= end and hit['paid'] > 0 for hit in paid),
                  f'{key}: invalid paid-contact evidence')
        for field in ('events', 'samples'):
            check(r[field] and all(isinstance(e['beat'], str) and e['beat'] and type(e['draw']) is int and
                                   max(0, press - (field == 'events')) <= e['draw'] <= end for e in r[field]),
                  f'{key}: missing/out-of-bounds {field}')
        previous = end
        yield Take(movie, r, setup, origin, size, rate, first, press, end)


def inventory(root):
    root = root.resolve(strict=True)
    dirs = [root] if (root / 'manifest.json').is_file() else sorted(d for d in root.iterdir() if d.is_dir())
    all_takes = {}
    for folder in dirs:
        try:
            for take in load(folder):
                key = take.row['id']
                check(key not in all_takes, f'duplicate ID {key} (use a single view)')
                all_takes[key] = take
        except (ValueError, KeyError, TypeError, OSError, StopIteration) as exc:
            raise ValueError(f'{folder}: {exc or "missing stream"}') from exc
    check(all_takes, f'{root}: no completed take directories')
    return all_takes


def describe(key, before, after):
    check(not before.movie.samefile(after.movie), f'{key}: same input on both sides')
    check(before.setup == after.setup and before.size == after.size and before.rate == after.rate,
          f'{key}: capture setup, driver or movie format differs')
    a, b = before.row, after.row
    if b['view'] == 'energy':
        primary = b['outcome'].get('primary_spell', key)
        check(b['outcome'].get('performance_clip') == 'performance/' + primary,
              f"{key}: recorded rig did not play the primary attack's baked clip")
    for k in ('view', 'main', 'off', 'input', 'performed', 'cue_count', 'completed_dose'):
        check(a.get(k) == b.get(k), f'{key}: mismatched {k}')
    # A cue is identified by its beat/index, not the absolute draw/tick or
    # world coordinates at which the live motion produced it.
    def signature(row):
        # A physical receipt can move across a runner cue when a pose changes.
        # Keep cue order and every receipt, not their cross-stream interleave.
        receipts = {'struck_by_caster', 'pier_contact'}
        outcome = row.get('outcome', {})
        return ([(e['beat'], e.get('index')) for e in row['events'] if e['beat'] not in receipts],
                sorted(e['beat'] for e in row['events'] if e['beat'] in receipts),
                [round(hit['paid'], 3) for hit in outcome.get('paid_ticks', [])])
    check(signature(a) == signature(b), f'{key}: event signatures differ: {signature(a)} vs {signature(b)}')
    pre = min(18, before.press - before.first, after.press - after.first)
    lengths = [pre + t.end - t.press + 1 for t in (before, after)]
    # Prefer a shared end (no holds), but never cut off a slower action. If
    # necessary the earlier side rests on its explicitly marked final frame.
    latest = max(pre + t.row.get('action_end_draw', t.end) - t.press + 1 for t in (before, after))
    live = min(max(lengths), max(min(lengths), latest + 30))
    replay = live <= 165
    samples = {s['beat']: s['draw'] for s in b['samples']}
    evidence = b.get('outcome', {})
    # Use a recorded phase: the dressing's channel peak precedes completion.
    if evidence.get('apex_m', 0) > 0.35 and 'apex_draw' in evidence:
        hero = evidence['apex_draw']
    elif b.get('completed_dose'):
        hero = samples['after']
    else:
        hero = next((samples[k] for k in ('flight', 'capped', 'peak', 'after') if k in samples), after.press)
    def receipt(row):
        e = row.get('outcome', {})
        out = {k: e[k] for k in ('verified', 'performance_clip', 'struck', 'launches', 'wall_hits', 'apex_m',
                                 'forward_m', 'landing_tick', 'ward_peak_s', 'ward_absorb', 'healed') if e.get(k)}
        if e.get('paid_ticks'):
            out['paid_damage'] = [x['paid'] for x in e['paid_ticks']]
        return out
    return {'recipe': RECIPE, 'id': key, 'view': a['view'], 'setup': before.setup,
            'origins': [before.source, after.source], 'movie_size': before.size,
            'press_frame': pre, 'live_frames': live, 'replay': replay,
            'frames': live * (3 if replay else 1),
            'still_frame': min(live - 1, max(0, pre + hero - after.press)),
            'receipts': {'before': receipt(a), 'after': receipt(b)},
            'draw_ranges': [[t.press - pre, min(t.press - pre + live - 1, t.end)] for t in (before, after)]}


def plates(tmp, key, desc):
    from PIL import Image, ImageDraw, ImageFont
    fonts = ROOT / 'assets/ui/fonts'
    roman = lambda size: ImageFont.truetype(str(fonts / 'IMFellEnglish-Regular.ttf'), size)
    italic = ImageFont.truetype(str(fonts / 'IMFellEnglish-Italic.ttf'), 22)
    ink, light, gold, muted = '#15191c', '#f3ebdd', '#efc180', '#c2bbae'
    plate = Image.new('RGBA', (W, H), ink)
    pen = ImageDraw.Draw(plate)
    pen.rectangle((0, TOP, W-1, TOP+PANEL_H-1), fill=(0, 0, 0, 0))
    ordinal = list(GROUP).index(key) + 1
    pen.text((18, 6), f'BLOOD CHAMPIONS   /   PERFORMANCE REBUILD     •     {GROUP[key].upper()}', font=roman(17), fill=gold)
    pen.text((17, 29), title(key), font=roman(39), fill=light)
    pen.text((W-18, 48), f'FIELD REVIEW     {ordinal:02d} / {len(GROUP)}', font=roman(21), fill=muted, anchor='rm')
    for x, label, line in [(0, 'PREVIOUS', '#a7aaac'), (PANEL_W + GAP, 'REBUILT', gold)]:
        pen.rectangle((x, TOP-3, x+PANEL_W-1, TOP-1), fill=line)
        pen.text((x+16, TOP+PANEL_H+15), label, font=roman(23), fill=line)
    pen.text((135, TOP+PANEL_H+15), NOTES.get(key, LOOK[GROUP[key]]), font=italic, fill=light)
    pen.text((W-16, TOP+PANEL_H+28), 'LIVE   /   1×     •     After audio', font=roman(23), fill=light, anchor='rm')
    plate.save(tmp / 'plate.png')
    def badge(name, words, width):
        img = Image.new('RGB', (width, 44), ink)
        ImageDraw.Draw(img).text((width-14, 22), words, font=roman(22), fill=gold, anchor='rm')
        img.save(tmp / name)
    badge('slow.png', 'REPLAY   /   ½×     •     Silent', 340)
    badge('held.png', 'TAKE ENDED   /   Frame held', 304)


def encode(tmp, key, before, after, desc):
    plates(tmp, key, desc)
    cmd, graph, lengths = [], [], []
    live = desc['live_frames']
    for i, (t, (start, last)) in enumerate(zip((before, after), desc['draw_ranges'])):
        # Seek to an integer second; then trim by decoded frame/sample number
        # (never ask a decimal -ss or container duration to select a draw).
        cmd += ['-ss', str(start // FPS), '-i', str(t.movie)]
        offset, length = start % FPS, last - start + 1
        lengths.append(length)
        graph.append(f'[{i}:v]trim=start_frame={offset}:end_frame={offset+length},setpts=PTS-STARTPTS,'
                     f'scale={PANEL_W}:{PANEL_H}:force_original_aspect_ratio=decrease:force_divisible_by=2:out_range=tv:out_color_matrix=bt709,'
                     f'pad={PANEL_W + (GAP if i == 0 else 0)}:{PANEL_H}:({PANEL_W}-iw)/2:(oh-ih)/2,'
                     f'format=yuv420p,setsar=1,settb=1/{FPS},setpts=N,tpad=stop_mode=clone:stop={live-length}[p{i}]')
    cmd += ['-i', 'plate.png', '-i', 'slow.png', '-i', 'held.png']
    graph += [f'[p0][p1]hstack,pad={W}:{H}:0:{TOP}[base]', '[base][2:v]overlay[framed]']
    part = 'framed'
    for i, length in enumerate(lengths):
        if length < live:
            graph.append(f"[{part}][4:v]overlay=x={i*(PANEL_W+GAP)+12}:y={TOP+12}:enable='gte(n,{length})'[held{i}]")
            part = f'held{i}'
    if desc['replay']:
        graph += [f'[{part}]split[normal][again]',
                  f'[again]settb=1/{FPS},setpts=2*N,tpad=stop_mode=clone:stop=4,fps={FPS},'
                  f'trim=end_frame={live*2},setpts=N/({FPS}*TB)[twice]',
                  f'[twice][3:v]overlay=x=W-w:y={TOP+PANEL_H+6}[replay]',
                  f'[normal][replay]concat=n=2:v=1:a=0,settb=1/{FPS},setpts=N[out]']
        part = 'out'
    unit = after.rate // FPS
    start = desc['draw_ranges'][1][0] % FPS * unit
    # Only the after take at original speed; silence begins exactly at its
    # last frame. In particular do not stretch a sword hit into the replay.
    graph.append(f'[1:a]atrim=start_sample={start}:end_sample={start+lengths[1]*unit},asetpts=PTS-STARTPTS,'
                 f'aresample={RATE},apad=whole_len={desc["frames"]*(RATE//FPS)}[audio]')
    ffmpeg([*cmd, '-filter_complex_threads', '2', '-filter_complex', ';'.join(graph), '-map', f'[{part}]',
            '-map', '[audio]', '-c:v', 'libx264', '-threads:v', '3', '-pix_fmt', 'yuv420p', '-preset', 'veryfast', '-crf', '21',
            '-frames:v', str(desc['frames']),
            '-color_range', 'tv', '-colorspace', 'bt709', '-color_primaries', 'bt709', '-color_trc', 'bt709',
            '-bf', '0', '-r', str(FPS), '-g', '60', '-c:a', 'aac', '-ar', str(RATE), '-ac', '2', '-b:a', '128k',
            '-metadata', 'title=' + title(key), '-metadata', 'comment=' + json.dumps(desc, separators=(',', ':')),
            '-video_track_timescale', '60000', '-movie_timescale', '60000', '-movflags', '+faststart', f'{key}.mp4'], tmp)


def verify_movie(info, frames):
    v, a = av(info)
    check(v['codec_name'] == 'h264' and v['pix_fmt'] == 'yuv420p' and (v['width'], v['height']) == (W, H)
          and a['codec_name'] == 'aac' and int(a['sample_rate']) == RATE and a['channels'] == 2,
          'unexpected delivery format')
    exactly(v, 'avg_frame_rate', FPS)
    check(int(v['nb_frames']) == frames and ticks(v) * FPS == frames, 'picture length differs from edit')
    # The MP4 movie header/edit list can round audio duration to milliseconds.
    check(abs(ticks(a) - Fraction(frames, FPS)) <= Fraction(1, 1000), 'soundtrack length differs from edit')


def inspect_cut(path):
    info = probe(path, decode=True)
    desc = json.loads(info['format']['tags']['comment'])
    key = path.stem
    check(desc['recipe'] == RECIPE and desc['id'] == key and key in GROUP, f'{path}: wrong cut/recipe')
    live, count = desc['live_frames'], desc['frames']
    check(0 <= desc['press_frame'] < live and live * (3 if desc['replay'] else 1) == count, f'{key}: bad timeline')
    verify_movie(info, count)
    check(int(av(info)[0]['nb_read_frames']) == count, f'{key}: missing decoded pictures')
    return desc


def publish(src, dst):
    try:
        src.replace(dst)
    except OSError as exc:
        if exc.errno != errno.EXDEV:
            raise
        # --out may be on a different drive; never expose a partial MP4.
        with tempfile.NamedTemporaryFile(dir=dst.parent, delete=False) as f:
            staging = Path(f.name)
        try:
            shutil.copyfile(src, staging)
            staging.replace(dst)
        finally:
            staging.unlink(missing_ok=True)


def poster(tmp, movie, desc, dest):
    """One actual paired picture at a documented frame of the 1x play."""
    dest.mkdir(parents=True, exist_ok=True)
    key = desc['id']
    frame = desc['still_frame']
    ffmpeg(['-i', str(movie), '-vf', f'select=eq(n\\,{frame})', '-frames:v', '1',
            '-c:v', 'libwebp', '-quality', '84', '-threads', '1', key + '.webp'], tmp)
    publish(tmp / (key + '.webp'), dest / (key + '.webp'))


def assemble(tmp, media, cutdir):
    files = {p.stem for p in cutdir.glob('*.mp4')}
    check(files == GROUP.keys(), f'assembly roster differs: {sorted(files ^ GROUP.keys())}')
    entries, chapters, playlist = [], [';FFMETADATA1', 'title=Blood Champions | Performed actions'], ['ffconcat version 1.0']
    cursor, cohort = 0, None
    # Use only controlled relative filenames in ffconcat and ffmetadata. No
    # filter expressions containing drive letters, shell quotes or font paths.
    with (tmp / 'track.pcm').open('wb') as pcm:
        for key in GROUP:
            path = cutdir / f'{key}.mp4'
            d = inspect_cut(path)
            poster(tmp, path, d, media / CUTS / 'stills')
            # A picked-up camera angle may use a revised director. Each
            # chapter already requires identical director hashes ON BOTH
            # SIDES; preserve that digest per shot rather than discarding
            # approved footage. Game sources, stage and timing stay common.
            scene = {k: v for k, v in d['setup'].items() if k != 'driver_sha256'}
            context = (scene, d['view'], d['origins'], d['movie_size'])
            check(cohort in (None, context), f'{key}: mixed captures in assembly')
            cohort = context
            # For --assemble the originals are in media, not in the scratch dir.
            local = tmp / path.name
            if path != local:
                try:
                    local.hardlink_to(path)
                except OSError:
                    shutil.copyfile(path, local)
            count = d['frames']
            samples = count * (RATE // FPS)
            pos = pcm.tell()
            ffmpeg(['-i', path.name, '-map', '0:a:0', '-af', f'atrim=end_sample={samples}',
                    '-c:a', 'pcm_s16le', '-f', 's16le', 'pipe:1'], tmp, pcm)
            check(pcm.tell()-pos == samples*4, f'{key}: short decoded AAC')
            end = cursor + count
            # ffconcat uses microseconds. Round absolute boundaries, not each
            # duration independently (55 small rounding errors can cost a PTS).
            us = round(end * 1_000_000 / FPS) - round(cursor * 1_000_000 / FPS)
            playlist.extend([f"file '{path.name}'", f'duration {us / 1_000_000:.6f}'])
            chapters += ['[CHAPTER]', 'TIMEBASE=1/60', f'START={cursor}', f'END={end}', f'title={title(key)}']
            entries.append({'id': key, 'title': title(key), 'group': GROUP[key], 'file': CUTS + '/' + path.name,
                            'driver_sha256': d['setup']['driver_sha256'],
                            'start_frame': cursor, 'end_frame_exclusive': end, 'seek_s': round(cursor/FPS, 6),
                            'still': CUTS + '/stills/' + key + '.webp',
                            'still_frame': cursor + d['still_frame'], 'receipts': d['receipts'],
                            'press_frame': cursor + d['press_frame'],
                            'replay_frame': cursor + d['live_frames'] if d['replay'] else None})
            cursor = end
    for name, lines in [('cuts.ffconcat', playlist), ('chapters.ffmeta', chapters)]:
        (tmp / name).write_bytes(('\n'.join(lines) + '\n').encode())
    ffmpeg(['-f', 'concat', '-safe', '1', '-i', 'cuts.ffconcat', '-f', 's16le', '-ar', str(RATE),
            '-ac', '2', '-i', 'track.pcm', '-f', 'ffmetadata', '-i', 'chapters.ffmeta', '-map', '0:v:0',
            '-map', '1:a:0', '-map_metadata', '2', '-map_chapters', '2', '-c:v', 'copy', '-c:a', 'aac',
            '-b:a', '128k', '-video_track_timescale', '60000', '-movie_timescale', '60000', '-movflags', '+faststart', MASTER], tmp)
    info = probe(tmp / MASTER)
    verify_movie(info, cursor)
    check(len(info['chapters']) == len(entries), 'master chapter count mismatch')
    for chapter, entry in zip(info['chapters'], entries):
        check(chapter['tags']['title'] == entry['title'] and
              all(abs(int(chapter[k]) * Fraction(chapter['time_base']) - Fraction(entry[field], FPS)) <= Fraction(1,1000)
                  for k, field in [('start', 'start_frame'), ('end', 'end_frame_exclusive')]),
              f"{entry['id']}: master chapter does not agree with frame index")
    index = {'file': MASTER, 'fps': FPS, 'frames': cursor, 'duration_s': round(cursor/FPS, 6),
             'capture': cohort[0], 'view': cohort[1], 'chapters': entries}
    index_name = f'{CUTS}.json'
    (tmp / index_name).write_text(json.dumps(index, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    dest = media / CUTS
    if cutdir != dest:
        dest.mkdir(parents=True, exist_ok=True)
        check(not ({p.stem for p in dest.glob('*.mp4')} - GROUP.keys()), f'{dest}: contains unrecognized cuts')
        for key in GROUP:
            publish(cutdir / f'{key}.mp4', dest / f'{key}.mp4')
    publish(tmp / MASTER, media / MASTER)
    publish(tmp / index_name, media / index_name)
    print(f'{media / MASTER}   |   {len(entries)} chapters, {cursor} frames, {cursor/FPS:.3f} s')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('before', nargs='?', type=Path)
    parser.add_argument('after', nargs='?', type=Path)
    parser.add_argument('--out', type=Path, default=ROOT/'media', help='delivery root (default: media)')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--only', choices=GROUP, metavar='ID', help='publish one cut, not the master or index')
    mode.add_argument('--assemble', action='store_true', help='assemble existing cuts; needs no source AVIs or Pillow')
    args = parser.parse_args()
    if (args.assemble and (args.before or args.after)) or (not args.assemble and not (args.before and args.after)):
        parser.error('supply BEFORE AFTER to edit, or --assemble without source directories')
    media = args.out.resolve()
    runtime = ROOT / '.runtime/ability-energy/edit'
    runtime.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=runtime) as scratch:
        tmp = Path(scratch)
        dest = media / CUTS
        if args.assemble:
            assemble(tmp, media, dest)
            return
        before, after = inventory(args.before), inventory(args.after)
        check(before.keys() == after.keys(), f'unpaired IDs: {sorted(before.keys() ^ after.keys())}')
        if args.only:
            check(args.only in before, f'no matched {args.only} take')
        else:
            check(before.keys() == GROUP.keys(), f'missing IDs: {sorted(GROUP.keys() - before.keys())}')
        cuts = {key: describe(key, before[key], after[key]) for key in GROUP if key in before}
        for key, d in cuts.items():
            if args.only and args.only != key:
                continue
            print(f'Editing {key}', flush=True)
            encode(tmp, key, before[key], after[key], d)
        if args.only:
            name = f'{args.only}.mp4'
            inspect_cut(tmp / name)
            dest.mkdir(parents=True, exist_ok=True)
            publish(tmp / name, dest / name)
            poster(tmp, dest / name, cuts[args.only], dest / 'stills')
            print(dest / name)
        else:
            assemble(tmp, media, tmp)


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, StopIteration, ImportError) as error:
        raise SystemExit(f'Energy review: {error}') from None
