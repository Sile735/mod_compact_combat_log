// The compact fragments of a line and the details behind them (tooltip records).
// Each send* function is called by a hook after the game function ran, with the game's own log lines it captured.
// Those lines decide visibility: when the game wrote nothing (hidden enemy), nothing is sent either.

local CL = ::CompactLog;
local T = CL.Text;

CL.EventsWithHead <- {};	// event IDs whose line starts with the attack (names, skill, roll)

// Name prefix for a fragment about someone other than the event's target (the target is already named by the attack)
local function prefixFor( _entity )
{
	local frame = CL.getCurrentFrame();
	// Only when the attack's head (names and roll) was shown: a hidden attacker has none
	if (frame != null && frame.TargetID == _entity.getID() && frame.ID in CL.EventsWithHead)
		return "";
	return T.entity(_entity) + ": ";
}

// Keeps the captured lines that _isReplaced does not match; they stay visible in the line as extras
local function splitLines( _lines, _isReplaced )
{
	local extras = [];
	foreach (line in _lines)
	{
		if (!_isReplaced(line))
			extras.push(line);
	}
	return extras;
}

// ---------------------------------------------------------------- attack: who, which skill, whom, chance and roll

CL.sendAttack <- function( _skill, _attackInfo, _frame )
{
	local user = _attackInfo.User;
	local target = _attackInfo.Target;
	_frame.PrintedRoll = _attackInfo.Roll;
	_frame.TargetID = target.getID();
	CL.snapshot(_frame, target);	// the target may have changed (a shot that went astray)

	local usesChance = _skill.isUsingHitchance();
	local isHit = _attackInfo.Roll <= _attackInfo.ChanceToHit;

	local lines = [];
	if (_attackInfo.IsAstray)
		lines.push({ Icon = "ui/tooltips/warning.png", Text = "The shot went astray and flew at " + target.getName() });

	if (usesChance)
	{
		local isRanged = _skill.isRanged();
		local p = _attackInfo.PropertiesForUse;
		local pd = _attackInfo.PropertiesForDefense;
		local defense = null;
		try { defense = target.getDefense(user, _skill, pd); }
		catch (e) {}

		// With the breakdown (setting on): every step of the hit chance with its sources (breakdown.nut).
		// The game's own hit factors would repeat the same in other words; only the head hit chance is kept from them.
		local breakdown = null;
		if (_frame.Breakdown != null && p != null && pd != null && defense != null && user.isPlacedOnMap() && target.isPlacedOnMap())
		{
			try { breakdown = CL.Breakdown.getAttackLines(_skill, _attackInfo, _frame.Breakdown, defense); }
			catch (e) { ::logError("Compact Combat Log: hit chance breakdown failed: " + e); }
		}

		if (breakdown != null)
		{
			lines.extend(breakdown);
			try
			{
				foreach (f in _skill.getHitFactors(target.getTile()))
				{
					if (f.text.find("head") != null)
						lines.push({ Icon = f.icon, Text = f.text });
				}
			}
			catch (e) {}
		}
		else
		{
			if (p != null)
			{
				local value = isRanged ? p.RangedSkill * p.RangedSkillMult : p.MeleeSkill * p.MeleeSkillMult;
				lines.push({ Icon = isRanged ? "ui/icons/ranged_skill.png" : "ui/icons/melee_skill.png", Text = (isRanged ? "Ranged Skill " : "Melee Skill ") + ::Math.floor(value) });
			}
			if (defense != null)
				lines.push({ Icon = isRanged ? "ui/icons/ranged_defense.png" : "ui/icons/melee_defense.png", Text = "Target's " + (isRanged ? "Ranged" : "Melee") + " Defense " + ::Math.floor(defense) });

			// The same factors the game lists when hovering a target (Reforged adds their numbers)
			try
			{
				foreach (f in _skill.getHitFactors(target.getTile()))
					lines.push({ Icon = f.icon, Text = f.text });
			}
			catch (e) {}
			lines.push({ Icon = "ui/icons/hitchance.png", Text = "Chance to hit: " + _attackInfo.ChanceToHit + "%" });
		}
		lines.push({ Icon = T.Dice, Text = "Roll: " + _attackInfo.Roll + " (hits on " + _attackInfo.ChanceToHit + " or lower), " + (isHit ? "hit" : "miss") });
	}
	else
	{
		lines.push({ Icon = "ui/icons/hitchance.png", Text = "Always hits" });
	}

	local record = CL.addRecord(user.getName() + ": " + _skill.getName(), lines);

	local text = T.entity(user) + " » " + T.skillName(_skill, user) + " » ";
	if (_attackInfo.IsAstray)
		text += T.color("astray", T.Muted) + " ";
	text += T.entity(target);

	local result = "";
	if (usesChance)
	{
		result = T.recordIcon("ui/icons/hitchance.png", record) + _attackInfo.ChanceToHit + "%";
		// The die also opens the details, like the chance icon
		if (CL.getSetting("ShowRolls"))
			result += T.recordIcon(T.Dice, record) + T.color(_attackInfo.Roll + "", isHit ? T.Positive : T.Negative);
		if (!isHit)
			result += " " + T.color("miss", T.Negative);
	}
	else
	{
		result = T.recordIcon("ui/icons/hitchance.png", record);
	}

	if (CL.EventsWithHead.len() > 500)
		CL.EventsWithHead.clear();
	CL.EventsWithHead[_frame.ID] <- true;
	CL.send(_frame.ID, text, "head", CL.sideOf(user), isHit ? "hit" : "miss");
	CL.send(_frame.ID, result, "roll");
	CL.sendAttackTag(user, _frame);
	CL.Table.onAttack(_skill, _attackInfo, _frame, record);
}

// ---------------------------------------------------------------- notes from other mods on an attack line
// Another mod can put a short note into the line of an entity's next attack, instead of a log line of its own:
//   if (!("CompactLog" in ::getroottable()) || !::CompactLog.tagNextAttack(entity, tag))
//       ::Tactical.EventLog.log(...);	// the mod's own line, when this mod is missing or switched off
//   ... the attack ...
//   ::CompactLog.clearAttackTag(entity);	// in case the attack was never shown or never happened
// tag = { Label = "text in the line", Icon = "ui/icons/...png", Title = "tooltip title", Lines = [{ Icon, Text }] }
// The note goes right after the roll; Icon and Label open a tooltip with Lines. Used once, by the next attack line.
CL.AttackTags <- {};	// entity ID -> tag

CL.tagNextAttack <- function( _entity, _tag )
{
	if (!CL.isActive() || CL.IsNormalLog || ::MSU.isNull(_entity))
		return false;
	CL.AttackTags[_entity.getID()] <- _tag;
	return true;
}

CL.clearAttackTag <- function( _entity )
{
	if (!::MSU.isNull(_entity) && _entity.getID() in CL.AttackTags)
		delete CL.AttackTags[_entity.getID()];
}

CL.sendAttackTag <- function( _user, _frame )
{
	local id = _user.getID();
	if (!(id in CL.AttackTags))
		return;
	local tag = CL.AttackTags[id];
	delete CL.AttackTags[id];
	local icon = "Icon" in tag && tag.Icon != null ? tag.Icon : "ui/icons/special.png";
	local lines = "Lines" in tag && tag.Lines != null ? tag.Lines : [];
	local record = CL.addRecord("Title" in tag && tag.Title != null ? tag.Title : tag.Label, lines);
	CL.send(_frame.ID, T.recordIcon(icon, record) + T.color(T.recordLink(tag.Label, record), T.Positive), "tag");
}

// Some effects let the defender roll again after the roll was shown (RerollDefenseChance)
CL.sendReroll <- function( _frame )
{
	local info = _frame.AttackInfo;
	local isHit = info.Roll <= info.ChanceToHit;
	local record = CL.addRecord("Rerolled", [
		{ Icon = T.Dice, Text = "The target got to roll again: " + _frame.PrintedRoll + " became " + info.Roll + " (hits on " + info.ChanceToHit + " or lower)" }
	]);
	local text = T.recordLink("reroll", record) + " " + T.icon(T.Dice) + T.color(info.Roll + "", isHit ? T.Positive : T.Negative) + " " + (isHit ? T.color("hit", T.Positive) : T.color("miss", T.Negative));
	CL.send(_frame.ID, text, "roll");
	CL.Table.onReroll(_frame, record);
}

// ---------------------------------------------------------------- damage: body part, armor, hitpoints, injury, kill

CL.getInjuries <- function( _entity )
{
	local ret = {};
	foreach (s in _entity.getSkills().m.Skills)
	{
		if (!s.isGarbage() && s.isType(::Const.SkillType.Injury))
			ret[s.getID()] <- s;
	}
	if ("SkillsToAdd" in _entity.getSkills().m)
	{
		foreach (s in _entity.getSkills().m.SkillsToAdd)
		{
			if (!s.isGarbage() && s.isType(::Const.SkillType.Injury))
				ret[s.getID()] <- s;
		}
	}
	return ret;
}

CL.getDamageSnapshot <- function( _entity, _hitInfo, _attacker = null )
{
	return {
		HP = _entity.getHitpoints(),
		HPMax = _entity.getHitpointsMax(),
		Armor = ::Math.floor(_entity.getArmor(_hitInfo.BodyPart)),
		ArmorMax = ::Math.floor(_entity.getArmorMax(_hitInfo.BodyPart)),
		Fatigue = _entity.getFatigue(),
		Injuries = CL.getInjuries(_entity),
		Info = CL.Breakdown.snap(_hitInfo, CL.Breakdown.InfoFields),	// the target's side changes these
		Distance = _attacker != null && !::MSU.isNull(_attacker) && _attacker.isPlacedOnMap() ? _attacker.getTile().getDistanceTo(_entity.getTile()) : 0,
		Item = _entity.getItems().getItemAtSlot(_hitInfo.BodyPart == ::Const.BodyPart.Head ? ::Const.ItemSlot.Head : ::Const.ItemSlot.Body)
	};
}

CL.getFatalityName <- function( _entityID )
{
	local type = _entityID in CL.LastFatality ? CL.LastFatality[_entityID] : ::Const.FatalityType.None;
	switch (type)
	{
		case ::Const.FatalityType.None:
			return "Killed";
		case ::Const.FatalityType.Unconscious:
			return "Struck down";
		case ::Const.FatalityType.Kraken:
			return "Devoured";
	}
	return T.keyOf(::Const.FatalityType, type);
}

CL.sendDamage <- function( _entity, _attacker, _skill, _hitInfo, _before, _lines, _eventID, _data = null )
{
	local name = ::Const.UI.getColorizedEntityName(_entity);
	local extras = splitLines(_lines, function( _line ) {
		if (_line.find(name) == null)
			return false;
		return _line.find(" is hit for [b]") != null || _line.find(" is hit for ") != null || _line.find(" has killed ") != null || _line.find(" has died") != null || _line.find(" struck down") != null;
	});

	// The game wrote nothing about this damage: hidden, or no damage at all
	if (_lines.len() == extras.len())
	{
		CL.sendExtras(_eventID, extras);
		return;
	}

	local isDead = _before.HP > 0 && (!_entity.isAlive() || _entity.isDying());
	// Struck down: a brother who survives with a permanent injury instead of dying
	local isStruckDown = false;
	local isArmorDestroyed = false;
	foreach (line in _lines)
	{
		if (line.find(name) != null && line.find(" struck down") != null)
			isStruckDown = true;
		if (_before.Item != null && line.find(" " + _before.Item.getName() + " is hit for [b]") != null && line.find("has been destroyed!") != null)
			isArmorDestroyed = true;
	}
	if (_entity.getID() in CL.LastFatality && CL.LastFatality[_entity.getID()] == ::Const.FatalityType.Unconscious)
		isStruckDown = true;
	local deathText = isStruckDown ? "Struck down, but alive" : CL.getFatalityName(_entity.getID());
	// On the line, a word next to the icon so dead and struck down can't be mixed up. Only your own brothers' deaths
	// stand out (bold, underlined, red); anyone else's is a plain "dead".
	local isBrother = _entity.getFaction() == ::Const.Faction.Player;
	local deathWord = isStruckDown ? T.color("[u][b]Struck down[/b][/u]", T.StruckDown) : isBrother ? T.color("[u][b]DEAD[/b][/u]", T.Dead) : "dead";
	local deathIcon = isStruckDown ? "ui/icons/days_wounded.png" : "ui/icons/obituary.png";
	local hpAfter = isDead ? 0 : _entity.getHitpoints();
	local armorAfter = isDead ? null : ::Math.floor(_entity.getArmor(_hitInfo.BodyPart));
	local hpDamage = ::Math.floor(_hitInfo.DamageInflictedHitpoints);
	local armorDamage = ::Math.floor(_hitInfo.DamageInflictedArmor);
	local isHead = _hitInfo.BodyPart == ::Const.BodyPart.Head;
	local partIcon = isHead ? "ui/icons/armor_head.png" : "ui/icons/armor_body.png";

	local newInjuries = [];
	if (!isDead)
	{
		foreach (id, s in CL.getInjuries(_entity))
		{
			if (!(id in _before.Injuries))
				newInjuries.push(s);
		}
	}

	// Details
	local lines = [];
	if (_skill != null)
		lines.push({ Icon = "ui/icons/special.png", Text = "From " + _skill.getName() + (_attacker != null && !::MSU.isNull(_attacker) && _attacker.getID() != _entity.getID() ? " by " + _attacker.getName() : "") });
	// Where the numbers come from, step by step (damage_breakdown.nut); without it, only the totals
	local breakdown = null;
	if (_data != null)
	{
		try { breakdown = CL.Breakdown.getDamageLines(_data, _entity, _attacker, _skill, _hitInfo, _before); }
		catch (e) { ::logWarning("Compact Combat Log: damage breakdown: " + e); }
	}
	if (breakdown != null)
	{
		lines.push(CL.Divider);
		lines.extend(breakdown);
		lines.push(CL.Divider);
	}
	else
	{
		lines.push({ Icon = "ui/icons/regular_damage.png", Text = "Damage: " + ::Math.floor(_hitInfo.DamageRegular) + " (against armor: " + ::Math.floor(_hitInfo.DamageArmor) + ")" });
		if (_hitInfo.DamageDirect > 0)
			lines.push({ Icon = "ui/icons/direct_damage.png", Text = T.pct(_hitInfo.DamageDirect) + " of it ignores armor" });
		if (_hitInfo.BodyDamageMult != 1.0)
			lines.push({ Icon = "ui/icons/chance_to_hit_head.png", Text = (isHead ? "Head hit: " : "Hit: ") + "damage x" + _hitInfo.BodyDamageMult });
	}
	lines.push({ Icon = partIcon, Text = (isHead ? "Head" : "Body") + " armor: " + _before.Armor + (armorAfter == null ? "" : " to " + armorAfter) + " of " + _before.ArmorMax + (breakdown != null ? "" : " (-" + armorDamage + ")") });
	lines.push({ Icon = "ui/icons/health.png", Text = "Hitpoints: " + _before.HP + " to " + hpAfter + " of " + _before.HPMax + (breakdown != null ? "" : " (-" + hpDamage + ")") });
	if (isArmorDestroyed)
		lines.push({ Icon = "ui/items/" + _before.Item.getIcon(), Text = _before.Item.getName() + " is destroyed" });
	if (!isDead && _entity.getFatigue() > _before.Fatigue)
		lines.push({ Icon = "ui/icons/fatigue.png", Text = "Fatigue: +" + (_entity.getFatigue() - _before.Fatigue) });
	foreach (s in newInjuries)
		lines.push({ Icon = s.getIcon(), Text = "Injury: " + s.getName() });
	if (isDead)
		lines.push({ Icon = deathIcon, Text = T.color("[b]" + deathText + "[/b]", isStruckDown ? T.StruckDown : T.Dead) });

	local title = _entity.getName() + (isHead ? " is hit in the head" : " is hit");
	local record = CL.addRecord(title, lines);

	// Line
	local text = prefixFor(_entity);
	if (CL.getCurrentFrame() == null && _skill != null)
		text += T.skillName(_skill, null) + " ";	// damage outside an attack, e.g. Bleeding: name the source
	text += T.recordIcon(partIcon, record);
	if (armorDamage > 0)
	{
		text += T.icon("ui/icons/armor_damage.png") + "-" + armorDamage;
		if (isArmorDestroyed)
			text += T.recordIcon("ui/items/" + _before.Item.getIcon(), record) + T.color("×", T.Negative);	// the destroyed piece
		else if (armorAfter != null)
			text += T.color("(" + armorAfter + ")", T.Muted);
	}
	if (hpDamage > 0)
	{
		text += " " + T.icon("ui/icons/health.png") + "-" + hpDamage;
		if (!isDead)
			text += T.color("(" + hpAfter + ")", T.Muted);
	}
	else if (armorDamage <= 0)
	{
		text += " " + T.color("0", T.Muted);
	}
	foreach (s in newInjuries)
		text += " " + T.skill(s, _entity);
	if (isDead)
		text += " " + T.recordIcon(deathIcon, record) + deathWord;

	CL.send(_eventID, text, isDead ? "kill" : "damage", CL.sideOf(_entity), CL.getCurrentFrame() != null ? "hit" : "other");
	CL.Table.onDamage(_eventID, _entity, _hitInfo, _before, hpDamage, armorDamage, hpAfter, armorAfter, isHead, isArmorDestroyed, newInjuries, isDead, isStruckDown, deathIcon, deathWord, record, deathText, _attacker, _skill);
	CL.sendExtras(_eventID, extras);
}

// ---------------------------------------------------------------- shield hits

CL.sendShieldHit <- function( _info, _shield, _conditionBefore, _lines, _eventID )
{
	local extras = splitLines(_lines, @(_line) _line.find("'s shield") != null);
	if (_shield == null || _lines.len() == extras.len())
	{
		CL.sendExtras(_eventID, extras);
		return;
	}

	local after = _shield.getCondition();
	local isDestroyed = after <= 0 || _shield.getContainer() == null;
	if (isDestroyed)
		after = 0;
	local damage = ::Math.floor(_conditionBefore - after);
	local record = CL.addRecord(_shield.getName(), [
		{ Icon = "ui/icons/shield_damage.png", Text = "Condition: " + ::Math.floor(_conditionBefore) + " to " + ::Math.floor(after) + " of " + ::Math.floor(_shield.getConditionMax()) + " (-" + damage + ")" }
	]);

	local text = T.recordIcon("ui/icons/shield_damage.png", record);
	if (isDestroyed)
		text += T.color("shield destroyed", T.Negative);
	else
		text += "-" + damage + T.color("(" + ::Math.floor(after) + ")", T.Muted);
	local target = "TargetEntity" in _info && !::MSU.isNull(_info.TargetEntity) ? _info.TargetEntity : null;
	if (target != null)
		CL.markReported(_eventID, target.getID() + "#shield");
	CL.send(_eventID, text, "shield", null, "miss");
	CL.Table.onShieldHit(_eventID, _shield.getName(), damage, after, isDestroyed, record, true, target);
	CL.sendExtras(_eventID, extras);
}

// ---------------------------------------------------------------- morale checks

// The game decides a morale check with Math.minf(95, chance) and Math.rand(1, 100) rolls. While a check runs,
// these two are wrapped to record the chance and the rolls (the same way as the Morale Check Log mod).
CL.MoraleChecks <- [];
CL.OrigRand <- null;
CL.OrigMinf <- null;

CL.beginMoraleCheck <- function( _entity, _change, _difficulty, _type )
{
	local info = {
		Change = _change,
		Difficulty = _difficulty,
		Type = _type,
		OldState = _entity.getMoraleState(),
		Bravery = _entity.getBravery(),
		Threat = null,
		Support = null,
		Chance = null,
		Rolls = [],
		RerollChance = _entity.getCurrentProperties().RerollMoraleChance,
		EntityID = _entity.getID(),
		Values = null,			// the values this check reads, as it starts (for the breakdown)
		WantBreakdown = false,	// true until the breakdown is worked out (CL.fillMoraleBreakdown)
		Breakdown = null		// { Lines, Chance }: where the numbers come from (morale_breakdown.nut), when the setting is on
	};
	try
	{
		if (_entity.isPlacedOnMap())
		{
			info.Threat = _entity.MV_getMoraleCheckThreat(_change, _type);
			info.Support = _entity.MV_getMoraleCheckSupport(_change, _type);
		}
	}
	catch (e) {}

	// The details are worked out later, only for a check that is shown (CL.fillMoraleBreakdown). Here only the values
	// the check reads are kept. Not for checks the game will skip (no morale, already fleeing, already confident, ...):
	// nothing is shown for them.
	local isValid = true;
	try { isValid = _entity.MV_isMoraleCheckValid(_change, _type); } catch (e) {}
	if (isValid && CL.getSetting("ShowBreakdown") && _entity.isPlacedOnMap() && (_entity.isPlayerControlled() || !_entity.isHiddenToPlayer()))
	{
		info.Values = CL.Breakdown.snap(_entity.getCurrentProperties(), CL.getMoraleFields(_type));
		info.WantBreakdown = true;
	}

	if (CL.MoraleChecks.len() == 0)
	{
		local origRand = ::Math.rand;
		local origMinf = ::Math.minf;
		CL.OrigRand = origRand;
		CL.OrigMinf = origMinf;
		// Other code calls these too while a check runs, also without arguments (Math.rand() in setDirty):
		// pass every call on exactly as it came
		::Math.rand = function( ... )
		{
			if (vargv.len() == 0)
				return origRand();
			if (vargv.len() == 1)
				return origRand(vargv[0]);
			local r = origRand(vargv[0], vargv[1]);
			if (vargv[0] == 1 && vargv[1] == 100 && ::CompactLog.MoraleChecks.len() != 0)
				::CompactLog.MoraleChecks.top().Rolls.push(r);
			return r;
		};
		::Math.minf = function( _a, _b )
		{
			local r = origMinf(_a, _b);
			if (_a == 95 && ::CompactLog.MoraleChecks.len() != 0 && ::CompactLog.MoraleChecks.top().Chance == null)
				::CompactLog.MoraleChecks.top().Chance = r;
			return r;
		};
	}
	CL.MoraleChecks.push(info);
	return info;
}

// The details of a check (morale_breakdown.nut). Called right before the check changes the morale state, while the
// state is still the one the check started from; for a check that leaves it as it is, after the check.
CL.fillMoraleBreakdown <- function( _entity, _info )
{
	if (!_info.WantBreakdown)
		return;
	_info.WantBreakdown = false;
	local rolls = _info.Rolls.len();
	try
	{
		_info.Breakdown = CL.getMoraleBreakdown(_entity, _info.Change, _info.Difficulty, _info.Type, _info.OldState, _info.Values, _info.Bravery);
	}
	catch (e)
	{
		::logWarning("Compact Combat Log: morale breakdown: " + e);
	}
	// The rebuild may roll dice of its own: they are not this check's
	if (_info.Rolls.len() > rolls)
		_info.Rolls.resize(rolls);
}

CL.endMoraleCheck <- function()
{
	CL.MoraleChecks.pop();
	if (CL.MoraleChecks.len() == 0 && CL.OrigRand != null)
	{
		::Math.rand = CL.OrigRand;
		::Math.minf = CL.OrigMinf;
		CL.OrigRand = null;
		CL.OrigMinf = null;
	}
}

CL.sendMorale <- function( _entity, _info, _result, _lines, _eventID )
{
	local newState = _entity.getMoraleState();
	local isChanged = newState != _info.OldState;
	local name = ::Const.UI.getColorizedEntityName(_entity);
	local extras = splitLines(_lines, function( _line ) {
		if (_line.find(name) == null)
			return false;
		return _line.find(" has rallied") != null || (newState < ::Const.MoraleStateEvent.len() && ::Const.MoraleStateEvent[newState] != "" && _line.find(::Const.MoraleStateEvent[newState]) != null);
	});

	// No check took place (no chance computed: fleeing, ignoring morale, ...), or the entity is hidden
	local isVisible = _entity.isPlayerControlled() || !_entity.isHiddenToPlayer();
	if (_info.Chance == null || !isVisible)
	{
		CL.sendExtras(_eventID, extras);
		return;
	}

	// Outcome from the entity's point of view
	local isGood, outcome;
	if (_info.Change < 0)
	{
		isGood = !isChanged;
		outcome = isChanged ? T.moraleState(newState) : T.color("held", T.Positive);
	}
	else if (_info.Change > 0)
	{
		isGood = isChanged;
		outcome = isChanged ? T.moraleState(newState) : T.color("no change", T.Muted);
	}
	else	// a mental attack: resisting is the good outcome
	{
		isGood = _result == true;
		outcome = isGood ? T.color("resisted", T.Positive) : T.color("failed", T.Negative);
	}

	// Only what went wrong, and morale that rises: not "held", "no change" or "resisted"
	local isFailed = _info.Change <= 0 && !isGood;
	if (!isChanged && !isFailed && CL.getSetting("OnlyFailedMorale"))
	{
		CL.sendExtras(_eventID, extras);
		return;
	}

	// Details
	CL.fillMoraleBreakdown(_entity, _info);
	local chance = ::Math.round(_info.Chance);
	local lines = [];
	lines.push({ Icon = "ui/icons/special.png", Text = "Check: " + (_info.Change < 0 ? "lose morale" : _info.Change > 0 ? "gain morale" : "resist") + " (" + T.keyOf(::Const.MoraleCheckType, _info.Type) + ")" });
	if (_info.Breakdown != null)
	{
		// Where the numbers come from, step by step, as for an attack's hit chance
		lines.extend(_info.Breakdown.Lines);
		local diff = _info.Chance - _info.Breakdown.Chance;
		if (diff >= 1 || diff <= -1)
			lines.push({ Icon = "ui/tooltips/warning.png", Text = CL.Breakdown.signed(diff) + " from something not listed" });
	}
	else
	{
		lines.push({ Icon = "ui/icons/bravery.png", Text = "Resolve: " + _info.Bravery });
		local d = ::Math.round(_info.Difficulty);
		lines.push({ Icon = null, Text = (d < 0 ? "Penalty: " : "Bonus: ") + (d < 0 ? "" : "+") + d });
		if (_info.Threat != null && _info.Threat != 0)
			lines.push({ Icon = null, Text = "Adjacent enemies: -" + _info.Threat });
		if (_info.Support != null && _info.Support != 0)
			lines.push({ Icon = null, Text = "Adjacent allies: +" + _info.Support });
		lines.push({ Icon = "ui/icons/morale.png", Text = "Chance to pass: " + chance + "% (at most 95)" });
	}
	if (_info.Rolls.len() != 0)
		lines.push({ Icon = T.Dice, Text = "Roll: " + _info.Rolls[0] + " (passes on " + chance + " or lower)" });
	if (_info.Rolls.len() > 1 && _info.RerollChance > 0)
		lines.push({ Icon = null, Text = "Reroll chance " + _info.RerollChance + "%, later rolls: " + _info.Rolls.slice(1).map(@(r) r + "").reduce(@(a, b) a + ", " + b) });
	lines.push({ Icon = "ui/icons/morale.png", Text = "Morale: " + ::Const.MoraleStateName[_info.OldState] + (isChanged ? " to " + ::Const.MoraleStateName[newState] : ", unchanged") });
	local record = CL.addRecord(_entity.getName() + ": morale check", lines);

	// Line
	local text = prefixFor(_entity) + T.recordIcon("ui/icons/morale.png", record) + chance + "%";
	if (CL.getSetting("ShowRolls") && _info.Rolls.len() != 0)
		text += T.recordIcon(T.Dice, record) + T.color(_info.Rolls[0] + "", isGood ? T.Positive : T.Negative);
	text += " " + outcome;

	local singleMorale = T.recordIcon("ui/icons/morale.png", record) + outcome;
	local details = chance + "%" + (_info.Rolls.len() != 0 ? ", rolled " + _info.Rolls[0] : "") + ": " + (isChanged ? ::Const.MoraleStateName[_info.OldState] + " to " + ::Const.MoraleStateName[newState] : "stays " + ::Const.MoraleStateName[newState]);
	CL.addMoraleCheck(_eventID, _entity, CL.getMoraleOutcome(_info.Change, isGood), details, singleMorale);
	CL.send(_eventID, text, "morale", CL.sideOf(_entity), "morale");
	CL.sendExtras(_eventID, extras);
}

// ---------------------------------------------------------------- skill uses that are not attacks (Shieldwall, Warcry, ...)

// The stats shown when a skill changes them: [key, name, icon]
CL.Stats <- [
	["getMeleeSkill", "Melee Skill", "ui/icons/melee_skill.png"],
	["getRangedSkill", "Ranged Skill", "ui/icons/ranged_skill.png"],
	["getMeleeDefense", "Melee Defense", "ui/icons/melee_defense.png"],
	["getRangedDefense", "Ranged Defense", "ui/icons/ranged_defense.png"],
	["getBravery", "Resolve", "ui/icons/bravery.png"],
	["getInitiative", "Initiative", "ui/icons/initiative.png"],
	["getVision", "Vision", "ui/icons/vision.png"]
];

CL.getStats <- function( _entity )
{
	local p = _entity.getCurrentProperties();
	local ret = [];
	foreach (s in CL.Stats)
	{
		try
		{
			ret.push(p[s[0]].call(p));
		}
		catch (e)
		{
			ret.push(null);
		}
	}
	return ret;
}

CL.getTargetOf <- function( _skill, _user, _targetTile )
{
	if (_targetTile == null || !_skill.isTargeted() || !_targetTile.IsOccupiedByActor)
		return null;
	local target = _targetTile.getEntity();
	if (target == null || target.getID() == _user.getID())
		return null;
	return target;
}

CL.isVisible <- function( _entity )
{
	return _entity.isPlayerControlled() || !_entity.isHiddenToPlayer();
}

// _before: { Stats, AP, Fatigue } of the user before the skill was used
CL.sendUse <- function( _skill, _user, _target, _before, _lines, _frame )
{
	// The game's own line about the use ("X uses Shieldwall", "X throws dirt in Y's face to distract them") says
	// what the compact head already says; what it did shows as effects (Distracted) and morale checks.
	local name = ::Const.UI.getColorizedEntityName(_user);
	local targetName = _target != null ? ::Const.UI.getColorizedEntityName(_target) : null;
	local extras = splitLines(_lines, function( _line ) {
		_line = ::strip(_line);
		return _line.find(name) == 0 || (targetName != null && _line.find(targetName) == 0 && _line.find(name) != null);
	});
	local isLogged = extras.len() != _lines.len();

	// Shown when the game logs the use, or for any skill of someone the player can see
	if (!isLogged && (_skill.isHidden() || !CL.isVisible(_user)))
	{
		CL.sendExtras(_frame.ID, extras);
		return;
	}

	local text = T.entity(_user) + " » " + T.skillName(_skill, _user);
	if (_target != null && CL.isVisible(_target))
	{
		text += " » " + T.entity(_target);
		_frame.TargetID = _target.getID();
	}
	CL.send(_frame.ID, text, "head", CL.sideOf(_user), "skill");

	// What the skill changed on the user's stats, hoverable for before and after
	local after = CL.getStats(_user);
	local parts = [];
	local lines = [];
	foreach (i, s in CL.Stats)
	{
		local a = _before.Stats[i], b = after[i];
		if (a == null || b == null || a == b)
			continue;
		local diff = b - a;
		parts.push([s[2], T.color((diff > 0 ? "+" : "") + diff, diff > 0 ? T.Positive : T.Negative) + T.color("(" + b + ")", T.Muted)]);
		lines.push({ Icon = s[2], Text = s[1] + ": " + a + " to " + b + " (" + (diff > 0 ? "+" : "") + diff + ")" });
	}
	local apSpent = _before.AP - _user.getActionPoints();
	local fatSpent = _user.getFatigue() - _before.Fatigue;
	if (apSpent > 0)
		lines.push({ Icon = "ui/icons/action_points.png", Text = "Action Points spent: " + apSpent + " (" + _user.getActionPoints() + " left)" });
	if (fatSpent > 0)
		lines.push({ Icon = "ui/icons/fatigue.png", Text = "Fatigue built: " + fatSpent + " (" + _user.getFatigue() + " of " + _user.getFatigueMax() + ")" });

	local statsRecord = null;
	if (parts.len() != 0)
	{
		statsRecord = CL.addRecord(_user.getName() + ": " + _skill.getName(), lines);
		local stats = "";
		foreach (i, part in parts)
			stats += (i == 0 ? "" : " ") + (i == 0 ? T.recordIcon(part[0], statsRecord) : T.icon(part[0])) + part[1];
		CL.send(_frame.ID, stats, "stats");
	}
	CL.EventsWithHead[_frame.ID] <- true;
	CL.Table.onUse(_skill, _user, _target, _before, statsRecord, parts, _frame);
	CL.sendExtras(_frame.ID, extras);
}

// ---------------------------------------------------------------- enemies sighted

// "Footman discovered!" five times becomes one line: "Discovered: Footman (5), Archer (2)". The line grows while
// sightings come one after another; any other line in between starts a new one.
CL.Discovery <- null;	// { ID, Groups = { name -> { Entity, Count } }, Order = [names], Names = [all names] }

CL.addDiscovery <- function( _entity )
{
	if (CL.Discovery == null)
		CL.Discovery = { ID = "d" + (++CL.NextEventID), Groups = {}, Order = [], Names = [] };
	local d = CL.Discovery;
	local name = _entity.getName();
	if (!(name in d.Groups))
	{
		d.Groups[name] <- { Entity = _entity.weakref(), Count = 0 };
		d.Order.push(name);
	}
	d.Groups[name].Count++;
	d.Names.push(name);

	local lines = [{ Icon = "ui/icons/vision.png", Text = d.Names.len() + (d.Names.len() == 1 ? " enemy" : " enemies") + " sighted:" }];
	local text = "";
	foreach (i, n in d.Order)
	{
		local g = d.Groups[n];
		local label = ::MSU.isNull(g.Entity) ? n : T.entity(g.Entity);
		text += (i == 0 ? "" : ", ") + label + (g.Count > 1 ? " (" + g.Count + ")" : "");
		lines.push({ Icon = null, Text = n + (g.Count > 1 ? " x" + g.Count : "") });
	}
	local record = CL.addRecord("Enemies sighted", lines);
	text = T.recordIcon("ui/icons/vision.png", record) + "Discovered: " + text;

	// The whole line is sent again, replacing the previous version
	local discovery = CL.Discovery;
	CL.send(d.ID, text, "discovery", CL.sideOf(_entity), "other", true);
	CL.Discovery = discovery;	// sending this line does not end it
}

// ---------------------------------------------------------------- safety

// A mistake in building a compact line must never break the fight itself: these functions run in the middle of
// attacks and morale checks. An error in them is written to log.html and the fight goes on (the line just misses
// that part).
local function guard( _name )
{
	local original = CL[_name];
	CL[_name] = function( ... )
	{
		local args = [this];
		args.extend(vargv);
		try
		{
			return original.acall(args);
		}
		catch (error)
		{
			::logError("Compact Combat Log: " + _name + " failed: " + error);
			return null;
		}
	};
}

foreach (name in ["addDiscovery", "sendAttack", "sendReroll", "sendDamage", "sendShieldHit", "sendMorale", "sendUse", "sendEffectChanges", "snapshot", "getDamageSnapshot", "beginMoraleCheck", "getStats", "getTargetOf", "rewriteLine"])
	guard(name);
