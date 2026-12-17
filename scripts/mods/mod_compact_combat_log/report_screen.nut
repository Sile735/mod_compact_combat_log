// The battle report window (ui/mods/mod_compact_combat_log/battle_report.js). What opens and closes it: compact_log/report.nut
this.report_screen <- ::inherit("scripts/mods/msu/ui_screen", {
	m = {
		ID = "CompactLogReport"
	},

	// The button next to the log, the one on the result screen, and the window's own X
	function onOpenPressed()
	{
		::CompactLog.Report.open();
	}

	function onClosePressed()
	{
		::CompactLog.Report.close();
	}

	// While its search box has the keyboard, the keys go nowhere else (hooks/states/tactical_state.nut)
	function onSearchFocus( _value )
	{
		::CompactLog.IsSearchFocused = _value == true;
	}
});
