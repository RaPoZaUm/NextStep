# Next Step: Quest Planner

A UE4SS Lua mod for **The Blood of Dawnwalker**, by **RaPoZaUm**.

The Blood of Dawnwalker gives you a fixed number of days, and every quest step costs time.
Next Step helps you decide what to do next. It adds a planner menu built from the game's own UI
pieces, and it never changes your game.

- **Planner menu (F6):** the game pauses while it is open. It has four pages.
  - **Today:** your recommended next steps in suggested route order, with each step's time cost and
    how many of them fit in what is left of the day or night.
  - **Quests:** your active quests grouped by region. Quests you have not found yet are listed
    dimmed under their region, with where to find them. A count per region shows how many are still
    out there. Left / Right filters by Main, Side, Activities and Court.
  - **Time-sensitive:** missable steps, timers, "wait a day" steps and day or night locks.
  - **Court:** Brencis's court, with each lord shown as Alive or Defeated and their activities.
  - **Details pane:** the current step, the game's own description, time cost, day or night,
    a spoiler-free **pointer**, and a **spoiler** with the exact steps, hidden until you press the
    spoiler button.
- **Journal extras:**
  - the coronation counter also shows the remaining time in segments
  - court quests get their lord's tag, e.g. [Bakir] or [Ambrus, defeated]
  - missable quests are marked (missable)
  - "wait a day" steps are marked (waiting)
- **Quest dump file:** your whole journal as `latest.json` and `latest.csv` (day, time, level,
  infamy, court status, every quest and its current steps with time cost). Written when you open the
  planner, after a save loads, and on F8. Hand it to an AI assistant or a spreadsheet if you like.

> **Download:** grab the latest zip from the [Releases](https://github.com/RaPoZaUm/NextStep/releases) page.
> The `NextStep/` folder in this repo is the mod itself; it goes in `Dawnwalker\Binaries\Win64\ue4ss\Mods\`.
> **Branch `2.0-dev`** is where new work lands before a release; `main` matches the latest release.

## Requirements

- The Blood of Dawnwalker (Steam), tested on Update 1.2.
- **UE4SS** for Dawnwalker (tested with v3.0.1).
- Optional: **Dawnwalker Mod Menu** (Mod Settings Menu), to change the options in game.

## Install

- **Vortex:** install and deploy as usual.
- **Manual:** extract the archive into the game folder, the one that contains `Dawnwalker`. You
  should end up with
  `Dawnwalker\Binaries\Win64\ue4ss\Mods\NextStep\Scripts\main.lua` and `enabled.txt` next to
  `Scripts`.

Then start the game and load a save.

**Updating from 1.x:** the Recommended Next tracker line and the pop-up are gone; the F6 planner
replaces both. Your settings are kept, and new settings are added with their defaults.

## Controls

| What | Keyboard | Xbox | PlayStation |
|---|---|---|---|
| Open / close the planner | **F6** (Backspace also closes) | B closes | Circle closes |
| Change page | Q / E | LB / RB | L1 / R1 |
| Choose a row | Up / Down | D-pad | D-pad |
| Filter (Quests page) | Left / Right | D-pad Left / Right | D-pad Left / Right |
| Show the spoiler | R | Y | Triangle |
| Write the dump file now | F8 | | |

The planner shows the button names of the device you are using. A controller button to open it can
be set in `Scripts\config.lua` (`MenuGamepadButton`, off by default).

Output files are in `%LOCALAPPDATA%\Dawnwalker\Saved\QuestDump\`: `latest.json`, `latest.csv`, and
`history\` with a timestamped copy per dump.

## Settings

**In game:** Mod Settings → **Next Step**. Changes apply when you press Apply, with no restart.

- **On Screen:**
  - Pause While the Menu Is Open
  - Spoiler Pointers: Off / Press to Reveal / Always Show
  - Show Unfound Quests: Off / Up to My Progress / All. *Up to My Progress* only lists quests up to
    the furthest part of the suggested route you have reached, so later quests and endings are not
    spoiled by name.
  - Journal Extras
- **Recommendations:**
  - Skip Defeated Lords' Activities
  - Include Small Activities (shrines, banners, treasure maps, circles, wisps)
  - Missable Warnings
- **Quest Dump File:**
  - Dump After Loading a Save
  - Background Refresh (0 = off, the default; up to 120 s)
  - History Copies to Keep
  - Also Write CSV

**Without the menu:** edit `Mods\NextStep\config.ini`. It's created on first start.

**Hotkeys and advanced options:** edit `Mods\NextStep\Scripts\config.lua`, then restart the game.
F5 and F9 are the game's quicksave and quickload; the mod refuses to bind them.

## Uninstall or disable

- **Disable:** delete `Mods\NextStep\enabled.txt`, or disable the mod in Vortex.
- **Remove:** delete the `Mods\NextStep` folder.

The mod changes nothing else and never touches your saves.

## Is it safe?

- The mod is **read-only toward the game**: it reads quest, time, level and court data, calls only
  "get" functions, and never changes quests, time, your character or your saves. It pauses the game
  while the planner is open, the same way the pause menu does.
- **What it does change:** what you see. It draws the planner and adds a few words to journal labels.
- **Performance:** no per-frame work and no background timer by default. The planner is built when
  you open it.

## Known limitations

- **Pointers and spoilers are being written.** Quests without one show a short route tip instead.
  All texts are drafted from public guides and are being checked in game.
- **Waiting steps** ("Give Lacra a day") are flagged, but the exact time left isn't shown. The game
  keeps that timer where mods can't read it.
- **Recommendations** use a suggested route order and simple rules, not a full strategy. Story
  choices are up to you.
- **Language:** quests are matched in any game language, but the pointers, spoilers and route tips
  are in English, and step-specific pointers only appear with the game in English.

## Development

| Folder | What |
|---|---|
| `NextStep/` | the mod as installed: `Scripts/main.lua` (data, dump, journal extras), `Scripts/menu.lua` (F6 planner), `Scripts/route.lua` (generated route table), `mod_settings.ini` |
| `route/` | `route.csv` (one row per quest: order, region, warnings, tips, pointers, find texts), `steps.csv` (step-specific pointers), `SOURCES.md`, `TO_LOOK_UP.md` (rows still to verify) |
| `tools/` | `route_to_lua.py` (route.csv + steps.csv to route.lua), `check_drafts.py` (length and format check for new pointer texts), `lua_blockcheck.py` (quick Lua structure check) |

After editing `route/route.csv` or `route/steps.csv`:

```
python -I tools/route_to_lua.py route NextStep/Scripts/route.lua
python -I tools/lua_blockcheck.py NextStep/Scripts/route.lua
```

**Quest help coverage (2.0.0):** 203 quests in the route table. 30 journal steps have a pointer and
spoiler (`steps.csv`), 64 quests have a "where to find it" text, the rest show the route tip.
All drafted texts carry a `check` note until verified in game. Corrections are welcome as issues
or pull requests: please write in your own words and name your source.

## Credits

- **Mod:** RaPoZaUm.
- **Made with generative AI:** much of the code, the game research, the route and quest-help
  research and the documentation were produced with Claude, an AI assistant by Anthropic. RaPoZaUm
  directed the design, tested every version in game and decided what shipped.
- **Route order, missable warnings, tips, pointers and spoilers:** compiled from public guides and
  written in our own words. No guide text is copied. Thanks to PowerPyx (https://www.powerpyx.com),
  Vandal (https://vandal.elespanol.com), DTGRE (https://www.dtgre.com), and the other guide sites
  listed in `route/SOURCES.md` in the GitHub repo.
- **Mod Settings Menu integration** uses the API file (`dmm_api.lua`) from Dawnwalker Mod Menu's
  integration kit.
- **UE4SS team:** for the scripting framework.

## Changelog

**2.0.0:**
- New F6 planner menu (Today, Quests, Time-sensitive, Court) with a details pane; the game pauses
  while it is open. Replaces the Recommended Next tracker line and the pop-up.
- Spoiler-free pointers and hidden spoilers per quest, and "where to find it" for quests you have
  not found yet (setting: Show Unfound Quests).
- Button labels follow your device (keyboard, Xbox, PlayStation).
- Court page shows lords as Alive or Defeated; defeated lords' activities are greyed out.
- Quests are matched by their internal path, so the route data works in every game language.
- The quest file is written when the planner opens; the background refresh is off by default.

**1.0.0:** first public release.
- Recommended Next tracker line, F6 summary pop-up, journal extras, quest dump file.
- Mod Settings Menu support.
