// MSU mod settings (Options > Mod Settings > Compact Combat Log)
local page = ::CompactLog.Mod.ModSettings.addPage("General");

page.addBooleanSetting("Enabled", true, "Compact combat log",
	"Merge the lines of one attack (roll, damage, injury, morale, kill, effects) into a single line with icons. Hover any part of a line for its details.\n\nSwitch off to get the normal combat log back, the battle report stays as it is. Takes effect with the next battle.");

// Not the ID of the old "ShowPassedMorale": its saved value would keep the old default for everyone who had it
page.addBooleanSetting("OnlyFailedMorale", true, "Show only failed morale checks",
	"Leave out morale checks that were passed, and those that changed nothing. Failed checks stay, and so does anyone whose morale rises.\n\nSwitch off to see every check with its chance and roll.");

page.addBooleanSetting("CollapseMorale", true, "Start with morale checks collapsed",
	"The morale checks of a line are folded into a short summary, such as \"3 allies failed\". Hover it to see who, click it to open or close the checks.\n\nSwitch off to have them open from the start. Either way, the button next to the morale filter at the bottom of the log opens or closes them all.");

page.addBooleanSetting("ShowRolls", true, "Show rolls",
	"Show the hit chance and the roll in the line, the roll behind a die. When off, only the hit chance is shown; the roll stays in the tooltip.");


page.addBooleanSetting("ShowBreakdown", true, "Show where the numbers come from",
	"In the details of an attack, list what makes up the attacker's skill and the target's defense: the base value, then every perk, effect, injury and item that raised or lowered it. Below that, the hit chance worked out step by step.\n\nDamage gets the same: the roll, everything that raised or lowered it on both sides, what the armor stopped and the sum.\n\nMorale checks get the same: the Resolve and what changed it, the bonus or penalty of the check and what caused it, adjacent enemies and allies, and the chance worked out step by step.\n\nSwitch off for shorter details. Takes effect with the next attack.");

page.addBooleanSetting("ShowFlavourText", false, "Show descriptive lines",
	"Keep the game's descriptive lines in an attack or skill, such as \"X's heavy throw knocks Y back\". They are left out by default, because the line already shows the same: the effects gained, who was knocked back and so on.");

::CompactLog.getSetting <- function( _id )
{
	return ::CompactLog.Mod.ModSettings.getSetting(_id).getValue();
}
