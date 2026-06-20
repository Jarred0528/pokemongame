# Art Style Guide — HD Hoenn Starters

This guide governs all creature art for the game: the goal is **HD renditions of the
Pokémon Emerald (GBA) designs** — faithful palettes and silhouettes, redrawn at high
resolution with clean shapes, not upscaled pixel art.

## Canvas & delivery

| Property | Value |
|---|---|
| Canvas | 256 × 256 (battle/overworld shared) |
| Format | SVG preferred (Godot imports natively as Texture2D); 1024² PNG acceptable |
| File location | `assets/sprites/species/<name>.svg` |
| Hookup | `SpeciesData.sprite_texture` in `resources/species/<name>.tres` — replacing a file requires **zero code changes** |
| Display | Billboarded `Sprite3D`, `pixel_size 0.006` (≈1.5 world units tall in battle) |

The creature must fill 80–90% of canvas height, feet at the bottom edge,
horizontally centered. On screen it reads at roughly **64–120 px**, so favor
chunky shapes over fine detail.

## Rendering rules

1. **Emerald palette fidelity.** Sample colors from the Emerald front sprites
   (exact swatches are in each species doc). Do not modernize hues.
2. **Outline.** Dark colored outline (a near-black shade of the local hue, not
   pure black), equivalent to ~2 px at 256². Outline every major form.
3. **Cel shading, one step.** Flat fills plus exactly one darker shadow step
   (~18% darker, hue-shifted slightly toward blue). No gradients, no airbrush.
4. **Light direction: upper-left**, matching the scene's `DirectionalLight3D`
   (shadows fall lower-right).
5. **Pose.** 3/4 front view, weight centered, idle-neutral. The same texture is
   used for both battle sides (billboard), so avoid strongly lateral poses.
6. **Silhouette first.** Each species must be identifiable from its filled
   silhouette alone. The species docs call out the signature shapes to exaggerate.
7. **Eyes read at distance.** Eyes are the focal point at small sizes — keep them
   proportionally large with a white catch-light.

## Animation hooks (procedural — no sprite sheets needed)

All motion is done in engine by tweening the Sprite3D; one static texture per
species is sufficient. The code animates:

| Hook | What the code does | Art requirement |
|---|---|---|
| Summon pop | scale 0 → 1.22 → 1.0 (`play_summon_anim`) | none |
| Idle | (none yet — future: gentle bob) | feet anchored at bottom edge |
| Windup pulse | scale pulse + bright modulate (`_play_windup`) | tolerate over-brightening |
| Hit flinch | red modulate + squash 1.3×/0.68× (`_trigger_hit_feedback`) | none |
| Parry flash | cyan modulate + scale punch (`trigger_parry_flash`) | none |
| Faint | grey modulate, fade + sink (`play_faint_anim`) | none |
| Invulnerable | alpha pulse 0.42–0.84 | clean alpha edges (no soft glow halos) |

Because flashes are done via `modulate`, **keep texture backgrounds fully
transparent** — stray semi-opaque pixels will flash visibly.

## Evolution-line continuity

Each line keeps its anchor color and a signature motif across all three stages
(detailed per species): Treecko line = leaf shapes + red belly accent; Torchic
line = yellow flame crest; Mudkip line = orange gills + pale fins. Stage 1 → 3
should read as the same creature growing more angular and upright.
