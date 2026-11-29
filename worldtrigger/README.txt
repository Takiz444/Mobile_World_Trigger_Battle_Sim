Trion Tactics (World Trigger battle simulator) - IMAGE DRAFTS, REFERENCE ONLY
==========================================================================
Not final art. Folder: Downloads\taiki\worldtrigger. Nothing in here is wired into the game yet.
Live, editable source: Claude Design canvas "Trion Tactics: Mobile pre-battle UI"
  https://claude.ai/artifact/WrqMd5eZyw4rh33LszqfGd
Snapshot taken 2026-11-29. If the canvas changes, these files do not update.

screens/phone/   390 x 844 portrait mockups, exported at 2x
screens/tablet/  1194 x 834 landscape (iPad / desktop) mockups, exported at 2x
art/             icon sheet + the three battle themes (Night Ops, Dusk Raid, Daylight Drill)
maps/            3D top-down Akihabara-style map renders (night / dusk / day), 1600 x 1000
                 map_scene_source_threejs.html = the three.js scene that produced them
                 (serve the folder over http with three.js 0.160 in ./node_modules to re-render)
icons/triggers/  64 x 64 trigger icons, named <category>_<trigger>.svg
                 *_NEW.svg = drafted this round, trion costs not set yet
icons/hud/       24 x 24 HUD and menu icons (stroke #C9D4E6)

Rules used in the drafts
- Units are named Unit 1 / 2 / 3 by default.
- Unit color = trigger category with the most equipped triggers, Utility excluded
  (tie -> more trion spent in that category). Utility-only units are grey.
  Attacker #FF8A65, Shooter #FFC857, Sniper #B39DFF, Utility #5CC8FF.

Placeholders: match stats, match ID, rank points, talent formulas, new trigger costs.
The map is an original approximation of Akihabara, not real street data.
