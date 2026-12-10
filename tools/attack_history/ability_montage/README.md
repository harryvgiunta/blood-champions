# Ability history montage

Builds `.runtime/attack-history-review/ability-montage/player-ability-history.mp4`: every player ability,
up to 3 versions across git history, with each version's description, animation, source commit/build and a timeline.

Inputs are the performed historical captures already in `.runtime/attack-history-review/captures/final/`
(`legacy-spells-git-*` = exact commits, `legacy-spells-pack-dist-windows-*` = exported builds).

```
python tools/attack_history/ability_montage/inventory.py   # -> work/takes.json
python tools/attack_history/ability_montage/select.py      # -> work/plan.json (<=3 versions/ability)
python tools/attack_history/ability_montage/render.py      # -> clips/*.mp4, concat.txt, chapters.ffmeta
cd .runtime/attack-history-review/ability-montage
ffmpeg -f concat -safe 0 -i concat.txt -i chapters.ffmeta -map 0 -map_metadata 1 -map_chapters 1 -c copy -movflags +faststart player-ability-history.mp4
python tools/attack_history/ability_montage/verify.py      # contact sheets for review
```

Selection: versions = runs of identical (animation, description) in chronological order. Picks the earliest
recording, the HEAD recording, and the most distinct in-between era (or the start of HEAD's era to show VFX
revisions). Exact commits are preferred over builds within 6h. `DUPES` in select.py lists pairs that were
side-by-side verified as visually identical and dropped. Night-arena (Nov) footage is gamma-lifted and labelled.
