# What Cys's UI does

Every item below has its own switch in `/cui`. Anything marked *(layout)* can be moved and resized in `/cui layout`. Windows (Bags, Friends, Roll Tracker, Level-up spells) are not in layout mode: drag them by their title bar, and resize Bags, Bank and Friends by the grip in their bottom-right corner.

## Frames and combat
- **Action bars** *(layout)*: bars 1-8, pet bar and stance bar, flat and resizable, using Blizzard's own buttons so keybinds and macros behave. Rarity and gold edges.
- **Unit frames** *(layout)*: player (with a mana number on the mana bar), target, target-of-target, pet and party, with auras and combo points. Small corner names, an Elite / Rare / Boss tag beside the name, a soft gold line on the target frame, a crown beside the group leader. Debuffs sit under the target frame: yours big and in a set order with stacks and time left (orange for the last 5 seconds), other players' small below them.
- **Raid frames** *(layout)*: 10, 20 and 40-player layouts (auto-picked or forced), class colors, missing health, incoming heals, debuff icons with colored borders (only the ones you can dispel, optional), range fade, role icons, a preview mode.
- **Nameplates**: class and reaction colors, threat as the bar color (tank: holding green, losing yellow, co-tank blue, loose orange; damage and healers: about to pull yellow, on you orange), a white edge on the plate under your mouse, your debuffs plus a small row of raid debuffs from anyone (or every debuff from everyone), a cast bar under the plate with spell name and time left, a gold target frame with gold side marks while the other plates fade a little, name on the left and level (with elite / rare marks) on the right, health text as percent, value, both or none, a sword on mobs you still need for a quest.
- **Raid Debuffs** (WoW Forever): raid debuffs on your target from anyone (Sunder Armor, Expose Armor, Faerie Fire, Warlock curses, Judgements, Shadow / Fire / Frost vulnerabilities, Demoralizing Shout and Roar, Thunder Clap, Hunter's Mark, Scorpid Sting, Stormstrike, Insect Swarm, Nightfall) as spell icons with the target frame (or on a spot of your own), only while they are up, with stacks and time left. Works in combat.
- **Cast bars** *(layout)*: for you and your target, with icon, spell name, time left and an interrupt flag. The target's bar can be joined to the bottom of the target frame.
- **Player auras** *(layout)*: movable buff and debuff rows with gold borders; right-click to cancel.
- **Group loot boxes** *(layout)*: skins Blizzard's Need / Greed roll boxes.

## Interface
- **Chat** *(layout)*: flat, gold-edged windows with a Copy button, class-colored names and timestamps. Battle.net pop-ups in the Cys look, shown above the chat tabs.
- **Tooltips** *(layout)*: flat gold-edged, rarity borders, class-colored names, vendor sell price, movable.
- **Minimap** *(layout)*: square, zone bar, coordinates, mouse-wheel zoom. **Minimap Button** gathers every other addon's minimap button behind one Cys button.
- **Info bar** *(layout)*: combat timer, guild and friends online, durability, bag slots, gold, FPS and latency, clock. Can be split across a main bar and a bar under the minimap.
- **Micro menu** *(layout)*: a text menu for Character, Spells, Talents, Quests, Social, Guild, Bags, Menu.
- **XP bar** *(layout)*: slim gold-edged bar with a rested overlay and a detailed tooltip.
- **Marker Wheel**: hold a key of your choice and a ring of the raid markers opens at your mouse; point at one and let go to mark your target (or the unit under your mouse). A second key does the same for world markers: pick one, then click the ground where it goes (Clear all removes them). Works in combat.
- **Weapon Swap**: two weapon sets (main and off hand) and one key that swaps between them, in combat too. Saved per character.
- **Click-Casting** (WoW Forever): mouse button + Shift / Ctrl / Alt on Cys's unit frames casts a spell or macro on that unit (or targets it). Highest or exact rank, friendly units only, cast on press or release. Opens in a panel beside the spellbook (or /cuiclick). Saved per character.
- **Guild Recruiter** (WoW Forever): searches /who for players without a guild in your level range and whispers them your message, one step per key press or click (the game allows /who only from a real key press). Never the same player twice within the days you pick. Players who answer show in a small window with an Invite button (invites are never automatic). Optional welcome in guild chat, one per new member. A "Left the guild" list shows who left or was removed (also while you were offline) and clears each name after the days you pick. A Guild levels section shows members per level bracket (thin brackets marked; click one to recruit those levels). `/cuirecruit`.
- **Your Characters**: a minimap button (or `/cuichars`) opens a window with three tabs: rested XP of all your characters (worked out while they are logged out) and when each will be full; gold on every character with the total; and the currencies each character holds.
- **Cys's UI Users**: other players in your group or guild who run Cys's UI get a Cys's UI line (with their version) on their tooltip and a small Cys mark on your target, focus and party frames. Hidden addon messages, version only, never in combat; optional chat note when one joins your group. `/cuiusers`.
- **UI scale**: pixel-perfect scale for your resolution.
- **Friends window** *(layout)*: game and Battle.net friends grouped by what they're playing, Guild and Ignore, search, whisper and invite. `/cfriends`. Adds **Guild invite** to the right-click menu of players without a guild (for ranks that can invite).
- **Layout mode**: drag and resize everything, snap to a grid, reset one or all.

## Cys's modules
- **Bags** *(layout)*: one categorized window with a sidebar, search, sort, an "All slots" view, drag to recategorize. Or pick the **One bag** layout: every slot in one compact grid that never scrolls, 10 to 20 columns, equipment sets together or in their slots with a color strip per set, empty slots all or as one, optional split by bag, dots on new items, faded junk. Layout choices on the Bags page (or the gear in the bag window).
- **Upgrade**: scores gear with stat weights you choose, shows the score and Upgrade / Downgrade on item tooltips, marks bag items that beat what you wear. SixtyUpgrades CSV import, weapon speed counts, profiles switch with your talent spec.
- **Skills** *(layout)*: when a weapon skill, Defense or profession goes up, a short line like "Axes 13 / 85" floats up above the player frame and fades.
- **Mail**: tick mails, shift-click for a range, Open or Return the ticked ones.
- **Roll Tracker** *(layout)*: tracks /roll and pass results for loot and announces the winner; in raids only the leader, assistants and master looter announce. Item rounds (drop an item on the window, `/crt start [item]`, or a raid leader linking an item), first 1-100 roll counts, ties re-roll among the tied players, waits out chat locks mid-fight, `/crt history`. Main spec / off spec rolls (`/roll` beats `/roll 99`), alt-click an item to call a roll, raid countdown (5, 3, 2, 1). Master looter: a loot list beside the window with Roll and Give buttons. Won items go in the trade window when you trade the winner. Award history copy box (header note button or `/crt export`).
- **Threat**: a flat bar for your threat on your target (colors flip for tanks), a **group threat list** (class colors, your line always shown, works on Forever bosses in group order) and a **pull warning** at a percent you pick, with sound (in the Alerts box or as big text). Your **threat percent beside the target frame** in groups. All movable.
- **Alerts**: short on-screen notes for unspent talent points, potion ready again, no pet out (Hunter, Warlock) and group members dying. Each has its own switch; move them in Layout mode.
- **Mana Tick**: a spark on your mana bar for the five-second rule (gold) and each regen tick after it (white), on the player frame or the Resource Bar. Druids also get a mana bar under the player frame while shifted, with shifts left.
- **Missing Buffs**: icons for Fortitude, Mark of the Wild, Arcane Intellect and Divine Spirit when your group lacks them, only for classes that need them. Out of combat only.
- **Kill Tracker**: learns your average XP per kill and shows how many more kills it takes to level.
- **Dungeon Runs** (WoW Forever): times each dungeon run and counts its XP (kills and quests). When you leave, a summary prints in your own chat: run time, XP per hour, runs to your next level, gold picked up. A death and run back stays one run. Recent runs on its settings page; `/cuiruns`. With Cys's Level Pace it also shows runs to your Level Pace goal, and Level Pace shows the run you are in.
- **Heal Advisor** (Druid, Paladin, Priest, Shaman): `/cuirank` opens a window that reads your stats, healing talents and heal ranks and says which rank to use for small hits, general healing, heavy damage, emergencies and group healing (only spells you know). Scan saves your stats; a popup says when learning something changes the advice. Preview shows a sample healer and Copy report makes text to paste into a bug report.
- **Level-Up Spells**: when you level up or open your trainer, a small box lists the spells worth buying now (hover one for why); spells you skipped stay on the list. `/cuilevel` shows it (`/cuilevel 24 restoration` previews any guide), `/cuiscan` checks the guide against your trainer. Guides so far: Shaman (Earth Warden tank, Enhancement, Elemental, Restoration), Paladin (Holy, Retribution, Protection) Druid (Feral, Bear tank, Balance, Restoration) and Hunter (Beast Mastery, Marksmanship, Survival) Mage (Arcane, Fire, Frost), Priest (Discipline, Holy, Shadow), Rogue (Assassination, Combat, Subtlety), Warlock (Affliction, Demonology, Destruction) and Warrior (Arms, Fury, Protection tank); it asks which guide to follow at level 10 and when you get a second talent spec, see Class support below; it also lists what to skip and why. Once you have visited your class trainer its levels are used over the guide's.
- **Update pop-up**: when a guildmate or group member runs a newer Cys's UI, a pop-up shows which version is out and how to update (CurseForge app, Wago app or a link to copy); once per version, never in combat. Switch on the General page.
- **Known recipes at vendors**: recipes, plans and anything else you already know are dimmed on the vendor window with a green Known tag (switch on the Vendor page).
- **Talent Planner** (WoW Forever): a **Planner** button next to Primary / Secondary switches the talents area to a planner (click it again for the normal talents). Click a talent to plan its next point, right-click to take one off; the Level plan lists every pick with the level it comes at. **Learn these talents as I level** learns each new point for you as you level (after the fight if you are in one); Learn now uses points you have left. From my talents, Save / Load (shared by your characters of that class), Export / Import. `/cuitalents` shows or hides it.
- **Spell Ranks** (WoW Forever): a window beside the spellbook with three tabs. To Train: what you can learn now and the total cost, then what comes at later levels. Max Ranks: which spells are behind the best rank for your level. Trainers: city by city, your class trainers, then each weapon master and the weapons they can still teach you. Levels and prices are read from your class trainer each visit; point at a spell for every rank. `/cuiranks` opens or closes it.
- **Interrupt announcer**: says "Interrupted <target>'s <spell>! (#4)" to your group (or just you) when you interrupt a cast, with a count per dungeon or raid. Optional missed-interrupt line, announce only in instances. Any class.
- **Party kick tracker** *(layout)*: whose interrupt is ready in your group, with a countdown. Cys's UI users share their interrupts, also mid-fight.
- **Waypoints**: a TomTom-style arrow with distance and time left. Alt + left-click the world map, `/way 45 62 Name`, or mark a Questie quest. *(layout)*
- **Vendor**: Sell Junk button, optional auto-sell of grey items, auto-repair.
- **Cooldowns** (WoW Forever): the Cys look for the game's Cooldown Manager - square icons with a thin edge in your Border color, flat buff bars, and timer and stack numbers at your size. Optional own bars for the cooldown and utility rows: move them in Layout mode, set size and row length, and hide spells by stance.
- **Resource Bar**: your rage, energy or mana as its own movable, resizable bar for every class; can match the main cooldown bar's width. Rogues and Druids in Cat Form get their **combo points** as five blocks on its edge (above, under, small above the target frame, or off).
- **Interrupt-ready cast bars**: enemy casts (target cast bar and nameplates) are grey while your interrupt is on cooldown, tick where it comes ready, green when it is up.
- **Bags extras**: Pinned (Alt-click an item), New Items since you last closed the bags, categories of your own with a name and icon (+ New category; right-click to change), sub-categories (a category of yours inside another, like Consumables > Buff Food), drag a sidebar category up or down to reorder, a + drop slot at the end of each category, item level on gear and a BoE tag on Bind on Equip gear. Switches on the Bags tab (Vendor & Bags).
- **Tracked Recipes** (WoW Forever): tick Track Recipe in a profession window and a small window lists every material, how many you carry (green when enough) and how many you can make; - and + set how many to make; materials you can craft list their own materials under them (two levels); click the recipe to open it, Shift-click or x to stop tracking; Shift-click a material to search the Auction House; AH cost of missing materials with Cys's Auction House. `/cuirecipes`.
- **Quest Tracker** (WoW Forever, off until switched on): our own quest list in place of the game's tracker. Tracked quests under a gold header per zone (the zone you are in first), each header folds; a This zone only switch (also a Zone button on the tracker); objective counts on the right colored by progress; Ready to turn in with a sound, a softer sound per finished objective; hide grey quests; optional party notes when an objective or quest is done; click a quest to open it in the quest log, Shift-click to stop tracking it; Copy Wowhead link; quest item buttons; focus marker; fades in combat or while the mouse is away; can hide in raids. *(layout)*
- **Swing Timer** (WoW Forever): your auto attack as a thin movable bar that fills from swing to swing, with lines for an off hand and a ranged weapon; can match the main cooldown bar's width. Turns orange and names it while Heroic Strike / Cleave / Maul / Raptor Strike is queued.
- **Quest Starter pop-up** *(layout)*: when an item that starts a quest is in your bags, a small box shows it; click it to open the quest (works in combat).
- **Crate Tracker**: lists the crates in your bags that ask to be filled, what each needs and how many you carry (green / yellow / red). `/cuicrates`.
- **Flight Timer** *(layout)*: on a flight path, a small card with start and destination, the time left, a line that fills as you get closer, the zones and when you land. Built-in Classic flight times (from InFlight Taxi Timer, MIT) count down from your first flight; every flight you finish is saved, and Frequent Flier is taken into account.
- **Vehicle Exit** *(layout)* (WoW Forever): a Leave button for vehicles and flight paths that you place yourself.
- **Damage Meter** (WoW Forever): our own meter window in the Cys look, fed by the game's built-in damage meter (damage, healing, damage taken, absorbs, interrupts, dispels; current, overall or an earlier fight; spell list on hover out of combat). Hide per instance type, show / hide and reset keys, grey bars out of combat, a combat timer and spell tooltips in the breakdown. **Fight Report** (right-click a player, or `/cysmeter`): overview of every player, spells with your casts and average per cast, targets, two players side by side or yourself against earlier tries, a timeline with deaths and your cooldowns, what hit the group, enemies, death recaps, and saved boss tries with personal bests. Send any table to chat. No combat log reading.
- **Details! skin**: a Cys skin for Details! (flat bars with gold edges), if you prefer Details to our meter.
- **Frame Combat Text** (WoW Forever): the last hit as one still number in the middle of the player and target health bars (damage, heals, Miss / Dodge / Parry / Block), with an up / down setting.
- **Scrolling Combat Text** (WoW Forever, off until switched on): damage and heals you take rise in a short column above the player frame (or a spot of your own in layout mode), with school icons, bigger crits, merged fast repeats and a speed setting. Your own hits on enemies rise above the target frame (or over their nameplates) with your weapon's or spell's icon; in a group teammates' hits are filtered out (worked out from your swings, casts and combat log timing). Can hide the game's own numbers. *(layout)*
- **Class modules** (shown only for that class): **Totems** for Shaman (a totem bar with timers, Drop All, loadouts, expiry alerts, action-bar macros and a weapon-imbue button) and **Warrior** (Battle Shout missing alert).

## Skins
Gold-and-dark look for the Blizzard windows: Esc menu, character, reputation, skills, honor, spellbook, talents, macros, quest log and dialogs, gossip, loot, vendor, mail, class trainer, trade, professions, enchanting, inspect, dressing room, battleground queue and scoreboard, world map, friends / Who / Guild, raid tab, LFG, guild and communities, options and key bindings, chat settings, AddOn list, pop-ups, right-click menus, dropdowns, pet stable, tabard and charters, clock and stopwatch. Also **Questie**'s tracker and the Details! meter, and the stock-looking widgets on other addons' pages inside the options window. Each skin has its own switch. The character and inspect windows also show the item level beside every slot (quality colored), an enchant check on every enchantable slot (long enchant names shortened, like +8 AP) and a big average item level. The character window's stat tabs are gold text tabs: Character, Equipment, Titles (and Pet), with the stats starting right under them, and the stat headers each get their own color (own switch).

## Profiles (`/cui` -> Profiles)

- **Profiles**: whole setups (settings, frame positions, module switches) saved by name, for example General and Healer. Pick one from the Profile dropdown at the top of the settings window or on the Profiles page; it loads when you press Reload UI. New, Copy, Rename, Delete, Export one profile as a text line and Import it as a new profile.
- **Swap by spec**: tie a profile to your Primary and Secondary spec; changing spec asks whether to load it. Character lists, run history, recruiter lists, Upgrade weights, talent plans and bug reports are shared by every profile.

## Settings window

- Sections sit on cards with gold headings; switch labels show the details in a softer color and a reload tag where a reload is needed. **Home** shows memory (per-addon list on mouseover), modules, profile and version tiles, then a Tools grid. Text uses the Barlow font.
- **Minimap & Bars**: Minimap (map and Minimap Button settings with a live preview) and Data Panels (Info Bar and Micro Menu, Text size, left panel follows the chat's width).
- **Layout mode Attach to**: pin a HUD piece to another one (player or target frame, resource bar, a cooldown bar). **Bottom data panels** (Info Bar page): readouts on two thin panels under the chat and meter, the micro menu behind a Menu button, a slim XP bar on the action bars.

## Tools (`/cui` -> Home)
- **Memory light**: shows addon memory in KB or MB with a green / yellow / red status.
- **Copy debug info**, **Export / Import settings** (one pasteable line), **Reset everything**, **View changelog**.
- **Conflicts**: lists addons that overlap with Cys's UI so you can turn one side off.

## More
- **Forever target and nameplate auras in combat**, drawn by the game into Cys's UI icons; **icon size settings** for target buffs/debuffs and nameplate debuffs.
- **Window stacking**: the settings, Friends and Heal Advisor windows open side by side with Blizzard's windows and push or close each other like Blizzard's own (switch under General).
- **Forever debuffs in combat**: target frame buffs and debuffs and your debuffs on nameplates keep working while the game locks aura details.
- **Forever map and quest log** fully skinned; **weapon imbue timer** on the Totem Bar; **Rockbiter counts as tank** for nameplate threat colors.
- **Upgrade leveling profiles (Forever only)** for every spec, shown only for your class, that switch by level; **Follow my talents** picks the set for your main talent tree. **Expertise** and **Armor Penetration** stats added.
- **Forever unit frames**: health and mana numbers and percentages, plus the **mana cost** of the spell you are casting.
- **Forever cast bars**: target and nameplate cast bars run off the game's own cast timer.
- **Kill Tracker** and **dropped totems** work in combat on Forever; skin errors link to **GitHub issues** with a click-to-copy box; settings search forgives longer words.
- **Character sheet** (WoW Forever): a clean near-black character window with word tabs under it, the average item level big above the stats, stat numbers in the color of their group, item level and enchant next to every slot. The older look is one switch away (Skins > Character: clean sheet look).
- **Forever skins**: the new character window and Blizzard's built-in damage meter, plus Forever's right-click menus.
- **Settings search** in the `/cui` top bar, and a **Cys's UI page under Options > AddOns**.
- **Heal prediction** on Forever uses real incoming heals from every healer.
- **Totem Bar**: macros option on its settings page; missing macros come back by themselves.
- **Consumables**: self-updating Food, Drink, HP Potion, MP Potion, Bandage and Healthstone macros (conjured first), plus a Consumable Bar (flask, elixirs, Well Fed food, weapon stones / oils, potions, healthstones, explosives: best item you carry, gold edge when the buff is missing, right-click to choose), a per-character restock list bought at vendors, the best food and water for your level kept at so many stacks, and a gold floor.
- **Gear picker** (WoW Forever, on by default): using a sharpening stone, weightstone, armor kit or enchant shows a small box at the mouse with the pieces you are wearing that it fits; click one to use it there. Any spell can go on your Cooldown bars by its ID.
- **Automation** (all off until ticked): fast loot, auto quests (Shift to pause), auto release in battlegrounds, Ding message, decline duels and guild charters, combat cursor ring, party quest-complete announce, group level check (LFG listing and inside dungeons), accept resurrections (not while the caster fights), skip cinematics (Shift to watch), hide red error spam.
- **Durability**: a small movable warning box in place of Blizzard's armor figure.
- **Minimap tracking menu**: right-click the minimap.
- **Quest reward coin**, **Kill Tracker** level-up alerts, **Combat Numbers** boxes with a Flash in place style.
- **Trainer recording** for building level-up guides.
- Module switches are **per character**; highlights and hover glows follow the **Border color**.

## Class support
What each class-dependent module covers today. Guides and class modules are added as they are made.

| Module | Supported | To add |
| --- | --- | --- |
| Level-Up Spells | Shaman: Earth Warden (tank), Enhancement, Elemental, Restoration; Paladin: Holy, Retribution, Protection; Druid: Feral, Bear (tank), Balance, Restoration; Hunter: Beast Mastery, Marksmanship, Survival; Mage: Arcane, Fire, Frost; Priest: Discipline, Holy, Shadow; Rogue: Assassination, Combat, Subtlety; Warlock: Affliction, Demonology, Destruction; Warrior: Arms, Fury, Protection (tank) | |
| Totems | Shaman | |
| Heal Advisor | Shaman, Priest, Druid, Paladin (healing spells) | Paladin Judgement/Holy Shock extras |
| Battle Shout alert | Warrior | |
| Interrupts, Waypoints, Upgrade, Damage Meter, Missing Buffs, Consumables, Automation, Durability | all classes | |

Once you visit your class trainer, the Shaman, Paladin, Druid, Hunter, Mage, Priest, Rogue, Warlock and Warrior guides use its real levels.
