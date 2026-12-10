"""Pick <=3 versions per player ability from performed historical takes."""
import json, os, re, subprocess, datetime, collections
from pathlib import Path

HERE = Path(r"C:\tmp\ironwood\blood_champions") / ".runtime/attack-history-review/ability-montage/work"; HERE.mkdir(parents=True, exist_ok=True)
ROOT = Path(r"C:\tmp\ironwood\blood_champions")
T = json.load(open(HERE / "takes.json", encoding="utf-8"))

PROCS = {"arc", "blast", "bleed", "bomb", "chain", "crit", "double", "gold", "heal", "kill", "nova",
         "shockwave", "spike", "splash", "whirlwind", "wound", "zone"}

log = subprocess.run(["git", "-C", str(ROOT), "log", "--format=%H|%cI|%s"], capture_output=True, text=True, encoding="utf-8").stdout
COMMITS = []
for line in log.strip().splitlines():
    h, d, s = line.split("|", 2)
    COMMITS.append({"commit": h, "date": d, "subject": s})
HEAD = COMMITS[0]["commit"]
def commit_by_prefix(p):
    return next((c for c in COMMITS if c["commit"].startswith(p)), None)

def to_dt(s):
    return datetime.datetime.fromisoformat(s).astimezone(datetime.timezone.utc)

def enrich(t):
    """Attach when/label/kind; return None for takes we will not use."""
    if t["start"] is None or t["end"] is None or not t["media_exists"] or t["errors"] or not t["description"]:
        return None
    g = t["group"]
    m = re.match(r"legacy-spells-git-([0-9a-f]{12})$", g)
    if m:
        c = commit_by_prefix(m.group(1))
        if not c: return None
        t = dict(t, kind="commit", when=to_dt(c["date"]), commit=c["commit"], subject=c["subject"])
        return t
    m = re.match(r"legacy-spells-pack-dist-windows-(?:(.+)-)?Blood-Champions\.pck$", g)
    if m and t.get("pack") and os.path.exists(t["pack"]):
        when = datetime.datetime.fromtimestamp(os.path.getmtime(t["pack"]), datetime.timezone.utc)
        prev = next((c for c in COMMITS if to_dt(c["date"]) <= when), None)
        name = m.group(1) or "release"
        return dict(t, kind="build", when=when, build=name, after_commit=prev and prev["commit"],
                    after_subject=prev and prev["subject"])
    return None

usable = collections.defaultdict(list)
for t in T:
    if not t["id"] or "." in t["id"] or t["id"] in PROCS:
        continue
    e = enrich(t)
    if e: usable[t["id"]].append(e)

def sig(t):
    return (t["animation"], t["description"])

plan = []
for aid in sorted(usable):
    ts = sorted(usable[aid], key=lambda t: (t["when"], t["kind"] != "commit"))
    # one take per distinct source (drop dup same commit)
    seen, uniq = set(), []
    for t in ts:
        k = (t["group"])
        if k in seen: continue
        seen.add(k); uniq.append(t)
    eras = []
    for t in uniq:
        if not eras or sig(eras[-1][-1]) != sig(t):
            eras.append([t])
        else:
            eras[-1].append(t)
    head = next((t for t in reversed(uniq) if t["kind"] == "commit" and t["commit"] == HEAD), uniq[-1])
    def rep(era):
        # Prefer an exact git commit over a packaged build when both show this version within 6 hours.
        c = next((t for t in era if t["kind"] == "commit"), None)
        if c is not None and (c["when"] - era[0]["when"]).total_seconds() <= 6 * 3600:
            return c
        return era[0]
    first = rep(eras[0])
    picks = [first]
    middles = [rep(e) for e in eras[1:] if rep(e) is not head]
    head_era = next(e for e in eras if head in e)
    if middles:
        def score(t):
            s = 0
            if t["animation"] not in (first["animation"], head["animation"]): s += 4
            if t["description"] not in (first["description"], head["description"]): s += 2
            if t["animation"] != first["animation"]: s += 1
            return s
        best = max(middles, key=lambda t: (score(t), -abs((t["when"] - first["when"]).total_seconds() - (head["when"] - t["when"]).total_seconds())))
        picks.append(best)
    elif rep(head_era) is not head and rep(head_era) is not first:
        picks.append(rep(head_era))
    if head is not first:
        picks.append(head)
    picks = sorted({id(p): p for p in picks}.values(), key=lambda t: t["when"])[:3]
    plan.append({"id": aid, "name": head["name"], "eras": len(eras), "sources": len(uniq),
                 "versions": [{k: (v.isoformat() if isinstance(v, datetime.datetime) else v) for k, v in p.items()
                               if k not in ("script_hashes", "visual_hashes")} for p in picks]})

# Visually verified near-duplicates (side-by-side contact sheets): same animation, text and look.
# Drop the earlier of the pair; the survivor records how far back the look already existed.
DUPES = {("belfry_bolt", 2), ("cinder_lance", 2), ("barrage", 2), ("rain_of_ash", 2), ("moth_stitch", 2), ("twin_nock", 1)}
for a in plan:
    keep = []
    for i, v in enumerate(a["versions"], 1):
        if (a["id"], i) in DUPES:
            nxt = a["versions"][i]
            nxt["same_look_since"] = v["when"]
            continue
        keep.append(v)
    a["versions"] = keep

json.dump(plan, open(HERE / "plan.json", "w", encoding="utf-8"), indent=1)
total = 0
for a in plan:
    vs = a["versions"]; total += len(vs)
    lab = " | ".join(f"{v['when'][:10]} {v['kind'][0]}:{(v.get('commit') or v.get('build'))[:12]} {v['animation']}" for v in vs)
    print(f"{a['id']:16s} eras={a['eras']} src={a['sources']:2d} -> {lab}")
print("abilities", len(plan), "clips", total)
