# Compact Combat Log

A **Battle Brothers** mod that turns each attack in the combat log into **one line**: who attacks with what, whom, the chance and the roll, the armor and hitpoint damage, injuries, morale checks, the kill and the effects gained or lost. Icons keep it short, and **every part of the line can be hovered** for the full details.

```
Hedge Knight » Smite » Orc Warrior  ◎75% ⚄33 · ⛨ ▣-210(90) ♥-27(173) · Staggered · ⚑62% ⚄71 Wavering
```

---

## Features

- **One line per attack** instead of four or five. A ranged hit that lands after the arrow flies still joins its attack's line.
- **One line per skill used**: `Guy » Shieldwall  ▣+20(45) ▤+20(40) · Shieldwall` names who used what (on whom), the stats it changed and the effects it gave. Hover the first stat for before and after, Action Points spent and Fatigue built. Skills the normal log does not mention (Rotation, Footwork, ...) are shown too.
- **Hover for details:**
  - **Names**: the character's tooltip, with an arrow pointing at them on the battlefield
  - **Skills, effects and injuries**: their normal tooltips
  - **Hit chance**: the attacker's skill, the target's defense, every hit chance factor, the chance and the roll
  - **Damage**: the damage dealt, how much of it ignores armor, the head multiplier, armor and hitpoints before and after, fatigue
  - **Morale**: the Resolve, the difficulty, adjacent enemies and allies, the chance, the roll and the state before and after
- **More information than the normal log:**
  - morale checks that **pass** (the normal log only shows changes), with their chance and roll
  - remaining armor and hitpoints after each hit
  - how the target died (decapitated, smashed, ...)
  - effects **gained or lost** during the attack, by the attacker, the target and anyone next to them (Staggered, Dazed, Shieldwall ended, ...), and who was **knocked back** or **pulled**
  - shield damage and what is left of the shield
  - rerolled defense rolls
- **No repeated words:** the game's descriptive lines ("X's heavy throw knocks Y back") are left out, since the line already shows the effects and the knock back. A setting keeps them. Anything else written during an attack (by the game or other mods) stays in the same line, in italics.
- **Filters and search** in a small strip at the bottom right of the log:
  - Hits, misses, skills, morale, other, your side, enemies. Lit buttons are shown; click one to hide those lines, click again to show them. Right click shows only that one. Your choice is remembered.
  - The magnifier opens a search box: only lines with your text stay (a name, a skill, an injury). While you type, the game's hotkeys are off; Enter goes back to the battle, Escape closes the search.
  - The log can still be made bigger with its usual button.
- **Kills at a glance**: a skull for a kill, a red cross for a brother struck down (alive, with a permanent injury). Hover for how it happened (decapitated, smashed, ...).
- **Destroyed armor** shows as the piece's own picture, crossed out.
- **Sighted enemies in one line**: `Discovered: Footman (5), Archer (2)` instead of a line per enemy. Hover the eye for the full list.
- **Less noise**: "Not enough Action Points!" and "Too much fatigue!" are left out (the game already shows them where you clicked), heals become `♥+5`, and there are no blank lines between entries.
- Damage and morale outside attacks (bleeding, an ally dying at the end of a turn) get their own compact line.
- Hidden enemies stay hidden: the line only shows what the normal log would show.

## Settings

Options > Mod Settings > Compact Combat Log:

- **Compact combat log**: on/off. Off gives you the normal combat log back.
- **Show passed morale checks**: also show morale checks that changed nothing.
- **Show rolls**: show the roll next to the hit chance behind a die (e.g. 75% ⚄33).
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

**0.1.1**
- Rolls are shown behind a die instead of a dot, in attacks, rerolls and morale checks; hover the die for the details

**0.1.0**
- First version: attacks, skill uses, damage, injuries, kills, morale checks, effects and shield hits in one line, with tooltips
