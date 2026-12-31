# Cys's UI

A light, flat, gold-and-dark UI for **WoW Forever**: one addon instead of a stack of them. It does the job of ElvUI without the weight. Every piece is a module you can switch on or off, and everything can be moved and resized.

> **Status: release.** Made for WoW Forever. Bug reports and ideas are very welcome (see [Reporting a bug](#reporting-a-bug)).

![Cys's UI](Screenshots/readme/ui-overview.png)

## What it can replace

| If you use | Cys's UI has |
| --- | --- |
| **ElvUI** | Action bars, unit frames, raid frames, chat, tooltips, minimap, data panels, XP bar, bags, nameplates, cast bars, group-loot boxes and skins for the Blizzard windows |
| **Plater / Platynator** | Flat nameplates: class and reaction colors, "mob is on you" coloring, your debuffs, a cast bar that shows when your interrupt is ready, and a gold target frame |
| **Details!** | A damage meter window fed by the game's own meter data (damage, healing, damage taken, interrupts, dispels) with a spell breakdown on hover. |
| **WeakAuras (cooldowns)** | The Cys look for the game's Cooldown Manager, plus your own cooldown bars that can show by stance or form, a resource bar and a swing timer |
| **Postal** | Tick mails in the inbox (shift-click for a range), then Open or Return the ticked ones |
| **Bagnon / AdiBags** | One categorized, searchable, sortable bag window with your own categories and sub-categories |
| **TomTom** | A waypoint arrow with distance and time left |
| **Clique** | Click-casting on Cys's unit and raid frames |
| **Titan Panel / bar addons** | Data panels with guild and friends online, durability, bag slots, gold, FPS and latency, clock |
| **Chatter / Prat** | Flat chat with a Copy button, class-colored names and timestamps |
| **BetterFriendlist** | A friends window with Battle.net groups, guild roster and ignore list |

`/cui settings` has a **Conflicts** page: if an addon that does the same job is running, it asks whether to use Cys's version or keep yours, so nothing doubles up.

The full list of what each module does is in **[FEATURES.md](FEATURES.md)**.

## Works with other addons

Cys's UI runs on its own: none of these are required. One feature gets its information from another addon, and a few others do a little more when you have one.

| Addon | What it's for in Cys's UI | Without it |
| --- | --- | --- |
| **Forever Leveling BiS** | **Best Dungeons** (`/cysbest`) needs it: it knows what drops where and what each piece is worth to your spec | Best Dungeons stays empty and tells you why |
| **Auctionator** or **TradeSkillMaster** | Auction prices in the disenchant window: what the materials are worth, and which gear is worth more sold | Vendor prices only |
| **Auctionator** or **TradeSkillMaster** | Crate Tracker: price estimates while the Auction House is closed | Prices only at the Auction House |
| **Cys's Guild Hall**, **Cys's Audit** | Get their own entry in CysUI Home | CysUI Home leaves them out |
| **Cys's Guild Recruiter** | Guildies who use the standalone recruiter share whispers and joins with yours | Only recruiters on Cys's UI share |
| **Cys's Guild Hall** | The Guild Recruiter skips players on your guild's do not invite list | The recruiter only knows the removals it saw itself |
| **BigWigs** | Cys's UI leaves the "fixated on you" sound to BigWigs, so it doesn't play twice | Cys's UI plays the sound |

## Install

Easiest: install **Cys's UI** with the [CurseForge](https://www.curseforge.com/) or [Wago](https://addons.wago.io/) app so it updates by itself.

By hand:
1. Download the latest zip from the [Releases](../../releases) page.
2. Unzip it so the folder is named exactly **`CysUI`** and sits in `World of Warcraft\_forever_\Interface\AddOns\`.
3. Start the game and type **`/cui`**.

## Commands

| Command | What it does |
| --- | --- |
| `/cui` | CysUI Home: every command, your favorites, all your characters and the settings in one window. What you open from it stays inside it |
| `/cui settings` | Straight to the settings: a page per module, every feature has a switch |
| `/cui layout` | Layout mode: drag and resize every HUD piece, snap to the grid |
| `/ckb` | Keybind mode: point at an action bar slot and press the key you want on it |
| `/cui debug` | Prints client version and feature checks (include this in bug reports) |
| `/cfriends` | Friends window |
| `/cysbags` | Bags |
| `/cysraid` | Raid frames: `test`, `party`, or `role <name> tank/healer/dps/clear` |
| `/way 45 62 Name` | Drop a waypoint arrow (or Alt + left-click the world map) |
| `/cuilevel` | Spell Scout: the spells worth buying at your level. `/cuilevel 30` previews level 30, `/cuilevel list` names the guides |
| `/cuirank` | Healers: the Heal Advisor (which heal rank to use for what) |
| `/note` | A new note in the Notebook. `/note` and your text saves it right away. The Notebook also keeps your highlights and sends feedback |
| `/cuichars` | CysUI Home on the Characters page: rested XP, gold, gear and professions across the account |
| `/cuiruns` | Dungeon runs: time, XP per hour and runs to your next level |
| `/cysbest` | Best Dungeons: which dungeon has the most upgrades for you (needs the addon Forever Leveling BiS) |
| `/cysbest reals` | Undermine Reals: what to buy, and which bosses still have some for you today |
| `/cyslegacy` | Your unfinished Legacy challenges, closest to done first |
| `/cysmob` | Give your target's name its own nameplate color |
| `/cysfish` | Fishing mode on or off: pole on, one key to cast and reel in, weapons back after |
| `/cysav` | Alterac Valley reputation: what each battle gave you, and about how many are left to Exalted |
| `/cysready` | Ready check window, with your own missing consumables to click |
| `/cuicrates` | Crate Tracker: the cheapest pack for each Waylaid crate, bought and filled a click, wheel notch or key press at a time |
| `/cuirecruit` | Guild Recruiter |
| `/crt` | Roll tracker |
| `/cystotems` | Totem loadouts (`load`, `save`, `list`), Shaman |

## Screenshots

**CysUI Home** (`/cui`): every command, your favorites, all your characters and the settings in one window

![CysUI Home](Screenshots/readme/home.jpg)

**Your character** and **talents** in the same look

<img src="Screenshots/readme/character-sheet.jpg" width="40%"> <img src="Screenshots/readme/talents.jpg" width="58%">

**Level-up pop-up**: what you gained at this level, and nothing you already had

![Level-up pop-up](Screenshots/readme/level-up.jpg)

**Macro templates**: pick one, choose the spell, done

![Macro templates](Screenshots/readme/macro-templates.jpg)

**Professions** (TSM and Mastercraft are separate addons)

<img src="Screenshots/readme/professions.jpg" width="49%"> <img src="Screenshots/readme/profession.jpg" width="49%">

**Alerts and cooldowns in a fight**

![Combat](Screenshots/readme/combat.jpg)

![Alerts](Screenshots/readme/combat-alerts.jpg)

**In combat**

![In combat](Screenshots/readme/ui-combat.png)

**Layout mode**: move and resize every HUD piece

![Layout mode](Screenshots/readme/layout-mode.png)

**Bags**, with your gear sets marked and the disenchant list open

![Bags and disenchant list](Screenshots/readme/disenchant.jpg)

**Tooltips** and **nameplates**

![Tooltip](Screenshots/readme/tooltip.png)

![Nameplate](Screenshots/readme/nameplate.png)

**Minimap button tray**: addon buttons collected into one tidy flyout

![Minimap button](Screenshots/readme/minimap-button.png)

**Border color**: pick one for every frame edge (gold, class color, black, grey or shaman blue)

<img src="Screenshots/readme/border-gold.png" width="49%"> <img src="Screenshots/readme/border-class.png" width="49%">
<img src="Screenshots/readme/border-blue.png" width="49%"> <img src="Screenshots/readme/border-grey.png" width="49%">
<img src="Screenshots/readme/border-black.png" width="49%">

**Settings**: a switch for every module, profiles, Export / Import and Debug tools

![Settings](Screenshots/readme/settings.png)

**Raid frames** for 10, 20 and 40 players

![10-man](Screenshots/readme/10raid.png)
![20-man](Screenshots/readme/20raid.png)
![40-man](Screenshots/readme/40raid.png)

**Blizzard windows with the same look**

![Options window](Screenshots/readme/options.png)

![Vendor](Screenshots/readme/vendor.png) ![Friends](Screenshots/readme/friends.png) ![Mail](Screenshots/readme/mail.png)

## Class support

Modules that depend on your class or spec.

| Module | Class / spec |
| --- | --- |
| Spell Scout (level-up spells) | Every class and spec, picked by your talents. Druid also has Bear, Shaman also has Earth Warden (tank) |
| Totem bar | Shaman |
| Heal Advisor | Shaman, Priest, Druid, Paladin |
| Battle Shout alert | Warrior |
| Cooldown bars by stance / form | Warrior, Druid (every other class sees the whole bar) |
| Everything else | every class |

## Profiles and sharing

Nothing is all-or-nothing: `/cui settings` has a switch for each module and each skin. **Profiles** save a whole setup by name (for example General and Healer) and can follow your spec. **Export** makes one line you can send to a friend, and **Import** loads theirs.

## Reporting a bug

Open an [issue](../../issues/new/choose) and pick **Bug report**, or post in the `cysui-feedback` channel on Discord. Helpful to include:
1. What you did and what you expected
2. The red error text, if any (a BugSack/BugGrabber screenshot is perfect)
3. The output of **Copy debug info** (`/cui settings` -> Overview)

Or send it from inside the game: CysUI Home, Notebook, Feedback. In the author's guild it arrives by itself; anywhere else it makes a text to copy.

Suggestions go the same way. Screenshots of anything that looks off are the fastest way to get it fixed.

## Notes

- Saved variables: `CysUIDB`, `CysUICharDB`, `CysBagsDB`, `CysTotemsDB`, `CysRollTrackerDB`, `CysNotebookDB` (your notes and highlights) and `CysFeedbackDB`. To start fresh, use **Reset everything** in `/cui settings` (it leaves your notes alone), or delete them from `WTF\Account\<name>\SavedVariables` with the game closed.

## Support

Cys's UI is free. If you'd like to say thanks, there's a Ko-fi page (link on the CurseForge and Wago pages).

## Credits & license

Made by **Cyserin** (Cys). Released under the [MIT license](LICENSE).
