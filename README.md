# QuestMaster

**The Ultimate Quest Helper for WoW Classic**

QuestMaster is a comprehensive, standalone quest helper addon for the Classic line of World of Warcraft. It provides everything you need to efficiently complete quests: a navigation arrow, distance tracking, world map pins, and an enhanced quest tracker.

### Supported clients

| Client | Patch | Interface | Install folder |
|---|---|---|---|
| Classic Era / SoD / Hardcore | 1.15.9 | `11508, 11509` | `_classic_era_` |
| **WoW Forever ("Camelot")** | **1.60.1** | **`16000, 16001`** | `_classic_beta_` |
| TBC Anniversary | 2.5.6 | `20505, 20506` | `_classic_` |
| MoP Classic | 5.5.4 | `50503, 50504` | `_classic_` |

---

## Features

### 🎯 Navigation Arrow
A clean, minimal navigation arrow that points you toward your current objective.

- **Real-time Distance**: See exactly how far you are from your target in yards
- **ETA Display**: Estimated time of arrival based on your current movement speed
- **Auto-Select Nearest**: Automatically points to your closest quest objective
- **Manual Waypoints**: Click on the map to set a waypoint that won't be overridden
- **Arrival Detection**: Arrow hides or shows "Arrived!" when you reach your destination
- **Fully Customizable**: Adjust size, transparency, and behavior

### 📋 Quest Tracker
A modern, customizable quest tracking panel that replaces the default tracker.

- **Zone Grouping**: Organize quests under zone headers
- **Smart Sorting**: Sort by distance, level, progress, or alphabetically
- **Difficulty Colors**: Quest names colored by level difficulty (gray → green → yellow → orange → red)
- **Collapse Objectives**: Hide completed objectives to reduce clutter
- **Adjustable Display**: Configure scale, transparency, and maximum quests shown
- **Draggable**: Position the tracker anywhere on your screen

### 🗺️ World Map Pins
Rich map integration showing exactly where to go for each quest.

- **Objective Pins**: See kill targets, loot locations, and interaction points
- **Quest Areas**: Colored circles highlighting where objectives can be found
- **Turn-in Markers**: Yellow "?" icons showing where to complete quests
- **Available Quests**: Yellow "!" icons for NPCs with new quests
- **Danger Zones**: Orange highlights warning of elite mob areas
- **Click to Navigate**: Click any pin to set it as your waypoint

### ⚡ Automation
Save time with intelligent quest automation features.

- **Auto-Accept**: Automatically accept quests from NPCs (hold Shift to skip)
- **Auto-Complete**: Automatically turn in completed quests (hold Shift to skip)
- **Smart Rewards**: Optionally skip auto-complete when you need to choose a reward
- **Auto-Share**: Share new quests with your party automatically
- **Auto-Track**: New quests are automatically tracked
- **Waypoint Automation**: Automatically advance to the next objective

### 🔊 Audio & Chat
Stay informed without watching the screen.

- **Progress Sounds**: Audio cues when making progress on objectives
- **Completion Sounds**: Know instantly when a quest is ready to turn in
- **Chat Announcements**: Optional messages for quest accept, complete, and progress

### 🌍 Multi-Language Support
QuestMaster is fully translated into 10 languages:

- 🇺🇸 English (Default)
- 🇩🇪 German (Deutsch)
- 🇫🇷 French (Français)
- 🇪🇸 Spanish (Español)
- 🇷🇺 Russian (Русский)
- 🇨🇳 Simplified Chinese (简体中文)
- 🇹🇼 Traditional Chinese (繁體中文)
- 🇰🇷 Korean (한국어)
- 🇧🇷 Brazilian Portuguese (Português)

The addon automatically detects your game client language and displays in your language.

---

## Installation

1. Download the latest release from [Wago](https://addons.wago.io/addons/quest-master)
   (or with the Wago app)
2. Extract the `QuestMaster` folder into the `Interface\AddOns\` directory of your client
   (see the install folder column in *Supported clients* above — WoW Forever uses
   `World of Warcraft\_classic_beta_\Interface\AddOns\`)
3. Restart WoW or `/reload` if already in-game
4. Type `/qm` to open settings

---

## Slash Commands

| Command | Description |
|---------|-------------|
| `/qm` | Open settings panel |
| `/qm arrow` | Toggle navigation arrow |
| `/qm tracker` | Toggle quest tracker |
| `/qm waypoint` | Clear current waypoint |
| `/qm reset` | Reset frame positions |

---

## Astral skin

The tracker marks the navigation target in gold and other quests ready
for turn-in with a green border. The quest total for each zone sits on its shield.
Narrow windows drop the level plates and the guide's compass watermark.

![Astral tracker artwork preview](.github/art/tracker.png)

The settings window opens under a hillside forge, while the journal has
a moonlit bridge. Selecting a diary entry or using the arrows turns the
page. Search results update without a page turn. The animation setting
also controls the brief reflections on tabs, clasps and checkboxes.

![Settings and diary artwork preview](.github/art/books.png)

With animations enabled, the XP glint follows the filled edge of the bar
and a light travels along the route. The minimap keeps the same dots as
you move and releases only those beyond the new destination.

Astral (Classic / Forever) uses dark leather, brass edges and parchment.
The tracker marks the current destination on a separate sheet. Gold arrows
expand quests, square controls fold zones, and the speaker plays a quest's
voice-over when available. The XP bar has ten divisions and turns blue while
rested. Seven coloured symbols identify quest types. The gem on the forged
arrow turns green when you face the destination. At screen edges, a smaller
arrow and distance replace the waypoint beam to leave room for action bars.

The map and minimap use matching medallions. Red and blue exclamation marks
distinguish new and repeatable quests. A gold question mark on green marks
a turn-in. The active objective has four gold pointers. They stay in place
when you disable the moving glint on the route and the waypoint effects.

Open `/qm tour` for the illustrated tour. The reward slots, voice player,
route tools and quest notes use the same brass fittings as the tracker.
Flight times, nearby quests, achievements, rare enemies and dungeon notices
stack when they appear together. Drag a rare enemy or dungeon notice to
keep its position for the rest of the session. With animations off, the
low-breath warning remains visible as a steady red edge.

To switch, open `/qm` → **Appearance**, select the first design (the base skin)
and choose **Astral** or **Modern** in the skin list. The arrow's Classic style
keeps its own artwork. Use `/reload` to refresh any windows that were already open.

The settings sidebar and search results use the same eleven category icons.
In the diary, the arrows at the foot of the page follow the current search.
Select **Note** to write on the parchment, then **Save** to keep your changes
or press Escape to discard the edit. Disabling animations also stops page
turns and highlights.

## Settings

Type `/qm` and enter one or more words in the search field. You can use English
setting names even when playing in another language. Use the mouse wheel or
the arrow buttons to browse results. Enter opens the first result on the current page.

The tracker highlights the quest count in amber when only one or two slots
remain and in red when the log is full. Turning off animations also stops the
navigation arrow from floating. It still points at the current target.

In the standalone statistics window, search quest titles or click a sort
button twice to reverse the order. The arrows beside the match count page
through older entries in groups of 50.

### General
- Enable/disable the entire addon
- Lock frame positions
- Minimap button visibility
- Sound options
- Chat announcement settings

### Tracker
- Enable/disable tracker
- Scale and transparency
- Display options (level, distance, completed quests)
- Sorting preferences
- Zone grouping

### Arrow
- Enable/disable arrow
- Size and transparency
- Objective text display
- ETA display
- Auto-select behavior
- Arrival distance threshold

### Map
- World map pin settings
- Pin types (objectives, turn-ins, available quests, danger zones)
- Pin size and transparency
- Minimap pin options

### Automation
- Quest accept/complete automation
- Waypoint automation
- Quest tracking preferences

### Advanced
- Quest filtering (dungeon, raid, group, PvP, low-level)
- Tooltip enhancements
- Performance settings
- Debug mode

---

## Features Overview

| Feature | QuestMaster |
|---------|-------------|
| Navigation Arrow | ✅ Clean minimal design |
| Quest Tracker | ✅ Highly customizable |
| Map Pins | ✅ Full featured |
| Standalone | ✅ No dependencies |
| Multi-language | ✅ 10 languages |
| TBC Classic 2.5.5 | ✅ Optimized |
| Free | ✅ Completely free |

---

## FAQ

**Q: Does QuestMaster work with TBC Classic Anniversary Edition?**
A: Yes! QuestMaster is built specifically for WoW TBC Classic 2.5.5 (Anniversary Edition).

**Q: Does it conflict with other quest addons?**
A: QuestMaster is designed to be standalone. You can use it alongside other addons, but it's recommended to disable overlapping features.

**Q: How do I set a manual waypoint?**
A: Open your world map and click on any quest pin, or Ctrl+click anywhere on the map to set a waypoint. Manual waypoints won't be overridden by auto-select.

**Q: Can I hide the default Blizzard quest tracker?**
A: QuestMaster works alongside the default tracker. You can minimize the default tracker in the Blizzard interface options.

**Q: The arrow points to the wrong location?**
A: Some quests have multiple valid locations. You can click on the tracker or map to select a different objective location.

**Q: How do I report a bug?**
A: Please open an issue on [GitHub](https://github.com/JugoBetrugoTV/QuestMaster/issues) with your WoW version and steps to reproduce.

---

## Credits

- **Development**: QuestMaster Team
- **Libraries**: Ace3, HereBeDragons, LibDBIcon
- **Quest Data**: Community-sourced Classic WoW database
- **Translations**: Community contributors

---

## License

QuestMaster is free software under the **GNU General Public License v3.0 or
later** (GPL-3.0-or-later). You may share and change it under those terms; a
changed version has to stay under the same licence and come with its source.
See the LICENSE file for the full text.

The bundled libraries in `Libs\` (Ace3, HereBeDragons, LibDBIcon,
LibDataBroker, LibStub, CallbackHandler) keep their own licences.

Some game facts come from the Questie project (GPL-3.0): the four zone maps
WoW Forever redrew, Forever's Skyborne race IDs and its "1/1 not finished"
objectives, and the profession names in every client language. See `docs/QUESTIE_FOREVER_NOTES.md` in the workspace.

Thanks to SushiCode, whose QuestMasterCompanion (MIT) found how QuestMaster
lost turn-ins and learned places of WoW Forever's own quests, and later
how routes lose the arrow, miss a quest just taken, or read a pasted string
wrongly. QuestMaster now handles those cases itself; the fixes are written
anew from those findings.

---

## Support

- **Wago**: [addons.wago.io/addons/quest-master](https://addons.wago.io/addons/quest-master) - downloads and updates
- **GitHub**: [JugoBetrugoTV/QuestMaster](https://github.com/JugoBetrugoTV/QuestMaster/issues) - report issues and request features
- **Discord**: [discord.gg/rv2BsbE](https://discord.gg/rv2BsbE) - help and discussion

---

*Happy questing!* 🎮
