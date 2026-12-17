// Compact Combat Log - preload / registration
// Merges the several combat log lines of one attack (roll, armor and HP damage, injury, morale checks, kill, effects
// gained or lost) into a single line with icons. Every part of the line can be hovered for the full details.
// Can be switched off in the mod settings, which brings back the normal log.

::CompactLog <- {
	ID = "mod_compact_combat_log",
	Name = "Compact Combat Log",
	Version = "0.7.3",	// keep in sync with the GitHub release tag
	GitHubURL = "https://github.com/Sile735/mod_compact_combat_log"
};

local requiredMods = [
	"mod_msu",
	"mod_modular_vanilla",	// the attack, damage and morale functions this mod hooks are the modularized ones
	"mod_nested_tooltips"	// hoverable names, icons and numbers inside log lines
];

::CompactLog.HooksMod <- ::Hooks.register(::CompactLog.ID, ::CompactLog.Version, ::CompactLog.Name);
::CompactLog.HooksMod.require(requiredMods);

// ">" = load AFTER these mods. Version constraints are stripped down to the mod ID.
local queueLoadOrder = [];
foreach (requirement in requiredMods)
{
	local idx = requirement.find(" ");
	queueLoadOrder.push(">" + (idx == null ? requirement : requirement.slice(0, idx)));
}
// Optional: after Reforged, which also hooks checkMorale (ignored when Reforged is not installed)
queueLoadOrder.push(">mod_reforged");

::CompactLog.HooksMod.queue(queueLoadOrder, function() {
	::CompactLog.Mod <- ::MSU.Class.Mod(::CompactLog.ID, ::CompactLog.Version, ::CompactLog.Name);

	// In-game "new version available" notification via MSU
	::CompactLog.Mod.Registry.addModSource(::MSU.System.Registry.ModSourceDomain.GitHub, ::CompactLog.GitHubURL);
	::CompactLog.Mod.Registry.setUpdateSource(::MSU.System.Registry.ModSourceDomain.GitHub);

	::include("compact_log/load.nut");

	::Hooks.registerJS("ui/mods/mod_compact_combat_log/event_log.js");
	::Hooks.registerJS("ui/mods/mod_compact_combat_log/battle_report.js");
	::Hooks.registerCSS("ui/mods/mod_compact_combat_log/event_log.css");
	::Hooks.registerCSS("ui/mods/mod_compact_combat_log/battle_report.css");
});

// The hooks go in the Late bucket so that they wrap Modular Vanilla's and Reforged's versions of the same functions
// (Modular Vanilla replaces attackEntity outright, which would drop a hook applied before it).
::CompactLog.HooksMod.queue(queueLoadOrder, function() {
	::includeFiles(::IO.enumerateFiles("compact_log/hooks"));
}, ::Hooks.QueueBucket.Late);
