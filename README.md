# Next Step: Recommended Next Step and Quest Planner

A UE4SS Lua mod for **The Blood of Dawnwalker**, by **RaPoZaUm**.

The Blood of Dawnwalker gives you a fixed number of days, and every quest step costs time.
Next Step helps you decide what to do next. It works through the game's own interface and
never changes your game.

- **Recommended Next line:** an extra line under the quest tracker (top right), e.g.
  *Next: Help the sanzhani · Letters to Lunka*. It shows the best next step that isn't the quest
  you're tracking. It follows a suggested play order built from public route guides, skips steps
  you can't do in the current day/night phase, and skips activities of lords you've already
  defeated.
- **Summary pop-up (F6):**
  - day, time segment, segments left in this phase, days until the coronation
  - the top recommended steps with their time cost
  - steps that are waiting on a timer
  - a warning when an active quest is missable
- **Journal extras:**
  - the coronation counter also shows the remaining time in segments
  - court quests get their lord's tag, e.g. [Bakir] or [Ambrus, defeated]
  - missable quests are marked (missable)
  - "wait a day" steps are marked (waiting)
- **Quest dump file (F8, and automatically after loading a save):** your whole journal as
  `latest.json` and `latest.csv`. It holds the day, time, level, infamy, court status, every quest
  with status and category, and the current objectives with time cost and day/night requirement.
  Hand it to an AI assistant or a spreadsheet to plan your playthrough.

> **Download:** grab `NextStep-1.0.0.zip` from the [Releases](https://github.com/RaPoZaUm/NextStep/releases) page.
> The `NextStep/` folder in this repo is the mod itself; it goes in `Dawnwalker\Binaries\Win64\ue4ss\Mods\`.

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

## Use

| What | How |
|---|---|
| Summary pop-up | **F6** |
| Write the dump file now | **F8** (also automatic after loading a save) |
| Recommended Next line | always on, under the quest tracker |
| Journal extras | open the journal |

Output files are in `%LOCALAPPDATA%\Dawnwalker\Saved\QuestDump\`:
- `latest.json`
- `latest.csv`
- `history\`, with a timestamped copy per dump

## Settings

**In game:** Mod Settings → **Next Step**. Changes apply when you press Apply, with no restart.

- **On Screen:**
  - Recommended Next line
  - Journal extras
  - Summary pop-up and how long it stays (3–20 s)
- **Recommendations:**
  - skip defeated lords' activities
  - include small activities (shrines, banners, treasure maps)
  - missable warnings
- **Quest Dump File:**
  - dump after loading a save
  - background refresh (0–120 s)
  - history copies to keep
  - also write CSV

**Without the menu:** edit `Mods\NextStep\config.ini`. It's created on first start.

**Hotkeys and advanced options:** edit `Mods\NextStep\Scripts\config.lua`. Restart the game
afterwards.

- **F5 and F9:** the game uses them for quicksave and quickload, and the mod refuses to bind them.
- **Controller button for the pop-up:** set `ToastGamepadButton`. It's off by default.

## Uninstall or disable

- **Disable:** delete `Mods\NextStep\enabled.txt`, or disable the mod in Vortex.
- **Remove:** delete the `Mods\NextStep` folder.

The mod changes nothing else and never touches your saves.

## Is it safe?

- The mod is **read-only toward the game**:
  - it reads quest, time, level and court data, and calls only "get" functions
  - it never changes quests, time, your character or your saves
- **What it does change:** the text the game shows. It adds a line to the tracker, extra words in
  journal labels, and the text of a pop-up.
- **Performance:**
  - Light by design: no per-frame work, and journal changes are batched into one update per
    opening.
  - A background refresh runs every 30 s by default. You can raise it or turn it off in the
    settings.

## Known limitations

- **Waiting steps** ("Give Lacra a day") are flagged, but the exact time left isn't shown. The game
  keeps that timer where mods can't read it.
- **Recommendations** use a suggested route order and simple rules, not a full strategy. Story
  choices are up to you.
- **The route data covers the quests known to the guides.** Quests it doesn't know fall back to
  phase and time-cost ordering.
- **Language:** quest names in the route data are English. Recommendations work best with the game
  in English.

## Credits

- **Mod:** RaPoZaUm.
- **Made with generative AI:** much of the code, the game research, the route research and the
  documentation were produced with Claude, an AI assistant by Anthropic. RaPoZaUm directed the
  design, tested every version in game and decided what shipped.
- **Route order, missable warnings and tips:** compiled from public guides and written in our own
  words. No guide text is copied. Thanks to:
  - **PowerPyx:** all-quests walkthrough, side quests guide, trophy roadmap
    (https://www.powerpyx.com)
  - **Vandal:** best 100% route (https://vandal.elespanol.com)
  - **DTGRE:** missable quests guide (https://www.dtgre.com)
- **Mod Settings Menu integration** uses the API file (`dmm_api.lua`) from Dawnwalker Mod Menu's
  integration kit.
- **UE4SS team:** for the scripting framework.

## Changelog

**1.0.0:** first public release.
- Recommended Next tracker line, F6 summary pop-up, journal extras, quest dump file.
- Mod Settings Menu support.
