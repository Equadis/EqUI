# EqUI

Unit frames, nameplates, action bars, buffs, tooltip, character panel and
the shared settings framework (`/eq`). Successor to Equadis' Classic Overhaul.

The family: **EqUI** (this), **EqDB** (item/loot database and API), **EqTweaks**
(quality-of-life and automation), **EqMaps** (world map and minimap). EqDB and
EqTweaks need EqUI; EqMaps works alone and uses EqDB when it is there.

`EqUI` is the framework as well as the UI: it owns the namespace, the profile
store, the settings panel, edit mode and the combat-log parser. EqTweaks and EqDB
register their modules into it, and their pages appear in the same panel.

## Moving over from Classic Overhaul

1. Close WoW.
2. `python Interface\AddOns\EqUI\migrate_settings.py` shows what it would copy;
   add `--apply` to do it. It copies each old saved-variables file to its new
   name and never overwrites or changes anything.
3. Delete `EquadisClassicOverhaul` and `OpenMap-Octo` from `Interface\AddOns`.
   Keybindings keep their names, so they survive.

`EquadisClassicOverhaulDB` is still declared by EqUI so the copied file loads;
EqUI adopts it as `EqUIDB` on first login and says so in chat.

## Development

`luajit tests/run.lua` boots all three Lua addons into a fake client (about
6,300 checks). `EQ_ADDONS=EqUI,EqTweaks EQ_PARTIAL=1 luajit tests/run.lua`
boots a subset. `EQ_LEGACY=<EqUI.lua from the migration>` boots a real saved
profile.
