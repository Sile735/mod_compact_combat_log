// The battle report: a large window with the whole battle as a table, as text, and summed up per character.
// The UI keeps the history itself (battle_report.js); this side opens and closes the window and stops the game meanwhile.

local CL = ::CompactLog;

CL.BattleCount <- 0;
CL.BattleID <- "";				// tells the UI when a new battle starts, so that it forgets the one before
CL.AnnouncedBattle <- null;

CL.startBattle <- function()
{
	CL.BattleID = ++CL.BattleCount + "-" + ::Time.getRealTimeF();
	CL.AnnouncedBattle = null;
}

CL.getRound <- function()
{
	if (!("TurnSequenceBar" in ::Tactical) || ::MSU.isNull(::Tactical.TurnSequenceBar))
		return 1;
	return ::Math.max(1, ::Tactical.TurnSequenceBar.getCurrentRound());
}

CL.Report <- {
	Screen = null,
	IsOpen = false,
	WasPaused = false,
	IsInBattle = false,		// opened during the fight, not from the result screen

	function canOpen()
	{
		if (this.IsOpen || this.Screen == null || !this.Screen.isConnected() || this.Screen.isVisible() || this.Screen.isAnimating())
			return false;
		if (!("Tactical" in ::getroottable()) || !::Tactical.isActive() || ::MSU.isNull(::Tactical.State))
			return false;
		local state = ::Tactical.State;
		if (state.isInLoadingScreen() || state.isInCharacterScreen())
			return false;
		if (this.isResultScreenVisible())
			return !state.m.TacticalCombatResultScreen.isAnimating();
		return !state.isBattleEnded() && !state.m.MenuStack.hasBacksteps();
	}

	function isResultScreenVisible()
	{
		local screen = ::Tactical.State.m.TacticalCombatResultScreen;
		return screen != null && screen.isVisible();
	}

	function open()
	{
		if (!this.canOpen())
			return false;

		CL.getJSHandle();	// a battle without any line yet: the UI must not show the one before
		local state = ::Tactical.State;
		this.IsInBattle = !this.isResultScreenVisible();
		if (this.IsInBattle)
		{
			state.cancelCurrentAction();
			this.WasPaused = state.m.IsGamePaused;
			state.setPause(true);
		}
		::Tooltip.hide();
		::Cursor.setCursor(::Const.UI.Cursor.Hand);
		this.IsOpen = true;
		state.m.MenuStack.push(function() {
			::CompactLog.Report.onClosed();
		}, function() {
			return !::CompactLog.Report.Screen.isAnimating();
		});
		this.Screen.show({ IsInBattle = this.IsInBattle, CollapseMorale = CL.getSetting("CollapseMorale") });
		return true;
	}

	function close()
	{
		return this.IsOpen && ::Tactical.State.m.MenuStack.pop();
	}

	// The menu stack dropped the window: by close(), or because the battle's state ends
	function onClosed()
	{
		this.IsOpen = false;
		CL.IsSearchFocused = false;
		::Tooltip.hide();
		try { this.Screen.hide(); }
		catch (e) { ::logError("Compact Combat Log: closing the battle report: " + e); }
		if (this.IsInBattle && !this.WasPaused && !::MSU.isNull(::Tactical.State))
			::Tactical.State.setPause(false);
	}

	// True for the key that opens the window (the last key of a combination), so that it closes it too
	function isOwnKey( _key )
	{
		local id = _key.getKey().tostring();
		if (!(id in ::MSU.Key.KeyMapSQ))
			return false;
		foreach (combination in this.Keybind.getRawKeyCombinations())
		{
			local parts = split(combination, "+");
			if (parts.len() != 0 && parts.top() == ::MSU.Key.KeyMapSQ[id])
				return true;
		}
		return false;
	}

	// Nothing else gets a key while the window is open
	function onKeyInput( _key )
	{
		if (_key.getState() == 0 && (_key.getKey() == 41 || this.isOwnKey(_key)))
			this.close();
		return true;
	}
};

CL.Report.Keybind <- CL.Mod.Keybinds.addSQKeybind("ToggleReport", "n", ::MSU.Key.State.Tactical, function() {
	return ::CompactLog.Report.open();
}, "Open the battle report", null, "Opens the battle report: the whole battle as a table, as text, and summed up per character. The battle waits while it is open. Also on the screen after a battle.");

CL.Report.Screen = ::new("scripts/mods/mod_compact_combat_log/report_screen");
::MSU.UI.registerConnection(CL.Report.Screen);
