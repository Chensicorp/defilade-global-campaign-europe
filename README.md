# Global Campaign: Europe

**You plan the war on the map. Then you go down and fight it.**

A strategic campaign mod for Defilade. You run a war over a map of Europe:
armies, supply, operations, politics. Your attacks and defences are ordinary Skirmish matches of Defilade, and their results move the front.

- **Three campaigns with a story:** Ukraine, the Russian General Staff and the Joint Staff of the European Alliance.
- **A Power of Your Own:** a separate game without a story. Take any of 60 countries in March 2027, build its economy, make treaties or war, and win with 25% or 50% of the map's economy.
- **Any number of games side by side.** Each has its own autosave, the last five weeks and saves you name yourself.

This repository holds the source of the mod. **To play, download the release from
[Nexus Mods](https://www.nexusmods.com/defilade/mods/315)**; the full description is there too.
Help, bug reports, ideas and news: [Discord](https://discord.gg/UWg4zQjk9S). What changed in each version: [CHANGELOG.md](CHANGELOG.md).

> **Spoilers.** The story of all three campaigns lies here as plain text (`data/world2026/`, and some of the tests).
> If you want to play it first, stay out of those files.

> **Fiction.** The campaigns start in July 2027, in an invented crisis, and A Power of Your Own in March 2027. Countries, borders and some office holders are real;
> the events and conversations are made up. The mod is not made for or by any side of the war.

## Install from source

You need Defilade for Windows and
[Defilade Script Extender and Mod Menu](https://www.nexusmods.com/defilade/mods/3) (DefiladeSE). Neither is included here.
Version 1.3.0 was tested on Defilade 0.1.283 with DefiladeSE 1.3.2.

1. Install DefiladeSE and check that F9 opens its menu in the game.
2. Copy the folder `mod/gc_campaign` into `Defilade\mods\`, so that you get `Defilade\mods\gc_campaign\main.gd`.
3. Start the game and press **GLOBAL CAMPAIGN: EUROPE** in the main menu.

The mod is plain GDScript and JSON. There is no build step.

## Work on it without the game

The map, the turns and all windows run in stock [Godot 4.7](https://godotengine.org/download). Battles are auto-resolved there.

- **Open the map (Windows):** run `Campaign map.bat`. It looks for `GODOT_GUI`, then for Godot on `PATH`.
- **Open the map (any system):**
  `godot --path mod/gc_campaign --script res://ui/gc_standalone.gd`
- **Run the tests** (Python 3.10 or newer, no packages needed):
  `python -I tools/run_core_tests.py --godot path/to/godot`
  It runs up to eight copies of Godot at a time; add `--jobs 2` if memory is short.
  The mod is made for Windows. On Linux some checks of text and window width fail, because the system font is wider; the rest should pass.

## Where things are

| Path | What it is |
|---|---|
| `mod/gc_campaign/main.gd` | Entry point: menu button, starting battles, reading their results |
| `mod/gc_campaign/core/` | Rules without any interface: world, turns, AI, supply, operations, politics, events, battle setup, A Power of Your Own |
| `mod/gc_campaign/ui/` | The map, the windows and the cards |
| `mod/gc_campaign/data/` | Regions, countries, balance numbers, story texts, photos |
| `mod/gc_campaign/data/world2026/lang/` | English (`en/`), Spanish (`es/`) and Ukrainian (`uk/`) texts, by file. The Russian originals are in the data files themselves |
| `mod/gc_campaign/tests/` | `test_*.gd` are tests; `*_report.gd` print balance numbers over many simulated wars |

Good to know before you edit:

- Mod files load each other by relative path (`"../core/..."`). `res://` paths work in the tests but not inside Defilade.
- A new Russian text needs its pairs in `lang/en/`, `lang/es/` and `lang/uk/`; tests check this.
- The Spanish and Ukrainian texts were translated with AI and have not been proofread by a native speaker yet. Corrections are very welcome.
- A new photo needs an author, a licence and a source in the `credits.json` next to it.

## Contributing

Bug reports and ideas are welcome in [Issues](../../issues) and on [Discord](https://discord.gg/UWg4zQjk9S). For a bug, please give the game version, the DefiladeSE version,
your country and the week. The mod keeps a journal of each session in
`%APPDATA%\Godot\app_userdata\Defilade\gc_campaign\journal`. Look through it before you attach it: an error can contain
a folder path with your Windows user name.

For a change to the code, open a pull request, and say what you checked in the game and what only in the tests.
Please don't add files from Defilade or DefiladeSE.

## Licence

**Code and texts** are under the [Mozilla Public License 2.0](LICENSE). You may change the mod and publish your own version.
Files from here that you change stay under the same licence, with their source open. Files you add can have a licence of your own.

**Photos and map data** are not covered by that. Each photo keeps its own free licence (CC BY, CC BY-SA, public domain and others).
Authors, licences and sources are listed in [CREDITS.txt](mod/gc_campaign/CREDITS.txt). Map data: [Natural Earth](https://www.naturalearthdata.com), public domain.

## Credits

- Defilade is made by RBGames. This is an unofficial fan mod and contains no game files.
- DefiladeSE by P3LAY: required, not included.
- The code, interface, translations and story texts were written with Claude (Anthropic) under the author's direction.
  The portraits of invented people were generated with Google Gemini.
