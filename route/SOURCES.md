# Route sources and notes

All tips, warnings, pointers and spoilers are written in our own words. No guide text is copied.
Please credit the guides below.

## Source codes used in the `sources` column
- **P** PowerPyx, all-quests walkthrough: https://www.powerpyx.com/the-blood-of-dawnwalker-walkthrough-all-quests/
- **PS** PowerPyx, side quests guide: https://www.powerpyx.com/the-blood-of-dawnwalker-all-side-quests-guide/
- **PT** PowerPyx, trophy roadmap: https://www.powerpyx.com/the-blood-of-dawnwalker-trophy-guide-roadmap/
- **V** Vandal, best 100% route: https://vandal.elespanol.com/en/the-blood-of-dawnwalker/the-best-route-to-complete-the-blood-of-dawnwalker-100.html
- **D** DTGRE, missable quests guide (updated Sep 7, 2026): https://www.dtgre.com/2026/09/the-blood-of-dawnwalker-missable-quests-guide.html
- **GAME** the game's own quest list (quest titles and internal paths only); phase and region guessed until looked up.

## Pointers, spoilers and find texts
Drafted in December 2026 from public walkthroughs, mainly PowerPyx, allthings.how, method.gg,
Timesaver.gg, gamerguides, game8 and guides4gamers. Every drafted row has a `check` note until it is
verified in game; `TO_LOOK_UP.md` lists them.

## Files
- `route.csv`: one row per quest, in suggested play order. Columns: order, name, phase, region,
  rec_level, missable, warning, tip, hint (pointer), spoiler, find_hint, find_spoiler (for quests
  not found yet), sources, in_dump, quest_id, category, asset (the quest's internal path, used to
  match it in any game language), check.
- `steps.csv`: pointer and spoiler for one journal step of a quest, keyed by the step's exact
  English text. Shown while that step is current; otherwise the quest-level texts are used.
- Regenerate the mod's table with `python -I tools/route_to_lua.py route NextStep/Scripts/route.lua`.

## Caveats
- Recommended levels exist only for the three boyar boss routes (Ambrus 1+, Bakir 20+, Xanthe 25+).
  The guides give no level for side quests.
- PowerPyx and Vandal disagree on whether Home Sweet Home is safe on day 1. The cautious reading is kept.
- Rows with phase `0 Meta` are parent or collection quests. They are skipped when picking the next quest.
- Row order is a suggested play order, adjusted for guide warnings. Open-world players will differ.
