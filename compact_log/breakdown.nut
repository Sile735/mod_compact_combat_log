// Breakdown of an attack's numbers: which skill (perk, effect, injury, item, ...) changed the attacker's skill, the
// target's defense and the penalty per tile, and the full hit chance calculation.
//
// Why it has to be recorded: every skill changes the character properties in place (`RangedSkill += 10`), so the
// finished properties only hold the total. To know who added what, each skill's change is measured while it runs:
// - While a recording runs, each skill of that character gets a wrapper for the one function being recorded
//   (hooks/skills/skill_breakdown.nut), put on the skill object itself and taken off right after. The watched fields
//   are compared before and after each call. Outside a recording the skills run exactly as without this mod: the AI
//   builds properties thousands of times per turn, so nothing of this mod may sit in their way.
//   Only changes to the properties object being built count (see keepStepsOn): skills that run other skills on a
//   scratch copy (Nimble, Poise, previews) would otherwise list those skills again.
// - hooks/skills/skill_container.nut opens the recordings:
//   - "update": the actor's current properties being rebuilt from the base properties (onUpdate + onAfterUpdate).
//     The attack hook forces one such rebuild for the attacker and the target right before the attack.
//   - "use": buildPropertiesForUse, the attacker's properties for this one attack (onAnySkillUsed: Aimed Shot +10).
//   - "defense": buildPropertiesForDefense, the target's properties against this attack (onBeingAttacked).
// Outside an attack of the compact log nothing is recorded.
//
// Whatever the recordings cannot name (a change made outside any skill, e.g. by another mod editing the properties
// directly) shows up as one "other" line, so the listed parts always add up to the number the game used.

local CL = ::CompactLog;
local B = {
	// The fields that are measured. Fields ending in "Mult" are multipliers (changes are recorded as a ratio),
	// the others are flat values (changes are recorded as a difference).
	Fields = [
		"MeleeSkill", "MeleeSkillMult",
		"RangedSkill", "RangedSkillMult",
		"MeleeDefense", "MeleeDefenseMult",
		"RangedDefense", "RangedDefenseMult",
		"HitChanceAdditionalWithEachTile", "HitChanceWithEachTileMult",
		"TotalAttackToHitMult", "TotalDefenseToHitMult",
		"OffensiveReachIgnore", "DefensiveReachIgnore",		// Reforged's Reach, see nameReachStep
		// Morale checks (morale_breakdown.nut). Entries of per-check-type arrays are written "Array#index", see B.get.
		"Bravery", "BraveryMult", "MoraleEffectMult"
	],

	Recording = null,	// the open recording: see B.begin
	WantUpdate = null,	// entity ID whose next skill_container.update is to be recorded
	WantFields = null,	// the fields that recording measures (null: all of Fields)
	LastUpdate = null,	// result of that recording, picked up by recordUpdate
	MaxBuilds = 8		// recordings of property builds kept per attack (an attack builds them once or twice)
};
CL.Breakdown <- B;

// ---------------------------------------------------------------- recording

// One entry per morale check type for each of these arrays (MoraleCheckBravery[type], ...). The Positive and Negative
// ones are Reforged's (only for checks that would raise / lower morale); without Reforged they are not there.
foreach (name in ["MoraleCheckBravery", "MoraleCheckBraveryMult", "PositiveMoraleCheckBravery", "PositiveMoraleCheckBraveryMult", "NegativeMoraleCheckBravery", "NegativeMoraleCheckBraveryMult"])
{
	for (local i = 0; i < ::Const.MoraleCheckType.len(); i++)
		B.Fields.push(name + "#" + i);
}

// "MoraleCheckBravery#1" -> ["MoraleCheckBravery", 1]; "Bravery" -> null. Worked out once per field name: B.get runs
// thousands of times while a rebuild is recorded.
B.FieldParts <- {};

local function fieldParts( _field )
{
	if (_field in B.FieldParts)
		return B.FieldParts[_field];
	local idx = _field.find("#");
	local parts = idx == null ? null : [_field.slice(0, idx), _field.slice(idx + 1).tointeger()];
	B.FieldParts[_field] <- parts;
	return parts;
}

B.isMult <- function( _field )
{
	return _field.find("Mult") != null;
}

// The value of a watched field in a properties object, or null when it has none: "Bravery" is the field itself,
// "MoraleCheckBravery#1" is entry 1 of that array. A snapshot made by B.snap has the entries under their own names.
B.get <- function( _properties, _field )
{
	if (_field in _properties)
		return _properties[_field];
	local parts = fieldParts(_field);
	if (parts == null)
		return _field in _properties ? _properties[_field] : null;
	if (!(parts[0] in _properties))
		return null;
	local arr = _properties[parts[0]];
	local i = parts[1];
	return typeof arr == "array" && i < arr.len() ? arr[i] : null;
}

// The watched fields of a properties object (or only _fields), as plain numbers
B.snap <- function( _properties, _fields = null )
{
	local ret = {};
	foreach (field in (_fields != null ? _fields : B.Fields))
	{
		local value = B.get(_properties, field);
		if (value != null)
			ret[field] <- value;
	}
	return ret;
}

// The fastest way to compare the watched fields: a function written for exactly these fields, e.g.
//   Snap = function( p ) { return [p.MeleeSkill, p.MeleeSkillMult, p.MoraleCheckBravery[1]]; }
//   Same = function( p, a ) { return p.MeleeSkill == a[0] && p.MeleeSkillMult == a[1] && p.MoraleCheckBravery[1] == a[2]; }
// A recording compares the fields before and after every skill function, so this runs thousands of times per attack.
// Made once per list of fields, from the first properties object it is used on (fields it lacks are left out, as
// B.snap leaves them out).
B.Compiled <- {};	// list of fields -> { Names, Mults, Snap, Same }

B.compile <- function( _fields, _properties )
{
	if (_fields in B.Compiled)
		return B.Compiled[_fields];
	local names = [], mults = [], exprs = [];
	foreach (field in _fields)
	{
		local parts = fieldParts(field);
		local expr = null;
		if (parts == null)
		{
			if (field in _properties && _properties[field] != null)
				expr = "p." + field;
		}
		else if (parts[0] in _properties && typeof _properties[parts[0]] == "array" && parts[1] < _properties[parts[0]].len())
		{
			expr = "p." + parts[0] + "[" + parts[1] + "]";
		}
		if (expr == null)
			continue;
		names.push(field);
		mults.push(B.isMult(field));
		exprs.push(expr);
	}
	local snap = "", same = "";
	foreach (i, expr in exprs)
	{
		snap += (i == 0 ? "" : ", ") + expr;
		same += (i == 0 ? "" : " && ") + expr + " == a[" + i + "]";
	}
	local ret = {
		Names = names,
		Mults = mults,
		Snap = ::compilestring("return function( p ) { return [" + snap + "]; }")(),
		Same = ::compilestring("return function( p, a ) { return " + (same == "" ? "true" : same) + "; }")()
	};
	B.Compiled[_fields] <- ret;
	return ret;
}

// Modular Vanilla's morale callbacks (functions that change the Resolve of a morale check) in a properties object
B.getCallbacks <- function( _properties )
{
	return "MV_MoraleCheckBraveryCallbacks" in _properties ? _properties.MV_MoraleCheckBraveryCallbacks : [];
}

B.begin <- function( _actor, _phase, _start, _fields = null )
{
	B.Recording = {
		ActorID = _actor.getID(),
		Fields = _fields,	// the fields measured around each skill function (null: all of Fields)
		Phase = _phase,
		Start = _start,		// the watched fields before any skill ran
		InfoSteps = [],		// [{ Name, Changes }]: changes to the hit info while a hit lands (damage_breakdown.nut)
		Steps = [],			// [{ ID, Name, Changes = { field = difference or ratio }, Target = the properties object changed }]
		Depth = 0,			// > 0 while a recorded skill function runs (a base class version it calls is not counted again)
		Ran = false,		// true once any skill function ran for it (an update can be skipped by the game)
		Props = null,		// for "use" and "defense": the properties object that was built
		Compiled = null,	// B.compile of the fields, made by the first skill function that runs
		Last = null,		// the fields of LastProps after the last skill function: the next one starts from them
		LastProps = null
	};
	return B.Recording;
}

// The name a change is listed under. Equipment applies its stats through a hidden "Generic Item" skill
// (skills/items/generic_item.nut, one per item); for those the item's own name is shown, e.g. "Heater Shield".
B.getSourceName <- function( _skill )
{
	local item = _skill.m.Item;
	if (_skill.getID() == "items.generic" && item != null && !::MSU.isNull(item))
		return item.getName();
	local name = _skill.getName();
	return name == null || name == "" ? _skill.getID() : name;
}

// Runs one skill function (_call, with the skill as `this`) and records what it changed in _properties.
// Called by the wrappers of hooks/skills/skill_breakdown.nut.
B.record <- function( _skill, _properties, _call, _args )
{
	local r = B.Recording;
	r.Ran = true;
	if (r.Compiled == null)
		r.Compiled = B.compile(r.Fields != null ? r.Fields : B.Fields, _properties);
	local c = r.Compiled;
	// Usually the same object as the skill before, unchanged since: its fields are known already
	local before = r.LastProps == _properties && c.Same(_properties, r.Last) ? r.Last : c.Snap(_properties);
	local callbacksBefore = B.getCallbacks(_properties).len();
	r.Depth++;
	local result;
	try
	{
		local args = [_skill];
		args.extend(_args);
		result = _call.acall(args);
	}
	catch (e)
	{
		r.Depth--;
		throw e;
	}
	r.Depth--;

	local changes = {};
	local changed = false;
	local after = before;
	if (!c.Same(_properties, before))
	{
		after = c.Snap(_properties);
		foreach (i, old in before)
		{
			local now = after[i];
			if (now == old)
				continue;
			if (c.Mults[i])
			{
				if (old == 0)
					continue;	// a ratio from 0 has no meaning; it ends up in the "other" line instead
				changes[c.Names[i]] <- now.tofloat() / old;
			}
			else
			{
				changes[c.Names[i]] <- now - old;
			}
			changed = true;
		}
	}
	r.Last = after;
	r.LastProps = _properties;
	// Morale callbacks the skill added: kept, so the morale breakdown can name them
	local callbacks = B.getCallbacks(_properties);
	local added = callbacks.len() > callbacksBefore ? callbacks.slice(callbacksBefore) : null;
	if (changed || added != null)
	{
		r.Steps.push({ ID = _skill.getID(), Name = B.getSourceName(_skill), Changes = changes, Target = _properties, Callbacks = added });
	}
	return result;
}

// Keeps only the steps that changed _properties, the properties the recording was about (the actor's new current
// properties, or the properties a build returned), and drops the references to the properties objects.
// Some skills run other skills' functions on a scratch copy to work something out: Nimble and Poise run every trait
// and permanent injury on a copy of the base properties to find their armor weight limit, MSU and Modular Vanilla
// previews rebuild copies, a property build or update can happen inside another one. Those calls change other
// objects than the one being built, so without this a trait like Brute would be listed once per such call.
B.keepStepsOn <- function( _recording, _properties )
{
	local kept = [];
	foreach (step in _recording.Steps)
	{
		if (step.Target == _properties)
		{
			delete step.Target;
			kept.push(step);
		}
	}
	_recording.Steps = kept;
}

// Rebuilds the current properties of _entity while recording it. Returns the recording, or null when the game skipped
// the rebuild (the container was already updating, the entity is dead).
// The rebuild itself is what the game does after nearly every action, so forcing one changes nothing by itself.
// _fields: measure only these fields (much faster; the recording then only explains these), null for all of Fields.
B.recordUpdate <- function( _entity, _fields = null )
{
	if (_entity == null || ::MSU.isNull(_entity) || !_entity.isAlive())
		return null;
	B.WantUpdate = _entity.getID();
	B.WantFields = _fields;
	B.LastUpdate = null;
	try
	{
		_entity.getSkills().update();
	}
	catch (e)
	{
		B.WantUpdate = null;
		B.WantFields = null;
		throw e;
	}
	B.WantUpdate = null;
	B.WantFields = null;
	local ret = B.LastUpdate;
	B.LastUpdate = null;
	return ret;
}

// The breakdown data of an attack, stored in its frame (see the attackEntity hook)
B.newAttackData <- function()
{
	return { Updates = {}, Builds = [], Hits = [] };	// Hits: see damage_breakdown.nut
}

// The breakdown data of the attack being made right now, or null (no attack of the compact log, or the setting is off)
B.getAttackData <- function()
{
	if (B.Recording != null)
		return null;	// a build inside a recording (a skill building properties of its own) is part of that recording
	local frame = CL.getCurrentFrame();
	return frame != null ? frame.Breakdown : null;
}

// Runs a property build (_call: buildPropertiesForUse or ...ForDefense, with _container as `this`) while recording it,
// and keeps the recording with the properties it returned
B.recordBuild <- function( _data, _actor, _phase, _container, _call, _args, _fields = null )
{
	local args = [_container];
	args.extend(_args);
	if (_actor == null || ::MSU.isNull(_actor))
		return _call.acall(args);

	local recording = B.begin(_actor, _phase, B.snap(_actor.getCurrentProperties(), _fields), _fields);
	local result;
	try
	{
		result = B.runWrapped(_container, B.PhaseFunctions[_phase], _call, args);
	}
	catch (e)
	{
		B.Recording = null;
		throw e;
	}
	B.Recording = null;

	B.keepStepsOn(recording, result);
	recording.Props = result;
	_data.Builds.push(recording);
	while (_data.Builds.len() > B.MaxBuilds)
		_data.Builds.remove(0);
	return result;
}

// ---------------------------------------------------------------- text

// The game's Math.abs is not documented for decimals, so this one is used for them
local function absf( _x )
{
	return _x < 0 ? -_x : _x;
}

local function round1( _x )
{
	return ::Math.round(_x * 10) / 10.0;
}

// 75 -> "75", 9.14 -> "9.1"
B.num <- function( _x )
{
	local x = round1(_x);
	if (x == x.tointeger())
		return x.tointeger() + "";
	return format("%.1f", x);
}

// 10 -> "+10", -2 -> "-2"
B.signed <- function( _x )
{
	return (round1(_x) >= 0 ? "+" : "") + B.num(_x);
}

// A term of a sum: 72 -> " + 72", -72 -> " - 72"
B.term <- function( _x )
{
	return (round1(_x) < 0 ? " - " : " + ") + B.num(absf(_x));
}

// 1.1 -> "×1.1", 0.7 -> "×0.7", 1.05 -> "×1.05"
B.mult <- function( _x )
{
	local s = format("%.2f", _x);
	while (s.len() > 1 && s.slice(s.len() - 1) == "0")
		s = s.slice(0, s.len() - 1);
	if (s.slice(s.len() - 1) == ".")
		s = s.slice(0, s.len() - 1);
	return "×" + s;
}

// Colored for the stat's owner: more is green, less is red
local function colorAdd( _x )
{
	local s = B.signed(_x);
	return _x >= 0 ? ::MSU.Text.colorPositive(s) : ::MSU.Text.colorNegative(s);
}

local function colorMult( _x )
{
	local s = B.mult(_x);
	return _x >= 1.0 ? ::MSU.Text.colorPositive(s) : ::MSU.Text.colorNegative(s);
}

// The recording of the property build that produced _properties
local function findBuild( _data, _properties )
{
	for (local i = _data.Builds.len() - 1; i >= 0; i--)
	{
		if (_data.Builds[i].Props == _properties)
			return _data.Builds[i];
	}
	return null;
}

B.findBuild <- findBuild;

// The game's plus and minus icons, as in its hit chance tooltips
B.Plus <- "ui/tooltips/positive.png";
B.Minus <- "ui/tooltips/negative.png";
// The start value (the character's own stat) is bold, behind a star, so the changes below it read as changes to it
B.BaseIcon <- "ui/icons/special.png";

local function addLine( _value, _text )
{
	return { Icon = _value >= 0 ? B.Plus : B.Minus, Text = colorAdd(_value) + " " + _text };
}

local function multLine( _value, _text )
{
	return { Icon = _value >= 1.0 ? B.Plus : B.Minus, Text = colorMult(_value) + " " + _text };
}

B.addLine <- addLine;
B.multLine <- multLine;

// How one stat of _entity came to its value in _properties, as tooltip lines in the order they apply: the start value,
// every flat change by name, then every multiplier by name. Whatever no skill accounts for is added as "other", so
// the lines always add up to the value the game used. Null when nothing was recorded.
// _field: e.g. "RangedSkill"; _multField: its multiplier, by default _field + "Mult" (e.g. "RangedSkillMult").
// _suffix: put after each value, e.g. " per tile". _showStart: false leaves out the start value line, null shows it
// only when it is not 0.
B.getStatLines <- function( _data, _entity, _properties, _field, _multField = null, _suffix = "", _showStart = true )
{
	if (_data == null || _properties == null || _entity == null || ::MSU.isNull(_entity))
		return null;
	local multField = _multField != null ? _multField : _field + "Mult";
	local id = _entity.getID();
	local update = id in _data.Updates ? _data.Updates[id] : null;
	local build = findBuild(_data, _properties);
	if (update == null && build == null)
		return null;

	// The chain: base properties -> current properties (update) -> properties for this attack (build)
	local first = update != null ? update : build;
	if (!(_field in first.Start) || !(multField in first.Start))
		return null;
	local start = first.Start[_field];
	local startMult = first.Start[multField];

	local adds = [], mults = [];
	local sum = start, product = startMult;
	foreach (rec in [update, build])
	{
		if (rec == null)
			continue;
		foreach (step in rec.Steps)
		{
			if (_field in step.Changes)
			{
				adds.push([step.Name, step.Changes[_field]]);
				sum += step.Changes[_field];
			}
			if (multField in step.Changes)
			{
				mults.push([step.Name, step.Changes[multField]]);
				product *= step.Changes[multField];
			}
		}
	}

	// What the skills do not account for: changes outside of any skill, or between the update and the attack
	local otherAdd = B.get(_properties, _field) - sum;
	local otherMult = product != 0 ? B.get(_properties, multField) / product : 1.0;

	local ret = [];
	if (_showStart == true || (_showStart == null && absf(start) >= 0.05))
		ret.push({ Icon = B.BaseIcon, Text = "[b]" + B.num(start) + (update != null ? " base" : " before the attack") + "[/b]" });
	if (absf(startMult - 1.0) >= 0.005)
		ret.push(multLine(startMult, "base"));
	foreach (a in adds)
	{
		if (absf(a[1]) >= 0.05)
			ret.push(addLine(a[1], _suffix + a[0]));
	}
	if (absf(otherAdd) >= 0.05)
		ret.push(addLine(otherAdd, _suffix + "other"));
	foreach (m in mults)
	{
		if (absf(m[1] - 1.0) >= 0.005)
			ret.push(multLine(m[1], _suffix + m[0]));
	}
	if (absf(otherMult - 1.0) >= 0.005)
		ret.push(multLine(otherMult, _suffix + "other"));
	return ret;
}

// Where a flat field's value came from, as terms of a sum: " - 3 shield", " + 1 Nimble". _sign: 1 adds, -1 subtracts.
// _shieldName: the source with this name is called "shield".
local function getSourceTerms( _data, _entity, _properties, _field, _sign, _shieldName = null )
{
	local id = _entity.getID();
	local ret = "";
	local rest = B.get(_properties, _field);
	foreach (rec in [id in _data.Updates ? _data.Updates[id] : null, findBuild(_data, _properties)])
	{
		if (rec == null)
			continue;
		foreach (step in rec.Steps)
		{
			if (!(_field in step.Changes))
				continue;
			local value = step.Changes[_field];
			rest -= value;
			ret += B.term(value * _sign) + " " + (step.Name == _shieldName ? "shield" : step.Name);
		}
	}
	if (absf(rest) >= 0.05)
		ret += B.term(rest * _sign) + " other";
	return ret;
}

// Reforged's Reach: names its change to Melee Skill with the calculation behind it, from the attacker's side:
//   +5 Reach Advantage 1 (8 - 5 - 2 shield)
//   -9 Reach Advantage -2 (4 - 7 + 1 Nimble)
// Same steps as Reforged's rf_reach.onAnySkillUsed. That only changes Melee Skill while some advantage is left after
// what either side ignores, so the sum in brackets never needs a limit. If the result is not the change that was
// recorded (another mod changed the Reach rules), the line keeps the plain name of the skill.
B.nameReachStep <- function( _data, _user, _target, _p, _pd )
{
	local build = findBuild(_data, _p);
	if (build == null || !("Reforged" in ::getroottable()) || !("Reach" in ::Reforged))
		return;
	foreach (step in build.Steps)
	{
		if (step.ID != "special.rf_reach" || !("MeleeSkill" in step.Changes))
			continue;

		local mine = _p.getReach();
		local theirs = _pd.getReach();
		local isAhead = mine > theirs;
		local diff = mine - theirs + (isAhead ? -_pd.DefensiveReachIgnore : _p.OffensiveReachIgnore);
		local n = ::Math.abs(diff);
		local bonus = n * (isAhead ? _p : _pd).BonusPerReachAdvantage;
		for (local i = 0; i < n; i++)
			bonus += ::Math.max(1, ::Reforged.Reach.BonusPerReach - i);
		if (absf((isAhead ? bonus : -bonus) - step.Changes.MeleeSkill) >= 0.05)
			return;

		local ignored;
		if (isAhead)
		{
			local shield = _target.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
			local shieldName = shield != null && shield.isItemType(::Const.Items.ItemType.Shield) ? shield.getName() : null;
			ignored = getSourceTerms(_data, _target, _pd, "DefensiveReachIgnore", -1, shieldName);
		}
		else
		{
			ignored = getSourceTerms(_data, _user, _p, "OffensiveReachIgnore", 1);
		}
		step.Name = "Reach Advantage " + B.num(diff) + " (" + B.num(mine) + " - " + B.num(theirs) + ignored + ")";
		return;
	}
}

// The steps actor.getDefense takes on top of the defense properties, each as its own line, in the game's order:
// a shield that does not count against this attack (skills that ignore shields), half value above the soft cap,
// and in melee the surround penalty (per surrounding enemy: the attacker's surround bonus minus the target's
// surround defense, so perks like Backstabber show in the number). Whatever is left (another mod changing
// getDefense, rounding) becomes "other", so the lines add up to the defense the game used.
B.getDefenseStepLines <- function( _user, _target, _skill, _properties, _defense )
{
	local isRanged = _skill.isRanged();
	local d = isRanged ? _properties.getRangedDefense() : _properties.getMeleeDefense();
	local ret = [];
	try
	{
		local targetProps = _target.getCurrentProperties();
		local shield = _target.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
		if (shield != null && shield.isItemType(::Const.Items.ItemType.Shield) && !_skill.isShieldRelevant())
		{
			local value = (isRanged ? shield.getRangedDefense() : shield.getMeleeDefense()) * (targetProps.IsSpecializedInShields ? 1.25 : 1.0);
			if (absf(value) >= 0.05)
			{
				d -= value;
				ret.push(addLine(-value, shield.getName() + " does not count"));
			}
		}

		local cap = ::Const.Tactical.Settings.AttributeDefenseSoftCap;
		if (d > cap)
		{
			local cut = (d - cap) * 0.5;
			d -= cut;
			ret.push(addLine(-cut, "above " + cap + " counts half"));
		}

		if (!isRanged && !targetProps.IsImmuneToSurrounding)
		{
			local count = _target.getSurroundedCount();
			local up = _user.getCurrentProperties();
			local each = ::Math.maxf(0, up.SurroundedBonus * up.SurroundedBonusMult - targetProps.SurroundedDefense);
			if (count > 0 && each > 0)
			{
				d -= each * count;
				ret.push(addLine(-each * count, "Surrounded by " + count + " (" + B.num(each) + " each)"));
			}
		}
	}
	catch (e)
	{
		// Something unexpected (another mod's shield item, say): the remainder below still makes the lines add up
		::logWarning("Compact Combat Log: defense steps: " + e);
	}

	local rest = _defense - d;
	if (absf(rest) >= 0.05)
		ret.push(addLine(rest, "other"));
	return ret;
}

local function clampChance( _value )
{
	return ::Math.maxf(::Const.Combat.MV_HitChanceMin, ::Math.minf(::Const.Combat.MV_HitChanceMax, _value));
}

// ", minimum 5%" when the limits changed the value
local function limitNote( _value )
{
	if (_value < ::Const.Combat.MV_HitChanceMin)
		return ", minimum " + ::Const.Combat.MV_HitChanceMin + "%";
	if (_value > ::Const.Combat.MV_HitChanceMax)
		return ", maximum " + ::Const.Combat.MV_HitChanceMax + "%";
	return "";
}

// The details of an attack's hit chance, one short line per step:
//   Ranged Skill 89 / 75 base / +4 Strength in Numbers / +10 Aimed Shot
//   Target's Ranged Defense 1 / 2 base / ×0.7 Nighttime
//   Distance 8: -84 (7 tiles × -12) / -10 per tile Nighttime / -2 per tile Aimed Shot
//   Target higher: -10
//   Stray shot: -15
//   Chance to hit 5%: 89 - 1 - 84 - 10 - 15 = -21, minimum 5%
// The same steps as Modular Vanilla's MV_getHitchance and attackEntity, with the numbers of this attack.
// _data: the attack's breakdown data; _defense: the target's defense as the game computed it (getDefense).
B.getAttackLines <- function( _skill, _attackInfo, _data, _defense )
{
	local p = _attackInfo.PropertiesForUse;
	local pd = _attackInfo.PropertiesForDefense;
	local user = _attackInfo.User;
	local target = _attackInfo.Target;
	local isRanged = _skill.isRanged();
	local ret = [];

	// The attacker's skill
	local skillField = isRanged ? "RangedSkill" : "MeleeSkill";
	local skill = p[skillField] * p[skillField + "Mult"];
	ret.push({ Icon = isRanged ? "ui/icons/ranged_skill.png" : "ui/icons/melee_skill.png", Text = "[b]" + (isRanged ? "Ranged Skill " : "Melee Skill ") + B.num(skill) + "[/b]" });
	if (!isRanged)
	{
		try { B.nameReachStep(_data, user, target, p, pd); }
		catch (e) { ::logWarning("Compact Combat Log: Reach: " + e); }
	}
	local lines = B.getStatLines(_data, user, p, skillField);
	if (lines != null)
		ret.extend(lines);

	// The target's defense
	local defField = isRanged ? "RangedDefense" : "MeleeDefense";
	ret.push({ Icon = isRanged ? "ui/icons/ranged_defense.png" : "ui/icons/melee_defense.png", Text = "[b]Target's " + (isRanged ? "Ranged" : "Melee") + " Defense " + B.num(_defense) + "[/b]" });
	lines = B.getStatLines(_data, target, pd, defField);
	if (lines != null)
		ret.extend(lines);
	ret.extend(B.getDefenseStepLines(user, target, _skill, pd, _defense));

	local terms = B.num(skill) + B.term(-_defense);
	local toHit = skill - _defense;

	// Distance: the per-tile penalty counts from the skill's minimum range
	if (isRanged)
	{
		local distance = user.getTile().getDistanceTo(target.getTile());
		local tiles = distance - _skill.m.MinRange;
		local perTile = p.HitChanceAdditionalWithEachTile * p.HitChanceWithEachTileMult;
		local penalty = tiles * perTile;
		if (round1(penalty) != 0)
		{
			toHit += penalty;
			terms += B.term(penalty);
			ret.push(addLine(penalty, "Distance " + distance + " (" + tiles + " tiles × " + B.num(perTile) + ")"));
			lines = B.getStatLines(_data, user, p, "HitChanceAdditionalWithEachTile", "HitChanceWithEachTileMult", "per tile ", false);
			if (lines != null)
				ret.extend(lines);
		}
	}

	// Height
	local levelDifference = target.getTile().Level - user.getTile().Level;
	local height = levelDifference < 0 ? ::Const.Combat.LevelDifferenceToHitBonus : ::Const.Combat.LevelDifferenceToHitMalus * levelDifference;
	if (height != 0)
	{
		toHit += height;
		terms += B.term(height);
		ret.push(addLine(height, height > 0 ? "Higher ground" : "Target higher"));
	}

	// Multipliers on the whole chance (rare: a few perks and effects)
	if (absf(p.TotalAttackToHitMult - 1.0) >= 0.005)
	{
		toHit *= p.TotalAttackToHitMult;
		terms = "(" + terms + ") " + B.mult(p.TotalAttackToHitMult);
		ret.push(multLine(p.TotalAttackToHitMult, "Chance to hit"));
	}
	if (absf(pd.TotalDefenseToHitMult - 1.0) >= 0.005)
	{
		local bonus = ::Math.maxf(0, 100 - toHit) * (1.0 - pd.TotalDefenseToHitMult);
		toHit += bonus;
		terms += B.term(bonus);
		ret.push(addLine(bonus, "Target's evasion"));
	}

	// A shot that cannot divert any more has a penalty after the limits (Modular Vanilla attackEntity): a shot that
	// went astray before the roll (IsAstray), or a missed shot flying on to someone next to its target (vanilla
	// divertAttack calls attackEntity with _allowDiversion = false for that second roll).
	local chance = clampChance(toHit);
	local sum;
	if (isRanged && !_attackInfo.AllowDiversion && _skill.m.IsShowingProjectile)
	{
		local add = ::Const.Combat.MV_DiversionHitChanceAdd;
		ret.push(addLine(add, "Stray shot"));
		if (chance == toHit)
		{
			// Within the limits before the penalty: one sum
			terms += B.term(add);
			sum = terms + " = " + B.num(toHit + add) + limitNote(toHit + add);
		}
		else
		{
			// Limited first, then the penalty: two steps
			sum = terms + " = " + B.num(toHit) + " → " + B.num(chance) + B.term(add) + " = " + B.num(chance + add) + limitNote(chance + add);
		}
		chance = clampChance(chance + add);
	}
	else
	{
		sum = terms + " = " + B.num(toHit) + limitNote(toHit);
	}
	ret.push({ Icon = "ui/icons/hitchance.png", Text = "Chance to hit " + B.num(_attackInfo.ChanceToHit) + "%: " + sum });

	// Anything the steps above do not cover (another mod changing the hit chance) is said plainly
	if (absf(chance - _attackInfo.ChanceToHit) >= 1)
		ret.push({ Icon = "ui/tooltips/warning.png", Text = B.signed(_attackInfo.ChanceToHit - chance) + " from something not listed" });
	return ret;
}
