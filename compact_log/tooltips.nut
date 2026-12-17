// "Event+<record>": the details behind one part of a compact line (see CompactLog.addRecord)
// "Filter.<name>": the buttons of the strip at the bottom right of the combat log
local howTo = "\n\nLit: shown. Click to hide them, click again to show them.\nRight click: show only these. Right click again: show everything.";

::CompactLog.Mod.Tooltips.setTooltips({
	Event = ::MSU.Class.CustomTooltip(@(_data) ::CompactLog.getRecordTooltip(_data.ExtraData)),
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
