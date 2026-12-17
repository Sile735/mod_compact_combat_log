// "Event+<record>": the details behind one part of a compact line (see CompactLog.addRecord)
// "Filter.<name>": the buttons of the strip at the bottom right of the combat log
local howTo = "\n\nLit: shown. Click to hide them, click again to show them.\nRight click: show only these. Right click again: show everything.";

::CompactLog.Mod.Tooltips.setTooltips({
	Event = ::MSU.Class.CustomTooltip(@(_data) ::CompactLog.getRecordTooltip(_data.ExtraData)),
	Report = {
		open = ::MSU.Class.BasicTooltip("Battle Report", "Opens a large window with the whole battle: every attack and skill in a table, the full log as text, and a summary for each character. The battle waits while it is open."),
		side = ::MSU.Class.BasicTooltip("Side", "Shows what everyone did, only your side, or only the enemies."),
		expected = ::MSU.Class.BasicTooltip("Expected hits", "The average of all the hit chances: how often these attacks should have hit. Compare it with the hits to see who was lucky.\n\nOnly attacks that had to roll count, for both."),
		taken = ::MSU.Class.BasicTooltip("Damage taken", "All hitpoints and armor lost, whatever the cause: attacks, bleeding, fire and so on."),
		dealt = ::MSU.Class.BasicTooltip("Damage dealt", "Hitpoints and armor the other side lost to this character. Damage to their own side does not count."),
		xp = ::MSU.Class.BasicTooltip("Experience", "The experience each of your men gained in this battle.\n\nThe bar runs from their level to the next one: dark is what they had before, gold is what they gained. A red line inside the bar is a new level reached."),
		injuries = ::MSU.Class.BasicTooltip("Injuries", "The injuries suffered in this battle, and the permanent ones of those who were struck down but lived.")
	},
	Tab = {
		log = ::MSU.Class.BasicTooltip("Combat Log", "Shows battle events as a compact text stream."),
		table = ::MSU.Class.BasicTooltip("Abilities Table", "Shows ability usages in battle as a table with character portraits, ability icons, hit chance and roll, damage done, and consequences.")
	},
	Filter = {
		search = ::MSU.Class.BasicTooltip("Search", "Opens a search box: only lines with the text you type stay in the log, such as a name, a skill or an injury.\n\nEnter: back to the battle, the search stays.\nEscape or click again: closes the search and shows everything."),
		hit = ::MSU.Class.BasicTooltip("Hits", "Attacks that landed: the damage, injuries and kills." + howTo),
		miss = ::MSU.Class.BasicTooltip("Misses", "Attacks that missed or only struck a shield." + howTo),
		skill = ::MSU.Class.BasicTooltip("Skills", "Skills used without an attack, like Shieldwall or Rally the Troops." + howTo),
		morale = ::MSU.Class.BasicTooltip("Morale", "Morale checks that happen on their own, outside of attacks and skills." + howTo),
		collapseMorale = ::MSU.Class.BasicTooltip("Open or close morale checks", "Closed, the morale checks of each line are folded into a short summary; hover it to see who, with their chance and roll.\n\nClick here to open or close them in every line, or click the summary of a line for that line only.\n\nHow they start is set in the mod's settings."),
		other = ::MSU.Class.BasicTooltip("Other", "Everything else: enemies sighted, turns, bleeding and the like." + howTo),
		ally = ::MSU.Class.BasicTooltip("Your side", "What your men and their allies do." + howTo),
		enemy = ::MSU.Class.BasicTooltip("Enemies", "What your enemies do." + howTo)
	}
});
