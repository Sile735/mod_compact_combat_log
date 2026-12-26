// Core of the compact log: event frames, capturing the normal log lines, tooltip records, sending to the UI.
//
// How it works
// - An "event" is one log line, e.g. one attack. Each event has an ID, and the UI keeps one line per ID.
// - Parts of an event ("fragments": roll, damage, morale, kill, effects) are sent to the UI as they happen and are
//   appended to the event's line. A ranged hit lands after the projectile flies, so its damage arrives later than
//   the roll; the UI still finds the right line by the ID.
// - While a hooked function runs (attack, damage, morale check), the lines that the game itself writes to the log
//   are captured instead of being shown. The hook then sends its own compact fragment and drops the game lines it
//   replaces. Any other captured line (from other mods, rare vanilla cases) is kept and shown in the same line, so
//   nothing is lost.
// - Visibility follows the game: a fragment for damage or a morale change is only sent when the game itself wrote
//   a line for it (hidden enemies stay hidden).
// - Details for the tooltips are stored as plain text in "records", referenced by ID from the line.

local CL = ::CompactLog;

CL.Captures <- [];			// stack of arrays: game log lines captured while a hooked function runs
CL.Frames <- [];			// stack of open event frames (see openFrame)
CL.NextEventID <- 0;
CL.NextRecordID <- 0;
CL.Records <- {};			// record ID -> { Title, Lines = [{ Icon, Text }] }
CL.RecordOrder <- [];		// record IDs, oldest first (the oldest are dropped past MaxRecords)
CL.MaxRecords <- 6000;		// enough for a whole battle: the battle report keeps every line hoverable
CL.LastEventByUser <- {};	// entity ID -> event ID of its latest attack (shield hits of projectiles land later)
CL.AmbientFrame <- -1;		// game frame of the current "ambient" event (fragments outside any attack)
CL.AmbientID <- null;
CL.DamageDepth <- [];		// entity IDs whose onDamageReceived is running (subclasses call the base version)
CL.LastFatality <- {};		// entity ID -> fatality type chosen when it died
CL.Buffers <- [];			// stack of held-back fragments (see beginBuffer)

CL.IsNormalLog <- false;	// the log keeps the game's own lines, the compact ones go to the battle report only

CL.isActive <- function()
{
	return ("Tactical" in ::getroottable()) && ::Tactical.isActive();
}

// ---------------------------------------------------------------- capturing the game's own log lines

CL.beginCapture <- function()
{
	CL.Captures.push([]);
}

CL.endCapture <- function()
{
	return CL.Captures.pop();
}

CL.isCapturing <- function()
{
	return CL.Captures.len() != 0;
}

CL.captureLine <- function( _text )
{
	CL.Captures.top().push(_text);
}

// Calls _function (with _env as `this`) while capturing the game's log lines.
// Returns { Result, Lines }. A thrown error is passed on after the capture is closed, with the lines shown as usual.
CL.callCapturing <- function( _env, _function, _args )
{
	CL.beginCapture();
	local result, error = null;
	try
	{
		local args = [_env];
		args.extend(_args);
		result = _function.acall(args);
	}
	catch (e)
	{
		error = e;
	}
	local lines = CL.endCapture();
	if (error != null)
	{
		foreach (line in lines)
			CL.passLine(line);
		throw error;
	}
	return { Result = result, Lines = lines };
}

// A captured line that was not replaced: goes to the enclosing capture, or to the log as a normal line
CL.passLine <- function( _text )
{
	if (CL.isCapturing())
		CL.captureLine(_text);
	else
		CL.writeRaw(_text);
}

// ---------------------------------------------------------------- talking to the UI

CL.getJSHandle <- function()
{
	// ::Tactical.EventLog is a WeakTableRef to the log module (tactical_screen.nut)
	if (!("EventLog" in ::Tactical) || ::MSU.isNull(::Tactical.EventLog))
		return null;
	local module = typeof ::Tactical.EventLog == "instance" ? ::Tactical.EventLog.get() : ::Tactical.EventLog;
	local handle = module.m.JSHandle;
	if (handle != null && CL.AnnouncedBattle != CL.BattleID)
	{
		CL.AnnouncedBattle = CL.BattleID;
		handle.asyncCall("CL_newBattle", CL.BattleID);
	}
	return handle;
}

// A normal log line, as the game would write it. The normal log has it already: then only for the report.
CL.writeRaw <- function( _text )
{
	CL.Discovery = null;
	local handle = CL.getJSHandle();
	if (handle != null)
		handle.asyncCall(CL.IsNormalLog ? "CL_logToReport" : "log", _text);
}

// Appends a fragment to the line of event _eventID (the UI creates the line if needed).
// _kind: a CSS hint for the UI (head, roll, damage, kill, morale, morale-summary, stats, effects, shield, extra).
// _side: whose line it is for the filter buttons ("ally" or "enemy"), from the first fragment that names one.
// _cat: the line's category for the filter buttons (hit, miss, skill, morale, other); by default from _kind.
// _replace: the text replaces the whole line instead of being added to it.
CL.send <- function( _eventID, _text, _kind = "part", _side = null, _cat = null, _replace = false )
{
	if (_text == null || _text == "")
		return;
	if (CL.Buffers.len() != 0)
	{
		CL.Buffers.top().push([_eventID, _text, _kind, _side, _cat, _replace]);
		return;
	}
	CL.Discovery = null;	// any other line ends a line of sighted enemies (addDiscovery keeps its own going)
	local handle = CL.getJSHandle();
	if (handle != null)
		handle.asyncCall("CL_addFragment", { EventID = _eventID + "", Text = _text, Kind = _kind, Side = _side, Cat = _cat, Replace = _replace, CollapseMorale = CL.getSetting("CollapseMorale"), Round = CL.getRound() });
}

// Sends a structured UI message (used by the Abilities table), respecting active buffers so updates arrive in order.
CL.sendUI <- function( _method, _payload )
{
	if (CL.Buffers.len() != 0)
	{
		CL.Buffers.top().push({ UI = true, Method = _method, Payload = _payload });
		return;
	}
	local handle = CL.getJSHandle();
	if (handle != null)
		handle.asyncCall(_method, _payload);
}

CL.sideOf <- function( _entity )
{
	if (_entity == null || ::MSU.isNull(_entity))
		return null;
	return _entity.isAlliedWithPlayer() ? "ally" : "enemy";
}

// Holding fragments back: the damage hook only knows its result after the game function returns, but the morale
// checks and kills inside it send their fragments earlier. They are held back and sent after the damage fragment,
// so the line reads in the order things happened.
CL.beginBuffer <- function()
{
	CL.Buffers.push([]);
}

CL.endBuffer <- function()
{
	return CL.Buffers.pop();
}

CL.flushBuffer <- function( _buffer )
{
	foreach (f in _buffer)
	{
		if (typeof f == "table" && "UI" in f)
			CL.sendUI(f.Method, f.Payload);
		else
			CL.send(f[0], f[1], f[2], f[3], f[4], f[5]);
	}
}

// Lines captured during an event that no hook replaced: shown in the event's own line, in italics
// Lines that only tell in words what the line already shows (names, effects, knock back), such as
// "X's heavy throw knocks Y back" or "X throws dirt in Y's face", are left out unless the setting keeps them:
// a line of an attack or skill is dropped when it names who attacked or was attacked.
CL.EventNames <- {};		// event ID -> colorized names of the user and the target
CL.EventNamesOrder <- [];

CL.setEventNames <- function( _eventID, _entities )
{
	if (!(_eventID in CL.EventNames))
	{
		CL.EventNames[_eventID] <- [];
		CL.EventNamesOrder.push(_eventID);
		if (CL.EventNamesOrder.len() > 100)
			delete CL.EventNames[CL.EventNamesOrder.remove(0)];
	}
	foreach (e in _entities)
	{
		if (e != null && !::MSU.isNull(e))
			CL.EventNames[_eventID].push(::Const.UI.getColorizedEntityName(e));
	}
}

CL.isFlavour <- function( _eventID, _line )
{
	if (!(_eventID in CL.EventNames) || CL.getSetting("ShowFlavourText"))
		return false;
	foreach (name in CL.EventNames[_eventID])
	{
		if (_line.find(name) != null)
			return true;
	}
	return false;
}

CL.sendExtras <- function( _eventID, _lines )
{
	foreach (line in _lines)
	{
		if (CL.isFlavour(_eventID, line))
			continue;
		local isHeal = line.find(" heals for ") != null;
		line = CL.rewriteLine(line);
		if (line != null)
		{
			CL.send(_eventID, line, "extra");
			if (isHeal)
				CL.Table.onHeal(_eventID, line);
		}
	}
}

// ---------------------------------------------------------------- loose lines

// Lines the normal log writes outside of what this mod hooks. Returns the compact text, or null to drop the line.
CL.FeedbackLines <- [
	"Not enough Action Points!",	// the game already shows this where you clicked
	"Too much fatigue!"
];
CL.rewriteLine <- function( _text )
{
	// No blank lines around entries: the UI spaces the lines itself
	local text = ::strip(_text);
	if (text == "")
		return null;

	foreach (f in CL.FeedbackLines)
	{
		if (text.find(f) != null)
			return null;
	}

	// Plain text searches: the game's regexp does not handle "^" reliably
	local T = CL.Text;

	// "<name> heals for 5 points" -> "<name> +5 hitpoints"
	local i = text.find(" heals for ");
	if (i != null)
	{
		local rest = text.slice(i + 11);
		local end = rest.find(" point");
		if (end != null)
			return text.slice(0, i) + " " + T.icon("ui/icons/health.png") + T.color("+" + rest.slice(0, end), T.Positive);
	}

	// "<name>'s <armor> is hit for [b]75[/b] damage and has been destroyed!" -> "<name> -75 <armor> x"
	i = text.find(" is hit for [b]");
	local j = text.find("[/b] damage and has been destroyed!");
	local k = text.find("'s ");
	if (i != null && j != null && k != null && k < i)
		return text.slice(0, k) + " " + T.icon("ui/icons/armor_damage.png") + "-" + text.slice(i + 15, j) + " " + T.color(text.slice(k + 3, i) + " ×", T.Negative);

	return text;
}

// ---------------------------------------------------------------- events and frames

CL.newEventID <- function()
{
	return "e" + (++CL.NextEventID);
}

// The event that fragments belong to right now: the innermost open frame, or else an "ambient" event that groups
// everything happening in the same game frame (e.g. bleeding at the end of a turn and the morale checks it causes).
CL.getCurrentEventID <- function()
{
	if (CL.Frames.len() != 0)
		return CL.Frames.top().ID;

	local frame = ::Time.getFrame();
	if (frame != CL.AmbientFrame || CL.AmbientID == null)
	{
		CL.AmbientFrame = frame;
		CL.AmbientID = "a" + (++CL.NextEventID);
	}
	return CL.AmbientID;
}

CL.getCurrentFrame <- function()
{
	return CL.Frames.len() != 0 ? CL.Frames.top() : null;
}

// Opens a frame for event _eventID. While it is open, the game's log lines are captured, and the status effects of
// the given entities are compared before/after to show what each one gained or lost. A frame of an event that is
// already open (a melee hit runs inside its attack) only captures.
CL.openFrame <- function( _eventID, _entities )
{
	local frame = {
		ID = _eventID,
		UseID = _eventID,		// groups multi-target / multi-hit attacks under the same ability usage in the table
		IsOwner = true,
		Snapshots = {},
		TargetID = null,
		AttackInfo = null,
		PrintedRoll = null,
		UserID = null,
		IsUse = false,			// a skill use (see the use hook); attacks inside it get their own lines
		Skill = null,			// the skill used or attacking (names the cause of morale checks, morale_breakdown.nut)
		LastAttackID = null,	// for a skill use: the event of the last attack made during it
		NestedIDs = [],			// events that ran inside this one: what they reported is not reported again
		Breakdown = null		// for an attack: what each skill added to its numbers (breakdown.nut), when the setting is on
	};
	foreach (f in CL.Frames)
	{
		if (f.ID != _eventID && f.NestedIDs.find(_eventID) == null)
			f.NestedIDs.push(_eventID);
	}
	foreach (f in CL.Frames)
	{
		if (f.ID == _eventID)
		{
			frame.IsOwner = false;
			frame.TargetID = f.TargetID;
			break;
		}
	}
	if (frame.IsOwner)
	{
		if (_entities.len() != 0 && _entities[0] != null && !::MSU.isNull(_entities[0]))
			frame.UserID = _entities[0].getID();
		CL.setEventNames(_eventID, _entities);
		// Also everyone next to them: knocked into, staggered by a shield bash, hit by a swing that spills over, ...
		foreach (e in _entities)
		{
			CL.snapshot(frame, e);
			foreach (n in CL.getNeighbours(e))
				CL.snapshot(frame, n);
		}
	}
	CL.Frames.push(frame);
	CL.beginCapture();
	CL.AmbientID = null;	// fragments after this frame start a new ambient line
	return frame;
}

CL.closeFrame <- function( _frame )
{
	local lines = CL.endCapture();
	CL.Frames.pop();
	// A skill use that attacked reports to the line of its (last) attack; what that line already shows is not repeated
	if (_frame.IsOwner)
	{
		local targetEventID = _frame.LastAttackID != null ? _frame.LastAttackID : _frame.ID;
		CL.sendEffectChanges(_frame, targetEventID);
		CL.Table.checkShieldChanges(_frame, targetEventID);
	}
	if (CL.Frames.len() != 0 && CL.Frames.top().ID == _frame.ID)
	{
		foreach (line in lines)
			CL.captureLine(line);	// the enclosing frame of the same event decides
	}
	else
	{
		CL.sendExtras(_frame.LastAttackID != null ? _frame.LastAttackID : _frame.ID, lines);
	}
}

// Runs _function inside a frame of _eventID. Errors close the frame first and are passed on.
CL.callInFrame <- function( _eventID, _entities, _env, _function, _args, _onOpen = null )
{
	local frame = CL.openFrame(_eventID, _entities);
	if (_onOpen != null)
		_onOpen(frame);
	local result, error = null;
	try
	{
		local args = [_env];
		args.extend(_args);
		result = _function.acall(args);
	}
	catch (e)
	{
		error = e;
	}
	CL.closeFrame(frame);
	if (error != null)
		throw error;
	return result;
}

// ---------------------------------------------------------------- status effects gained or lost during an event

// Suppresses the "No Ammunition" warning for crossbows and handgonnes that merely need to reload
// while the user still has bolts or powder equipped in their Ammo slot.
CL.isIgnoredNoAmmo <- function( _skill, _entity )
{
	if (_skill == null || _entity == null || ::MSU.isNull(_entity))
		return false;
	local id = _skill.getID();
	local name = _skill.getName();
	if (id != "special.no_ammo_warning" && name != "No Ammunition")
		return false;
	try
	{
		local items = _entity.getItems();
		if (items == null)
			return false;
		local weapon = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
		if (weapon == null)
			return false;
		local isCrossbow = ("Crossbow" in ::Const.Items.WeaponType) && weapon.isWeaponType(::Const.Items.WeaponType.Crossbow);
		local isFirearm = ("Firearm" in ::Const.Items.WeaponType) && weapon.isWeaponType(::Const.Items.WeaponType.Firearm);
		if (!isCrossbow && !isFirearm)
			return false;
		local ammo = items.getItemAtSlot(::Const.ItemSlot.Ammo);
		if (ammo != null && ammo.getAmmo() > 0)
			return true;
	}
	catch (e) {}
	return false;
}

// Visible status effects of an entity (not perks, actives, items or injuries; injuries come with the damage).
// Runs twice for everyone around each attack: the type is read first, as it rules out most skills at no cost.
CL.getStatusEffects <- function( _entity )
{
	local ret = {};
	local container = _entity.getSkills();
	local lists = [container.m.Skills];
	if ("SkillsToAdd" in container.m)
		lists.push(container.m.SkillsToAdd);
	local status = ::Const.SkillType.StatusEffect, injury = ::Const.SkillType.Injury;
	foreach (list in lists)
	{
		foreach (s in list)
		{
			local type = s.m.Type;
			if ((type & status) == 0 || (type & injury) != 0 || s.isGarbage() || s.isHidden())
				continue;
			if (CL.isIgnoredNoAmmo(s, _entity))
				continue;
			ret[s.getID()] <- s;
		}
	}
	return ret;
}

CL.getNeighbours <- function( _entity )
{
	local ret = [];
	if (_entity == null || ::MSU.isNull(_entity) || !_entity.isPlacedOnMap())
		return ret;
	local tile = _entity.getTile();
	for (local dir = 0; dir < 6; dir++)
	{
		if (!tile.hasNextTile(dir))
			continue;
		local next = tile.getNextTile(dir);
		if (next.IsOccupiedByActor)
			ret.push(next.getEntity());
	}
	return ret;
}

CL.snapshot <- function( _frame, _entity )
{
	if (_entity == null || ::MSU.isNull(_entity) || !_entity.isAlive())
		return;
	local id = _entity.getID();
	if (id in _frame.Snapshots)
		return;
	local shield = null;
	local shieldCond = 0;
	local shieldMax = 0;
	local shieldName = null;
	try
	{
		local offhand = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
		if (offhand != null && offhand.isItemType(::Const.Items.ItemType.Shield))
		{
			shield = offhand.weakref();
			shieldCond = offhand.getCondition();
			shieldMax = offhand.getConditionMax();
			shieldName = offhand.getName();
		}
	}
	catch (e) {}
	_frame.Snapshots[id] <- {
		Entity = _entity.weakref(),	// read back from the table slot as the entity, or null once it is gone
		Effects = CL.getStatusEffects(_entity),
		Tile = _entity.isPlacedOnMap() ? _entity.getTile() : null,
		Shield = shield,
		ShieldCond = shieldCond,
		ShieldMax = shieldMax,
		ShieldName = shieldName
	};
}

// What was already shown per event, so a skill and the attack inside it do not both show the same change
CL.Reported <- {};
CL.ReportedOrder <- [];

CL.markReported <- function( _eventID, _key )
{
	if (!(_eventID in CL.Reported))
	{
		CL.Reported[_eventID] <- {};
		CL.ReportedOrder.push(_eventID);
		if (CL.ReportedOrder.len() > 100)
			delete CL.Reported[CL.ReportedOrder.remove(0)];
	}
	if (_key in CL.Reported[_eventID])
		return false;
	CL.Reported[_eventID][_key] <- true;
	return true;
}

CL.isReported <- function( _eventID, _key )
{
	return _eventID in CL.Reported && _key in CL.Reported[_eventID];
}

// Whether an event that ran inside this frame already reported it: the first targets of a swing, a riposte, ...
CL.isReportedInside <- function( _frame, _key )
{
	foreach (id in _frame.NestedIDs)
	{
		if (CL.isReported(id, _key))
			return true;
	}
	return false;
}

// False if it was already reported, by this event or by one inside the frame
CL.markReportedOnce <- function( _frame, _eventID, _key )
{
	return !CL.isReportedInside(_frame, _key) && CL.markReported(_eventID, _key);
}

// Effects gained and lost, and being knocked back or pulled, by everyone the event touched
CL.sendEffectChanges <- function( _frame, _eventID = null )
{
	local eventID = _eventID != null ? _eventID : _frame.ID;
	local user = _frame.UserID != null && _frame.UserID in _frame.Snapshots ? _frame.Snapshots[_frame.UserID] : null;
	foreach (id, snap in _frame.Snapshots)
	{
		local entity = snap.Entity;
		if (entity == null || !entity.isAlive() || entity.isDying())
			continue;
		if (!entity.isPlayerControlled() && entity.isHiddenToPlayer())
			continue;

		local parts = [];
		local tableParts = [];	// the Abilities table shows a morale check's new state with the check itself
		local isMoraleShown = CL.isReported(eventID, id + "~morale") || CL.isReportedInside(_frame, id + "~morale");
		local add = function( _text, _skillID = null )
		{
			parts.push(_text);
			if (_skillID != "special.morale.check" || !isMoraleShown)
				tableParts.push(_text);
		};
		local after = CL.getStatusEffects(entity);
		foreach (skillID, s in after)
		{
			if (!(skillID in snap.Effects) && CL.markReportedOnce(_frame, eventID, id + "+" + skillID))
				add(CL.Text.skill(s, entity), skillID);
		}
		foreach (skillID, s in snap.Effects)
		{
			if (!(skillID in after) && !::MSU.isNull(s) && CL.markReportedOnce(_frame, eventID, id + "-" + skillID))
				add(CL.Text.lostSkill(s, entity), skillID);
		}

		// Moved by someone else (the user moving on purpose is the skill itself)
		if (id != _frame.UserID && snap.Tile != null && entity.isPlacedOnMap() && !entity.getTile().isSameTileAs(snap.Tile) && CL.markReportedOnce(_frame, eventID, id + "@"))
		{
			local word = "moved";
			if (user != null && user.Entity != null && user.Entity.isPlacedOnMap())
			{
				local from = user.Entity.getTile();
				local before = snap.Tile.getDistanceTo(from), now = entity.getTile().getDistanceTo(from);
				word = now > before ? "knocked back" : now < before ? "pulled" : "moved";
			}
			add(CL.Text.color(word, CL.Text.Muted));
		}

		if (parts.len() == 0)
			continue;
		local prefix = id == _frame.TargetID ? "" : CL.Text.entity(entity) + ": ";
		local text = prefix + parts.reduce(@(a, b) a + " " + b);
		CL.send(eventID, text, "effects");
		CL.Table.onEffectChanges(eventID, entity, tableParts);
	}
}

// ---------------------------------------------------------------- tooltip records

// A fine line between two parts of a tooltip. Drawn by ui/mods/mod_compact_combat_log/event_log.js.
CL.Divider <- { Icon = null, Text = "cl_divider" };

// Stores the details of one fragment for its tooltip. _lines: [{ Icon = "ui/icons/x.png" or null, Text }]
CL.addRecord <- function( _title, _lines )
{
	local id = ++CL.NextRecordID;
	CL.Records[id] <- { Title = _title, Lines = _lines };
	CL.RecordOrder.push(id);
	while (CL.RecordOrder.len() > CL.MaxRecords)
	{
		delete CL.Records[CL.RecordOrder.remove(0)];
	}
	return id;
}

CL.getRecordTooltip <- function( _extraData )
{
	local id = _extraData == null ? null : _extraData.tointeger();
	if (id == null || !(id in CL.Records))
	{
		return [{ id = 1, type = "title", text = "No details" },
			{ id = 2, type = "description", text = "The details of this entry are no longer kept." }];
	}

	local record = CL.Records[id];
	local ret = [{ id = 1, type = "title", text = record.Title }];
	foreach (i, line in record.Lines)
	{
		local entry = { id = 10 + i, type = "text", text = line.Text };
		if (line.Icon != null)
			entry.icon <- line.Icon;
		ret.push(entry);
	}
	return ret;
}
