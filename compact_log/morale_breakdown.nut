// Breakdown of a morale check, in the same style as the hit chance breakdown of an attack (breakdown.nut):
//   Resolve 62 / 50 base / +10 Rallied / ×1.1 Brave
//   Against losing morale +15 / +15 Bulwark
//   Penalty -12: Hit / -20 hitpoints lost (50%) / +8 other / ×0.5 Steadfast (the game's "difficulty")
//   Adjacent enemies -11 / -6 2 adjacent enemies (3 each) / -5 Threat: Orc Warrior
//   Adjacent allies +3
//   Chance to resist 72%: (62 + 15) - 12 - 11 + 3 = 72
//
// The game's calculation (Modular Vanilla's actor.checkMorale; Reforged adds its Positive/Negative values first):
//   resolve = (Resolve + MoraleCheckBravery[type] (+ Reforged's for the direction) + callbacks' Add)
//             × MoraleCheckBraveryMult[type] (× Reforged's for the direction) × callbacks' Mult
//   chance  = min(95, resolve + difficulty × MoraleEffectMult - adjacent enemies + adjacent allies)
// The difficulty is passed in by whatever caused the check (a hit, a death, Rally the Troops, ...). The cause is
// remembered while it runs (CL.MoraleCauses, see hooks/entity/tactical/actor.nut and the skill hooks), so its parts
// can be named; whatever a cause does not account for shows as "other", so the parts always add up.
//
// Everything is worked out when the check starts, before it runs: Reforged changes the check values in place while
// it runs and rebuilds the properties afterwards.

local CL = ::CompactLog;
local B = CL.Breakdown;

CL.MoraleCauses <- [];	// stack of { Kind, ... }: what caused the morale checks being made right now

CL.pushMoraleCause <- function( _cause )
{
	CL.MoraleCauses.push(_cause);
}

CL.popMoraleCause <- function()
{
	if (CL.MoraleCauses.len() != 0)
		CL.MoraleCauses.pop();
}

// The fields a morale check of type _type reads, so the rebuild is measured only for these
local MoraleFieldsOfType = {};
local function moraleFields( _type )
{
	if (!(_type in MoraleFieldsOfType))
	{
		local fields = ["Bravery", "BraveryMult", "MoraleEffectMult"];
		foreach (name in ["MoraleCheckBravery", "MoraleCheckBraveryMult", "PositiveMoraleCheckBravery", "PositiveMoraleCheckBraveryMult", "NegativeMoraleCheckBravery", "NegativeMoraleCheckBraveryMult"])
			fields.push(name + "#" + _type);
		MoraleFieldsOfType[_type] <- fields;
	}
	return MoraleFieldsOfType[_type];
}

// The recording of the entity's last rebuild, for a check of type _type. A death makes every character on the field
// check morale, and a flight makes all its allies check again: the rebuild is recorded once per character and kept
// until anything rebuilds its properties (hooks/skills/skill_container.nut), since until then it would come out the same.
local function getMoraleUpdate( _entity, _type )
{
	local B = ::CompactLog.Breakdown;
	local id = _entity.getID();
	if ((id in B.MoraleUpdates) && (_type in B.MoraleUpdates[id]))
		return B.MoraleUpdates[id][_type];
	local update = B.recordUpdate(_entity, moraleFields(_type));
	if (update != null)
	{
		if (!(id in B.MoraleUpdates))
			B.MoraleUpdates[id] <- {};
		B.MoraleUpdates[id][_type] <- update;
	}
	return update;
}

local function absf( _x )
{
	return _x < 0 ? -_x : _x;
}

local function addLine( _value, _text )
{
	local s = B.signed(_value);
	return { Icon = _value >= 0 ? B.Plus : B.Minus, Text = (_value >= 0 ? ::MSU.Text.colorPositive(s) : ::MSU.Text.colorNegative(s)) + " " + _text };
}

local function multLine( _value, _text )
{
	local s = B.mult(_value);
	return { Icon = _value >= 1.0 ? B.Plus : B.Minus, Text = (_value >= 1.0 ? ::MSU.Text.colorPositive(s) : ::MSU.Text.colorNegative(s)) + " " + _text };
}

local function nameOf( _entity )
{
	return _entity == null || ::MSU.isNull(_entity) ? "?" : _entity.getName();
}

local function distanceBetween( _a, _b )
{
	try
	{
		if (_a != null && _b != null && !::MSU.isNull(_a) && !::MSU.isNull(_b) && _a.isPlacedOnMap() && _b.isPlacedOnMap())
			return _a.getTile().getDistanceTo(_b.getTile());
	}
	catch (e) {}
	return null;
}

// The skill being used or attacking right now (a skill use or an attack of the compact log), or null
local function getCurrentSkill()
{
	for (local i = CL.Frames.len() - 1; i >= 0; i--)
	{
		local f = CL.Frames[i];
		if (("Skill" in f) && f.Skill != null && !::MSU.isNull(f.Skill))
			return f.Skill;
	}
	return null;
}

// What caused this check and its parts: { Title, Parts = [[value, text], ...] }. The parts do not have to add up to
// the difficulty; the rest is listed as "other".
local function getCause( _entity, _change, _difficulty, _oldState )
{
	local M = ::Const.Morale;
	// The latest cause for this character (a hit on someone else does not explain this character's check)
	local cause = null;
	for (local i = CL.MoraleCauses.len() - 1; i >= 0; i--)
	{
		if (CL.MoraleCauses[i].EntityID == _entity.getID())
		{
			cause = CL.MoraleCauses[i];
			break;
		}
	}
	local parts = [];

	if (cause != null && cause.Kind == "hit")
	{
		local lost = 1.0 - _entity.getHitpoints().tofloat() / ::Math.maxf(1, _entity.getHitpointsMax());
		parts.push([M.OnHitBaseDifficulty * lost, "hitpoints lost (" + ::Math.round(lost * 100) + "%)"]);
		local attacker = cause.Attacker;
		if (attacker != null && !::MSU.isNull(attacker) && attacker.getID() != _entity.getID())
		{
			local threat = attacker.getCurrentProperties().ThreatOnHit;
			if (threat != 0)
				parts.push([-threat, "threat on hit of " + nameOf(attacker)]);
		}
		return { Title = "Hit" + (attacker != null && !::MSU.isNull(attacker) ? " by " + nameOf(attacker) : ""), Parts = parts };
	}

	if (cause != null && cause.Kind == "death")
	{
		local victim = cause.Victim;
		local dist = distanceBetween(_entity, victim);
		if (_change < 0)
		{
			parts.push([M.AllyKilledBaseDifficulty, "an ally fell"]);
			if (dist != null)
				parts.push([::Math.pow(dist, M.AllyKilledDistancePow), "distance " + dist]);
			return { Title = "Ally killed: " + nameOf(victim), Parts = parts, Rest = "how strong they were" };
		}
		parts.push([M.EnemyKilledBaseDifficulty, "an enemy fell"]);
		if (cause.Killer != null && !::MSU.isNull(cause.Killer) && cause.Killer.getID() == _entity.getID())
			parts.push([M.EnemyKilledSelfBonus, "killed it yourself"]);
		if (dist != null)
			parts.push([-::Math.pow(dist, M.EnemyKilledDistancePow), "distance " + dist]);
		return { Title = "Enemy killed: " + nameOf(victim), Parts = parts, Rest = "how strong they were" };
	}

	if (cause != null && cause.Kind == "fleeing")
	{
		local dist = distanceBetween(_entity, cause.Actor);
		parts.push([M.AllyFleeingBaseDifficulty, "an ally flees"]);
		if (dist != null)
			parts.push([::Math.pow(dist, M.AllyFleeingDistancePow), "distance " + dist]);
		return { Title = "Ally fleeing: " + nameOf(cause.Actor), Parts = parts, Rest = "how strong they are, allies left" };
	}

	local skill = getCurrentSkill();
	if (skill != null)
	{
		local user = skill.getContainer() != null ? skill.getContainer().getActor() : null;
		local by = user != null && !::MSU.isNull(user) && user.getID() != _entity.getID() ? " by " + nameOf(user) : "";
		if (skill.getID() == "actives.rally_the_troops" && user != null && !::MSU.isNull(user))
		{
			local resolve = user.getCurrentProperties().getBravery();
			parts.push([::Math.floor(resolve * 0.4), "40% of " + nameOf(user) + "'s Resolve (" + B.num(resolve) + ")"]);
			local dist = distanceBetween(_entity, user);
			if (_oldState != ::Const.MoraleState.Fleeing && dist != null)
				parts.push([-dist * 10, "distance " + dist + " (10 per tile)"]);
			return { Title = skill.getName() + by, Parts = parts };
		}
		return { Title = skill.getName() + by, Parts = [[_difficulty, skill.getName()]] };
	}

	// A fleeing character trying to rally at the start of its turn
	if (_change > 0 && _oldState == ::Const.MoraleState.Fleeing)
	{
		local rounds = 0;
		try { rounds = _entity.m.FleeingRounds; } catch (e) {}
		parts.push([M.RallyBaseDifficulty, "rallying"]);
		parts.push([rounds * M.RallyBonusPerRound, "fled for " + rounds + " turns (" + M.RallyBonusPerRound + " each)"]);
		return { Title = "Rallying", Parts = parts };
	}

	return { Title = "", Parts = [[_difficulty, "difficulty"]] };
}

// Lines for a multiplier-only field (MoraleEffectMult): every skill that changed it, and the rest as "other"
local function getMultLines( _data, _entity, _properties, _field )
{
	local ret = [];
	if (_data == null)
		return ret;
	local id = _entity.getID();
	local update = id in _data.Updates ? _data.Updates[id] : null;
	if (update == null || !(_field in update.Start))
		return ret;
	local product = update.Start[_field];
	if (absf(product - 1.0) >= 0.005)
		ret.push(multLine(product, "base"));
	foreach (step in update.Steps)
	{
		if (_field in step.Changes)
		{
			product *= step.Changes[_field];
			if (absf(step.Changes[_field] - 1.0) >= 0.005)
				ret.push(multLine(step.Changes[_field], step.Name));
		}
	}
	local value = B.get(_properties, _field);
	if (value != null && product != 0 && absf(value / product - 1.0) >= 0.005)
		ret.push(multLine(value / product, "other"));
	return ret;
}

// Works out the check before it runs. Returns { Lines, Chance } (Chance: what these numbers give, to compare with the
// game's), or null when there is nothing to show.
CL.getMoraleBreakdown <- function( _entity, _change, _difficulty, _type, _oldState )
{
	local data = { Updates = {}, Builds = [] };
	local update = getMoraleUpdate(_entity, _type);
	if (update != null)
		data.Updates[_entity.getID()] <- update;
	local p = _entity.getCurrentProperties();
	local t = _type;
	local ret = [];

	// Resolve
	local resolve = _entity.getBravery();
	ret.push({ Icon = "ui/icons/bravery.png", Text = "[b]Resolve " + B.num(resolve) + "[/b]" });
	local lines = B.getStatLines(data, _entity, p, "Bravery");
	if (lines != null)
		ret.extend(lines);

	// Bonuses for this kind of check: the type's own, Reforged's for the direction, Modular Vanilla's callbacks
	local add = B.get(p, "MoraleCheckBravery#" + t), mult = B.get(p, "MoraleCheckBraveryMult#" + t);
	add = add == null ? 0 : add;
	mult = mult == null ? 1.0 : mult;
	local checkLines = [];
	lines = B.getStatLines(data, _entity, p, "MoraleCheckBravery#" + t, "MoraleCheckBraveryMult#" + t, "", null);
	if (lines != null)
		checkLines.extend(lines);
	local dir = _change < 0 ? "Negative" : _change > 0 ? "Positive" : null;
	if (dir != null && B.get(p, dir + "MoraleCheckBravery#" + t) != null)
	{
		add += B.get(p, dir + "MoraleCheckBravery#" + t);
		mult *= B.get(p, dir + "MoraleCheckBraveryMult#" + t);
		lines = B.getStatLines(data, _entity, p, dir + "MoraleCheckBravery#" + t, dir + "MoraleCheckBraveryMult#" + t, "", null);
		if (lines != null)
			checkLines.extend(lines);
	}
	// Callbacks: named after the skill that added them during the update
	local names = [];
	if (update != null)
	{
		foreach (step in update.Steps)
		{
			if (step.Callbacks != null)
			{
				foreach (cb in step.Callbacks)
					names.push([cb, step.Name]);
			}
		}
	}
	foreach (cb in B.getCallbacks(p))
	{
		local r = null;
		try { r = cb(_change, t); } catch (e) {}
		if (r == null)
			continue;
		local name = "other";
		foreach (n in names)
		{
			if (n[0] == cb)
			{
				name = n[1];
				break;
			}
		}
		if (("Add" in r) && absf(r.Add) >= 0.05)
		{
			add += r.Add;
			checkLines.push(addLine(r.Add, name));
		}
		if (("Mult" in r) && absf(r.Mult - 1.0) >= 0.005)
		{
			mult *= r.Mult;
			checkLines.push(multLine(r.Mult, name));
		}
	}
	if (absf(add) >= 0.05 || absf(mult - 1.0) >= 0.005)
	{
		local what = t == ::Const.MoraleCheckType.MentalAttack ? "mental attacks" : t == ::Const.MoraleCheckType.Fatality ? "gruesome deaths" : "this check";
		if (dir != null && t == ::Const.MoraleCheckType.Default)
			what = _change < 0 ? "losing morale" : "gaining morale";
		local text = "[b]Against " + what + (absf(add) >= 0.05 ? " " + B.signed(add) : "") + (absf(mult - 1.0) >= 0.005 ? " " + B.mult(mult) : "") + "[/b]";
		ret.push({ Icon = "ui/icons/bravery.png", Text = text });
		ret.extend(checkLines);
	}

	// Difficulty, from whatever caused the check
	local effectMult = B.get(p, "MoraleEffectMult");
	effectMult = effectMult == null ? 1.0 : effectMult;
	local difficulty = _difficulty * effectMult;
	local cause = getCause(_entity, _change, _difficulty, _oldState);
	// The game calls it the check's difficulty, but it is simply added to the chance: shown as a bonus or a penalty
	ret.push({ Icon = "ui/icons/special.png", Text = "[b]" + (difficulty < 0 ? "Penalty " : "Bonus ") + B.signed(difficulty) + (cause.Title != "" ? ": " + cause.Title : "") + "[/b]" });
	local sum = 0.0;
	foreach (part in cause.Parts)
	{
		sum += part[0];
		if (absf(part[0]) >= 0.05)
			ret.push(addLine(part[0], part[1]));
	}
	if (absf(_difficulty - sum) >= 0.05)
		ret.push(addLine(_difficulty - sum, "Rest" in cause ? cause.Rest : "other"));
	if (absf(effectMult - 1.0) >= 0.005)
		ret.extend(getMultLines(data, _entity, p, "MoraleEffectMult"));

	// Adjacent enemies and allies, as Modular Vanilla counts them
	local threat = 0, support = 0;
	try
	{
		threat = _entity.MV_getMoraleCheckThreat(_change, _type);
		support = _entity.MV_getMoraleCheckSupport(_change, _type);
	}
	catch (e) {}
	if (threat != 0)
	{
		local enemies = [];
		foreach (a in ::Tactical.Entities.getAdjacentActors(_entity.getTile()))
		{
			if (!a.isAlliedWith(_entity) && a.getMoraleState() != ::Const.MoraleState.Fleeing)
				enemies.push(a);
		}
		ret.push({ Icon = "ui/icons/special.png", Text = "[b]Adjacent enemies " + B.signed(-threat) + "[/b]" });
		local listed = enemies.len() * ::Const.Morale.OpponentsAdjacentMult;
		if (listed != 0)
			ret.push(addLine(-listed, enemies.len() + (enemies.len() == 1 ? " enemy" : " enemies") + " (" + ::Const.Morale.OpponentsAdjacentMult + " each)"));
		foreach (a in enemies)
		{
			local th = a.getCurrentProperties().Threat;
			listed += th;
			if (absf(th) >= 0.05)
				ret.push(addLine(-th, "Threat of " + a.getName()));
		}
		if (absf(threat - listed) >= 0.05)
			ret.push(addLine(listed - threat, "other"));
	}
	if (support != 0)
	{
		local each = ::Const.Morale.AlliesAdjacentMult;
		local n = each != 0 ? ::Math.round(support / each) : 0;
		ret.push({ Icon = "ui/icons/special.png", Text = "[b]Adjacent allies " + B.signed(support) + "[/b]" });
		ret.push(addLine(support, n + (n == 1 ? " ally" : " allies") + " (" + each + " each)"));
	}

	// The sum, as the game does it
	local checkResolve = (resolve + add) * mult;
	local total = checkResolve + difficulty - threat + support;
	local terms = absf(add) >= 0.05 ? "(" + B.num(resolve) + B.term(add) + ")" : B.num(resolve);
	if (absf(mult - 1.0) >= 0.005)
		terms += " " + B.mult(mult);
	terms += B.term(difficulty);
	if (threat != 0)
		terms += B.term(-threat);
	if (support != 0)
		terms += B.term(support);
	// Not Math.minf: while another morale check runs, the log listens to Math.minf(95, ...) for that check's chance
	local chance = total < 95 ? total : 95;
	local word = _change < 0 ? "resist" : _change > 0 ? "rise" : "resist";
	ret.push({ Icon = "ui/icons/morale.png", Text = "[b]Chance to " + word + " " + B.num(chance > 0 ? chance : 0) + "%[/b]: " + terms + " = " + B.num(total) + (total > 95 ? ", at most 95%" : "") });
	return { Lines = ret, Chance = chance };
}
