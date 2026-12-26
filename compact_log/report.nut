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
	CL.IsNormalLog = !CL.getSetting("Enabled");	// the log is built for the whole battle (event_log.js)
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

	// The current pictures of everyone still on the battlefield, and of the company after the battle
	function getPortraits()
	{
		local ret = {};
		local add = function( _entities )
		{
			foreach (entity in _entities)
			{
				try
				{
					if (entity.isAlive() && ::MSU.isKindOf(entity, "actor"))
						ret[entity.getID() + ""] <- entity.getImagePath();
				}
				catch (e) {}	// one without a picture: the window has a stand-in
			}
		};
		try { add(::Tactical.Entities.getAllInstancesAsArray()); }
		catch (e) { return null; }
		try { add(::World.getPlayerRoster().getAll()); }
		catch (e) {}			// a scenario has no company
		return ret;
	}

	// Where someone stands between two levels, before and after what they gained. Start and End: the experience at the
	// bar's ends, the level they had and the next one after where they are now. LevelUps: the levels reached on the way.
	// The game raises the level only after the battle, so it is worked out from the experience.
	function getXPBar( _bro, _gained )
	{
		local after = _bro.getXP(), before = ::Math.max(0, after - _gained);
		local ret = { Start = 0, Before = before, After = after, End = null, LevelUps = [] };
		foreach (xp in ::Const.LevelXP)
		{
			if (xp <= before)
			{
				ret.Start = xp;
			}
			else if (xp <= after)
			{
				ret.LevelUps.push(xp);
			}
			else
			{
				ret.End = xp;
				break;
			}
		}
		if (ret.End == null)
			ret.End = after;	// the highest level there is
		return ret;
	}

	// The experience each of your men gained in this battle, and the permanent injuries of those who were struck down
	// (they get them instead of dying, so no hit shows them)
	function getCompany()
	{
		local ret = [], seen = {};
		local add = function( _entities, _isStruckDown = false )
		{
			foreach (bro in _entities)
			{
				try
				{
					local isFallen = "getOriginalID" in bro;	// the stand-in for someone who died
					local id = isFallen ? bro.getOriginalID() : bro.getID();
					if (id in seen || (!isFallen && (!::MSU.isKindOf(bro, "player") || bro.isGuest() || (!_isStruckDown && !bro.isPlayerControlled()))))
						continue;
					local entry = { ID = id, XP = ::Math.floor(bro.getCombatStats().XPGained), Entity = null, Injuries = [] };
					if (!isFallen)
						entry.XPBar <- this.getXPBar(bro, entry.XP);
					if (!isFallen && bro.isAlive())
						entry.Entity = CL.Table.buildEntityData(bro);
					if (_isStruckDown)
					{
						foreach (s in bro.getSkills().query(::Const.SkillType.PermanentInjury))
						{
							if (s.isFresh())
								entry.Injuries.push({ Text = CL.Text.skill(s, bro) });
						}
					}
					seen[id] <- true;
					ret.push(entry);
				}
				catch (e) { ::logWarning("Compact Combat Log: battle report: " + e); }
			}
		}.bindenv(this);
		try
		{
			add(::Tactical.getSurvivorRoster().getAll(), true);
			add(::Tactical.Entities.getAllInstancesAsArray());
			add(::Tactical.getRetreatRoster().getAll());
			add(::Tactical.getCasualtyRoster().getAll());
		}
		catch (e) { ::logWarning("Compact Combat Log: battle report: " + e); }
		return ret;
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
		this.Screen.show({ IsInBattle = this.IsInBattle, CollapseMorale = CL.getSetting("CollapseMorale"), Portraits = this.getPortraits(), Company = this.getCompany() });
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
