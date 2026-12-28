# Meteors and Comets

Approved 2026-12-28, with the hanging comet.

**Why:** give people a reason to look up at the HD skies, which are lovely but do not move.

## What it does

A **Meteors and Comets** section. Both toggles are Off by default, like Moon and Rainbows.

| Setting | Default | Range |
|---|---|---|
| Meteors | Off | |
| Meteor Frequency | 2 a minute | 0 to 30 |
| Meteor Brightness | 1 | 0 to 2 |
| Comets | Off | |
| Comet Chance | 15% of nights | 0 to 100 |
| Comet Brightness | 1 | 0 to 2 |

- **Meteors:** quick streaks with a fading tail, about a second long. Most are faint, a few are bright with a hint of
  green or orange, and now and then several come close together from the same direction. Each player sees their own.
- **Comet:** a soft blue-white head with a long tail, hanging in one part of the sky and drifting slowly. Fades in at dusk
  and out at dawn. Worked out from the world and the night, so everyone with the mod and the same Comet Chance sees the
  same one, without the server having the mod.
- Only at night, never in dungeons or dark places, faded out in rain, mist and storms. Clouds, hills and trees pass in front.

**Not included:** sound, impacts, loot, messages, any effect on gameplay.

**Constraints:** no measurable frame-rate cost. Released as 1.1.0. All 9 languages.

## Approaches

1. **Small quads placed by the shader, drawn right after the skybox (chosen).** Behind the clouds and the land as the moon
   is, and only the pixels of the streak are shaded.
2. A mesh following the camera, as the rainbow is: no new shader, but it draws in front of the clouds.
3. A full-screen pass, as the moon is: shades the whole sky for a few pixels of meteor.

## Builder's calls

- The comet keeps to the half of the sky the moon does not cross, 22 to 45 degrees up.
- Its tail points away from where the sun is at midnight, so it does not swing round during the night.
- A little over half of the meteors start near where the player is facing, or most would fall behind them unseen.
