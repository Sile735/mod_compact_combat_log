# Compact Combat Log

A **Battle Brothers** mod that turns each attack in the combat log into **one line**: who attacks with what, whom, the chance and the roll, the armor and hitpoint damage, injuries, morale checks, the kill and the effects gained or lost. Icons keep it short, and **every part of the line can be hovered** for the full details.

```
Hedge Knight » Smite » Orc Warrior  ◎75% ⚄33 · ⛨ ▣-210(90) ♥-27(173) · Staggered · ⚑62% ⚄71 Wavering
```

Screenshots:

<img width="1072" height="628" alt="image" src="https://github.com/user-attachments/assets/5fb83143-5d0e-4c9e-85fb-688bd9bd1c5d" />


Abilities Table tab:

![Abilities Table tab](abilities_table_log.png)


Post Battle Summary:

<img width="2827" height="1731" alt="image" src="https://github.com/user-attachments/assets/2e57d52a-b2bd-4838-bacf-4c49609104ea" />


---

## Features

- **One line per attack** instead of four or five. A ranged hit that lands after the arrow flies still joins its attack's line.
- **One line per skill used**: `Guy » Shieldwall  ▣+20(45) ▤+20(40) · Shieldwall` names who used what (on whom), the stats it changed and the effects it gave. Hover the first stat for before and after, Action Points spent and Fatigue built. Skills the normal log does not mention (Rotation, Footwork, ...) are shown too.
- **Hover for details:**
  - **Names**: the character's tooltip, with an arrow pointing at them on the battlefield
  - **Skills, effects and injuries**: their normal tooltips
  - **Hit chance**: the attacker's skill, the target's defense, the chance and the roll. With **where the numbers come from** (on by default), one short line per step:
    - the skill and the defense: the base value, then every perk, effect, injury, morale state and item that changed it, by name (`+4 Strength in Numbers`, `+25 Kite Shield`, `×0.7 Nighttime`)
    - **Reach** (Reforged) with its calculation: your Reach, the target's, and what a shield or perk ignores (`+5 Reach Advantage 1 (8 - 5 - 2 shield)`, `-9 Reach Advantage -2 (4 - 7 + 1 Nimble)`)
    - the game's own defense steps: a shield that does not count against the attack, defense above 50 counting half, being surrounded
    - the distance penalty with its per-tile sources, height, stray shots
    - the sum: `89 - 1 - 84 - 10 = -6 → 5 - 15 = -10, minimum 5%`

    Anything no perk, effect or item accounts for shows as "other", so the lines always add up to the number the game used. With the setting off, the details show the game's own hit factors instead.
  - **Damage**: worked out like the hit chance, one short line per step, then armor and hitpoints before and after, fatigue:
    - the **roll** and where its range comes from (`Rolled 92 of 85 to 100 Greatsword`), then everything that raised or lowered it by name, on both sides (`×1.2 Executioner`, `×0.45 Nimble (target)`), and the sum: `92 ×1.2 ×0.45 = 49.7`
    - the **damage to armor**, which the game rolls separately, in the same way
    - how much **ignores armor**: the skill's own share, perks, and what the target's armor attachments take off
    - the **hitpoint damage**: what gets through the armor, what is left over once the armor is destroyed, a head hit: `(31.5 + 18.5) ×1.65 = 82.5`
  - **Morale**: worked out like the hit chance, one short line per step, then the roll and the state before and after:
    - the **Resolve**: the base value, then every perk, effect, injury and item that changed it, by name
    - bonuses for **this kind of check** (losing or gaining morale, mental attacks), by name
    - the **bonus or penalty** of the check (the game calls it its difficulty; it is simply added to the chance) and what caused it: a hit (`-20 hitpoints lost (50%)`), an ally or enemy falling (and how far away), an ally fleeing, **Rally the Troops** (`+24 40% of Hedge Knight's Resolve`, `-20 distance 2`), a skill, rallying while fleeing; and anything that scales it
    - **adjacent enemies** (3 each, plus their Threat, by name) and **adjacent allies**
    - the sum: `(62 + 15) - 12 - 11 + 3 = 57`
- **More information than the normal log:**
  - morale checks with their chance and roll; also those that **pass**, if you want them (a setting)
  - remaining armor and hitpoints after each hit
  - how the target died (decapitated, smashed, ...)
  - effects **gained or lost** during the attack, by the attacker, the target and anyone next to them (Staggered, Dazed, Shieldwall ended, ...), and who was **knocked back** or **pulled**
  - shield damage and what is left of the shield
  - rerolled defense rolls

 <img width="393" height="590" alt="image" src="https://github.com/user-attachments/assets/f24e312c-217a-4c69-a08b-118a972f0349" />


- **No repeated words:** the game's descriptive lines ("X's heavy throw knocks Y back") are left out, since the line already shows the effects and the knock back. A setting keeps them. Anything else written during an attack (by the game or other mods) stays in the same line, in italics.
- **Morale checks fold into a summary**, such as `3 allies failed, 2 enemies succeeded`, so a death or a rout does not flood the log. Hover it to see who, with the chance, the roll and the change. Click it to open or close the checks of that line; the arrow button next to the morale filter does it for every line. A setting says whether they start open or folded. A search still finds what is inside.
- **Abilities table tab**: switch between the **Log** text stream and the **Abilities** table at the top of the combat log. Each ability usage is shown as a structured row (with multi-target and stray-shot attacks grouped together) with columns for **User** (portrait), **Skill** (icon), **Target** (portrait), **Hit %** (chance and roll color-coded by hit/miss/shield), **Damage**, and **Consequences** (each affected character shown by portrait with broken shields, destroyed armor, injuries, kills, status effects, displacement, stat changes, and morale checks, folded into a badge when there are several). All tooltips, filters, and search work in both tabs. The table stays at the newest row until you scroll up to read older ones.
- **Battle report**: a large window with the whole battle, for a closer look. Open it with the button below the log's arrow, with **N** (can be changed in the mod's keybinds), or with the **Battle Report** button on the screen after a battle. The battle waits while it is open; N, Escape or the X closes it.
  - **Table**: every skill used, round by round, with names, backgrounds, weapons, roll and chance, result, armor and hitpoints lost (and left), and effects.
  - **Text**: every line of the log, from the first round on.
  - **Summary**: per character the attacks, the hits next to the hits to be **expected** from the chances (green for clearly lucky, red for unlucky), damage dealt and taken, kills, experience gained and injuries. Click a column to sort by it.
  - Filters, a choice of side and a search at the bottom; the details on hover work as in the log.
- **Filters and search** in a small strip at the bottom right of the log:
  - Hits, misses, skills, morale, other, your side, enemies. Lit buttons are shown; click one to hide those lines, click again to show them. Right click shows only that one. Your choice is remembered.
  - The magnifier opens a search box: only lines with your text stay (a name, a skill, an injury), with the text marked in yellow. While you type, the game's hotkeys are off; Enter goes back to the battle, Escape closes the search.
  - The log can still be made bigger with its usual button.
- **Kills at a glance**: a skull for a kill (with **DEAD** in red for one of your brothers, a plain "dead" for anyone else), a red cross for a brother struck down (alive, with a permanent injury). Hover for how it happened (decapitated, smashed, ...).
- **Destroyed armor** shows as the piece's own picture, crossed out.
- **Sighted enemies in one line**: `Discovered: Footman (5), Archer (2)` instead of a line per enemy. Hover the eye for the full list.
- **Less noise**: "Not enough Action Points!" and "Too much fatigue!" are left out (the game already shows them where you clicked), heals become `♥+5`, and there are no blank lines between entries.
- Damage and morale outside attacks (bleeding, an ally dying at the end of a turn) get their own compact line.
- Hidden enemies stay hidden: the line only shows what the normal log would show.

Search Bar:

<img width="1043" height="643" alt="image" src="https://github.com/user-attachments/assets/b3fe49a4-38f7-448a-ad8a-085066541b85" />



## Settings

Options > Mod Settings > Compact Combat Log:

- **Compact combat log**: on/off. Off gives you the normal combat log back, the battle report stays as it is. Takes effect with the next battle.
- **Show only failed morale checks**: leaves out checks that were passed or changed nothing (on by default). Anyone whose morale rises is still shown.
- **Start with morale checks collapsed**: folded into the summary from the start (on by default), or open.
- **Show rolls**: show the roll next to the hit chance behind a die (e.g. 75% ⚄33).
- **Show where the numbers come from**: the breakdown of the hit chance, the damage and the morale checks in the details (on by default).
- **Show descriptive lines**: keep the game's descriptive lines in attacks and skills (off by default).

---

## Requirements

- Modern Hooks
- Modding Standards and Utilities (MSU)
- Modular Vanilla
- Nested Tooltips

Made and tested with Reforged; it should also work without it.

## Compatibility

- **Morale Check Log**: not needed with this mod (morale checks are already shown). Its lines would appear twice, so disable it.
- Mods that write their own combat log lines keep working: their lines join the line of the attack they belong to.

## Installation

Download the zip from the latest [release](../../releases) and put it (unextracted) into the game's `data` folder.
The mod only changes how the log looks and is **safe to add to or remove from an existing savegame**.

---

## Changelog

**0.7.5**
- Abilities table: the dead show a skull instead of an empty portrait, like in the battle report, also in rows drawn before they died. Enemies who fled show their initials when the table is opened again.
- Other mods can add a short note to an attack's line instead of a log line of their own (`::CompactLog.tagNextAttack`). Reforged New Weapon Masteries uses it: Tempo's "strikes first" now sits in the counter-attack's line, with the chance and roll in its tooltip.

**0.7.4**
- Faster: the log no longer slows the game down in long battles.

**0.7.3**
- Battle report: the experience gained shows as a bar between the levels, with what your men had before, what they gained, and a red line where a new level was reached.

**0.7.2**
- Battle report: the dead show a skull instead of an empty portrait, everyone else keeps their current portrait, and enemies who are gone show their initials.
- Battle report: the Summary also lists the **experience** your men gained and everyone's **injuries**.
- The details of a hit are split by fine lines into the hitpoint damage roll, the armor damage roll (the game rolls them separately), what ignores armor, and the result. A weapon that is the only source of a roll stands next to it.
- Fixed "Only 43 armor to destroy" showing when plenty of armor was left.

**0.7.1**
- The lines of the log scroll between the tabs and the filter buttons instead of showing through behind them.
- Without Reforged, the closed log is tall enough again to show its newest lines.

**0.7.0**
- New **battle report**: a large window with the whole battle as a table, as text, and summed up per character (hits against expected hits, damage dealt and taken, kills). Open it with the button below the log's arrow, with N, or from the screen after a battle.

**0.6.0**
- New **Abilities** tab next to the log: a table with a row for every skill used, with portraits, skill icons, hit chance and roll, damage and consequences (by [kovasap](https://github.com/kovasap)).
- Shield damage done by skills such as Split Shield shows in the table.
- "No Ammunition" no longer shows for a crossbow or handgonne that only needs to be reloaded.
- Fix: effects gained from an attack on several targets could show a second time on the line of the last target.

**0.5.0**
- New setting **Show only failed morale checks**, on by default: passed checks and those that changed nothing are left out. It replaces "Show passed morale checks".
- **Morale checks fold into a summary** (`3 allies failed, 2 enemies succeeded`). Hover it to see who, with the chance, the roll and the change. Click it to open or close that line's checks, or use the new arrow button next to the morale filter for all lines. New setting **Start with morale checks collapsed** (on by default).

**0.4.0**
- **Damage shows where the numbers come from**, like the hit chance: the roll and the weapon behind it, every perk, effect, trait, injury and item that raised or lowered the damage (the attacker's and the target's, by name), the separate roll against armor, how much ignores armor and why, what the armor stopped, head hits, and the sums. Part of the "Show where the numbers come from" setting.

**0.3.2**
- The Reach bonus or penalty in the attack details shows its calculation: your Reach minus the target's, minus what their shield ignores, e.g. `+5 Reach Advantage 1 (8 - 5 - 2 shield)`. Against longer Reach it is negative, with any perk that ignores part of it named.

**0.3.1**
- Search marks your text in yellow in every line it finds, like a highlighter on the page.
- Fix: large battles could lag hard when a death or a rout made many characters check morale at once. The morale details are now worked out much faster, only for checks that actually happen, and once per character until something changes their stats. They read exactly as before.

**0.3.0**
- **Morale checks show where the numbers come from**, like the hit chance of an attack: the Resolve with every perk, effect and item that changed it, the bonuses against this kind of check, the check's bonus or penalty (the game's "difficulty") split into its causes (a hit, a death nearby, an ally fleeing, Rally the Troops and its distance, ...), the adjacent enemies and allies, and the sum. Part of the "Show where the numbers come from" setting.
- Only your own brothers' deaths stand out on the line (**DEAD**, bold, underlined, red); an enemy's death just says "dead".

**0.2.2**
- A killing blow now says so on the line: **DEAD** in red, or **Struck down** in gold for a brother who survives it, both bold and underlined, next to the icon.

**0.2.1**
- Fix: a trait or injury could be listed several times in the attack details, balanced by an "other" line (e.g. three times "-5 Brute" and "+10 other" for a character with Nimble or Poise). Only the changes to the character's actual numbers are listed now.

**0.2.0**
- Attack details show where the numbers come from: the attacker's skill and the target's defense from their base value through every perk, effect, injury, morale state and item (by the item's name), the shield, soft cap and surround steps, the distance penalty with its per-tile sources, height, stray shots, and the sum that gives the chance. New setting "Show where the numbers come from" (on by default); off gives the 0.1.1 details back.

**0.1.1**
- Rolls are shown behind a die instead of a dot, in attacks, rerolls and morale checks; hover the die for the details

**0.1.0**
- First version: attacks, skill uses, damage, injuries, kills, morale checks, effects and shield hits in one line, with tooltips
