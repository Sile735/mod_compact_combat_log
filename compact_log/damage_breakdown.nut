// Breakdown of a hit's damage: the damage roll and everything that raised or lowered it, on the attacker's and on the
// target's side, for the hitpoint damage, the armor damage and the part that ignores armor, then the sums.
//
// The numbers come from the same recordings as the hit chance (breakdown.nut), plus two made while the hit lands:
// - "hit": the attacker's skills changing the hit info (onBeforeTargetHit), see recordHit
// - "beinghit": buildPropertiesForBeingHit, the target's properties against this hit (onBeforeDamageReceived: Nimble,
//   Battle Forged, ...). The target's items get their turn right after it (armor attachments), see recordItem.
// Changes to the hit info itself are kept in the recording's InfoSteps, always as differences.
//
// A ranged hit lands after its attack is over, so the attack's data travels with Modular Vanilla's attack info
// (CL_Breakdown) and is put in B.HitData while the hit is worked out. Damage outside of attacks (bleeding, burning,
// ...) gets data of its own, without the attacker's side.
//
// Like everywhere in the breakdown, whatever no skill or item accounts for is listed as "other".

local CL = ::CompactLog;
local B = CL.Breakdown;

// What is measured for the attacker and for the target of an attack. Each side only needs its own fields.
B.AttackFields <- [
	"MeleeSkill", "MeleeSkillMult", "RangedSkill", "RangedSkillMult",
	"HitChanceAdditionalWithEachTile", "HitChanceWithEachTileMult",
	"TotalAttackToHitMult", "OffensiveReachIgnore",
	"DamageRegularMin", "DamageRegularMax", "DamageRegularMult", "DamageArmorMult",
	"DamageTotalMult", "MeleeDamageMult", "RangedDamageMult", "DamageAdditionalWithEachTile",
	"DamageDirectAdd", "DamageDirectMeleeAdd", "DamageDirectRangedAdd", "DamageDirectMult",
	"DamageAgainstMult#0", "DamageAgainstMult#1"
];
B.ReceivedFields <- [
	"DamageReceivedRegularMult", "DamageReceivedArmorMult", "DamageReceivedDirectMult",
	"DamageReceivedTotalMult", "DamageReceivedMeleeMult", "DamageReceivedRangedMult",
	"DamageRegularReduction", "DamageArmorReduction"
];
B.DefenseFields <- [
	"MeleeDefense", "MeleeDefenseMult", "RangedDefense", "RangedDefenseMult",
	"TotalDefenseToHitMult", "DefensiveReachIgnore"
];
B.DefenseFields.extend(B.ReceivedFields);
B.InfoFields <- ["DamageRegular", "DamageArmor", "DamageDirect", "DamageMinimum", "BodyDamageMult"];

B.HitData <- null;		// the breakdown data of the hit being worked out right now
B.ItemDepth <- 0;		// > 0 while a recorded item function runs (armor calls its attachment's version)

// ---------------------------------------------------------------- recording

// Runs _call with B.HitData set to _data
B.withHitData <- function( _data, _call )
{
	local previous = B.HitData;
	B.HitData = _data;
	local ret;
	try
	{
		ret = _call();
	}
	catch (e)
	{
		B.HitData = previous;
		throw e;
	}
	B.HitData = previous;
	return ret;
}

// Adds what changed in the hit info since _before to _recording, under _name
B.addInfoStep <- function( _recording, _name, _before, _hitInfo )
{
	local changes = {};
	foreach (field, old in _before)
	{
		if (_hitInfo[field] != old)
			changes[field] <- _hitInfo[field] - old;
	}
	if (changes.len() != 0)
		_recording.InfoSteps.push({ Name = _name, Changes = changes });
}

// The attacker's skills changing the hit info right before the hit (the container's onBeforeTargetHit)
B.recordHit <- function( _data, _actor, _hitInfo, _container, _call, _args )
{
	local args = [_container];
	args.extend(_args);
	if (_actor == null || ::MSU.isNull(_actor))
		return _call.acall(args);

	local recording = B.begin(_actor, "hit", B.snap(_hitInfo, B.InfoFields), B.InfoFields);
	recording.HitInfo <- _hitInfo;
	local ret;
	try
	{
		ret = B.runWrapped(_container, B.PhaseFunctions.hit, _call, args);
	}
	catch (e)
	{
		B.Recording = null;
		throw e;
	}
	B.Recording = null;
	recording.Steps = [];	// other skill functions that ran in between, not about this hit
	_data.Hits.push(recording);
	return ret;
}

// One skill's onBeforeTargetHit during the "hit" recording
B.recordBeforeHit <- function( _skill, _hitInfo, _call, _args )
{
	local r = B.Recording;
	local before = B.snap(_hitInfo, B.InfoFields);
	local args = [_skill];
	args.extend(_args);
	local ret;
	r.Depth++;
	try
	{
		ret = _call.acall(args);
	}
	catch (e)
	{
		r.Depth--;
		throw e;
	}
	r.Depth--;
	if (_hitInfo == r.HitInfo)
		B.addInfoStep(r, B.getSourceName(_skill), before, _hitInfo);
	return ret;
}

// One skill's onBeforeDamageReceived during the "beinghit" recording: its changes to the target's properties
// (B.record) and to the hit info
B.recordBeingHit <- function( _skill, _hitInfo, _properties, _call, _args )
{
	local r = B.Recording;
	local before = B.snap(_hitInfo, B.InfoFields);
	local ret = B.record(_skill, _properties, _call, _args);
	B.addInfoStep(r, B.getSourceName(_skill), before, _hitInfo);
	return ret;
}

// An item's onBeforeDamageReceived: added to the recording of the target's properties against this hit. Armor does
// nothing here but call its attachment, so the attachment is named.
B.recordItem <- function( _item, _hitInfo, _properties, _call, _args )
{
	local args = [_item];
	args.extend(_args);
	local build = B.HitData != null && B.ItemDepth == 0 ? B.findBuild(B.HitData, _properties) : null;
	if (build == null)
		return _call.acall(args);

	// The name first: an item may be used up by this
	local name = _item.getName();
	if (::MSU.isIn("Upgrade", _item.m, true) && _item.m.Upgrade != null && !::MSU.isNull(_item.m.Upgrade))
		name = _item.m.Upgrade.getName();
	local before = B.snap(_properties, B.ReceivedFields);
	local infoBefore = B.snap(_hitInfo, B.InfoFields);
	local ret;
	B.ItemDepth++;
	try
	{
		ret = _call.acall(args);
	}
	catch (e)
	{
		B.ItemDepth--;
		throw e;
	}
	B.ItemDepth--;

	local changes = {};
	foreach (field, old in before)
	{
		local now = B.get(_properties, field);
		if (now == old || (B.isMult(field) && old == 0))
			continue;
		changes[field] <- B.isMult(field) ? now.tofloat() / old : now - old;
	}
	if (changes.len() != 0)
		build.Steps.push({ ID = "item", Name = name, Changes = changes, Callbacks = null });
	B.addInfoStep(build, name, infoBefore, _hitInfo);
	return ret;
}

// ---------------------------------------------------------------- text

local OfTarget = " (target)";

local function absf( _x )
{
	return _x < 0 ? -_x : _x;
}

local function pct( _x )
{
	return B.num(_x * 100) + "%";
}

local function colored( _text, _isGood )
{
	return _isGood ? ::MSU.Text.colorPositive(_text) : ::MSU.Text.colorNegative(_text);
}

// A sum written out while it is worked out: "(52 ×1.2 + 4) ×0.6"
local function newSum( _start )
{
	return { Text = B.num(_start), Value = _start.tofloat(), IsSum = false };
}

local function sumAdd( _sum, _x )
{
	_sum.Value += _x;
	if (absf(_x) < 0.05)
		return;
	_sum.Text += B.term(_x);
	_sum.IsSum = true;
}

local function sumMult( _sum, _x )
{
	_sum.Value *= _x;
	if (absf(_x - 1.0) < 0.005)
		return;
	_sum.Text = (_sum.IsSum ? "(" + _sum.Text + ")" : _sum.Text) + " " + B.mult(_x);
	_sum.IsSum = false;
}

// Everything that made a field of _properties what it is: [[name, change]], a ratio for a multiplier, a difference
// for anything else. The character's own value comes first, under _baseName; "other" comes last.
local function getParts( _data, _entity, _properties, _field, _baseName = "base" )
{
	local total = B.get(_properties, _field);
	if (total == null)
		return [];
	local isMult = B.isMult(_field);
	local id = _entity != null && !::MSU.isNull(_entity) ? _entity.getID() : null;
	local update = id != null && id in _data.Updates ? _data.Updates[id] : null;
	local build = B.findBuild(_data, _properties);

	local ret = [];
	local sum = isMult ? 1.0 : 0;
	local first = update != null ? update : build;
	if (first != null && _field in first.Start)
	{
		sum = first.Start[_field];
		ret.push([update != null ? _baseName : "before the hit", sum]);
	}
	foreach (rec in [update, build])
	{
		if (rec == null)
			continue;
		foreach (step in rec.Steps)
		{
			if (!(_field in step.Changes))
				continue;
			local change = step.Changes[_field];
			ret.push([step.Name, change]);
			sum = isMult ? sum * change : sum + change;
		}
	}
	if (!isMult)
		ret.push(["other", total - sum]);
	else if (sum != 0)
		ret.push(["other", total.tofloat() / sum]);
	return ret;
}

// The steps that changed a hit info field, and "other" for the rest of _total
local function getInfoParts( _steps, _field, _total )
{
	local ret = [];
	foreach (step in _steps)
	{
		if (!(_field in step.Changes))
			continue;
		ret.push([step.Name, step.Changes[_field]]);
		_total -= step.Changes[_field];
	}
	ret.push(["other", _total]);
	return ret;
}

local function addMultLines( _lines, _parts, _suffix = "" )
{
	foreach (part in _parts)
	{
		if (absf(part[1] - 1.0) >= 0.005)
			_lines.push(B.multLine(part[1], part[0] + _suffix));
	}
}

local function addFlatLines( _lines, _parts, _suffix = "", _sign = 1 )
{
	foreach (part in _parts)
	{
		if (absf(part[1]) >= 0.05)
			_lines.push(B.addLine(part[1] * _sign, part[0] + _suffix));
	}
}

// For a share of the damage: +5% Crossbow Mastery
local function addPctLines( _lines, _parts, _suffix = "" )
{
	foreach (part in _parts)
	{
		if (absf(part[1]) >= 0.0005)
			_lines.push({ Icon = part[1] >= 0 ? B.Plus : B.Minus, Text = colored((part[1] >= 0 ? "+" : "") + pct(part[1]), part[1] >= 0) + " " + part[0] + _suffix });
	}
}

// The roll and where its range comes from: "Rolled 52 of 45 to 70 Greatsword", or a line for each source if there are more
local function addRollLines( _lines, _roll, _min, _max, _mins, _maxs )
{
	local rolled = "[b]Rolled " + B.num(_roll) + " of " + B.num(_min) + " to " + B.num(_max) + "[/b]";
	local names = [], sums = [{}, {}];	// a source may change only one end of the range
	foreach (i, parts in [_mins, _maxs])
	{
		foreach (part in parts)
		{
			if (names.find(part[0]) == null)
			{
				names.push(part[0]);
				sums[0][part[0]] <- 0;
				sums[1][part[0]] <- 0;
			}
			sums[i][part[0]] += part[1];
		}
	}
	names = names.filter(@(_, _name) absf(sums[0][_name]) >= 0.05 || absf(sums[1][_name]) >= 0.05);
	if (names.len() == 1 && absf(sums[0][names[0]] - _min) < 0.05 && absf(sums[1][names[0]] - _max) < 0.05)
	{
		_lines.push({ Icon = B.BaseIcon, Text = rolled + " " + names[0] });
		return;
	}
	_lines.push({ Icon = B.BaseIcon, Text = rolled });
	foreach (name in names)
	{
		local a = sums[0][name], b = sums[1][name];
		local text = B.signed(a) + (absf(a - b) < 0.05 ? "" : " to " + B.signed(b));
		_lines.push({ Icon = a + b >= 0 ? B.Plus : B.Minus, Text = colored(text, a + b >= 0) + " " + name });
	}
}

// One kind of damage (_kind: "Regular" for hitpoints, "Armor") from the roll to what arrives at the target.
// _c: see getDamageLines. Returns { Lines, Sum }; Sum.Value is the result.
local function getDamageSection( _kind, _c )
{
	local field = "Damage" + _kind;
	local lines = [], sum;
	local p = _c.Use;
	local atEntry = _c.Entry[field];

	// The attacker's side
	if (p != null)
	{
		local rolled = _c.Hit.Start[field];
		local kindField = "Damage" + _kind + "Mult";
		local typeField = _c.IsRanged ? "RangedDamageMult" : "MeleeDamageMult";
		local all = p.DamageTotalMult * p[typeField];
		local extra = _c.Distance * p.DamageAdditionalWithEachTile;
		// The game only keeps the result of its roll, so the roll is worked out backwards
		local roll = all > 0 && p[kindField] > 0 ? (rolled / all - extra) / p[kindField] : null;
		if (roll != null && roll >= p.DamageRegularMin - 0.5 && roll <= p.DamageRegularMax + 0.5)
		{
			sum = newSum(roll);
			addRollLines(lines, roll, p.DamageRegularMin, p.DamageRegularMax, getParts(_c.Data, _c.Attacker, p, "DamageRegularMin"), getParts(_c.Data, _c.Attacker, p, "DamageRegularMax"));
			addMultLines(lines, getParts(_c.Data, _c.Attacker, p, kindField), _kind == "Armor" ? " (against armor)" : "");
			sumMult(sum, p[kindField]);
			addFlatLines(lines, [["Distance " + _c.Distance + " (" + B.signed(p.DamageAdditionalWithEachTile) + " per tile)", extra]]);
			sumAdd(sum, extra);
			local totals = getParts(_c.Data, _c.Attacker, p, "DamageTotalMult");
			// Modular Vanilla lowers the damage of a stray shot after the properties are built
			if (_c.IsRanged && totals.len() != 0 && totals.top()[0] == "other" && absf(totals.top()[1] - ::Const.Combat.MV_DiversionDamageMult) < 0.005)
				totals.top()[0] = "Stray shot";
			addMultLines(lines, totals);
			addMultLines(lines, getParts(_c.Data, _c.Attacker, p, typeField));
			sumMult(sum, all);
		}
		else
		{
			sum = newSum(rolled);	// another mod works out the damage in its own way: start from its result
			lines.push({ Icon = B.BaseIcon, Text = "[b]" + B.num(rolled) + " damage[/b]" });
		}
		addFlatLines(lines, getInfoParts(_c.Hit.InfoSteps, field, atEntry - rolled));
		sumAdd(sum, atEntry - rolled);
	}
	else
	{
		sum = newSum(atEntry);
		lines.push({ Icon = B.BaseIcon, Text = "[b]" + B.num(atEntry) + " damage[/b]" });
	}

	// The target's side
	local q = _c.Received;
	foreach (step in _c.InfoSteps)
	{
		if (!(field in step.Changes))
			continue;
		addFlatLines(lines, [[step.Name, step.Changes[field]]], OfTarget);
		sumAdd(sum, step.Changes[field]);
	}
	addFlatLines(lines, getParts(_c.Data, _c.Entity, q, field + "Reduction"), OfTarget, -1);
	sumAdd(sum, -q[field + "Reduction"]);
	local mult = 1.0;
	local fields = ["DamageReceived" + _kind + "Mult", "DamageReceivedTotalMult"];
	if (_c.Skill != null)
		fields.push(_c.IsRanged ? "DamageReceivedRangedMult" : "DamageReceivedMeleeMult");
	foreach (f in fields)
	{
		addMultLines(lines, getParts(_c.Data, _c.Entity, q, f), OfTarget);
		mult *= q[f];
	}
	sumMult(sum, mult);
	return { Lines = lines, Sum = sum };
}

// The lines of a section with its title in front and its sum behind. _actual: the number the game used.
local function pushDamageSection( _lines, _title, _icon, _section, _actual )
{
	local sum = _section.Sum;
	_lines.push({ Icon = _icon, Text = "[b]" + _title + " " + B.num(_actual) + "[/b]" });
	_lines.extend(_section.Lines);
	if (sum.Text != B.num(sum.Value))
		_lines.push({ Icon = _icon, Text = sum.Text + " = " + B.num(sum.Value) });
	if (absf(sum.Value - _actual) >= 1)
		_lines.push({ Icon = "ui/tooltips/warning.png", Text = B.signed(_actual - sum.Value) + " from something not listed" });
}

// The share of the damage that ignores armor: the skill's own, what the attacker adds, what the target takes off
local function getDirectLines( _c )
{
	local lines = [];
	local p = _c.Use;
	local atEntry = _c.Entry.DamageDirect;
	if (p != null && _c.Skill != null)
	{
		local own = _c.Skill.getDirectDamage();
		local typeField = _c.IsRanged ? "DamageDirectRangedAdd" : "DamageDirectMeleeAdd";
		lines.push({ Icon = B.BaseIcon, Text = "[b]" + pct(own) + " " + _c.Skill.getName() + "[/b]" });
		addPctLines(lines, getParts(_c.Data, _c.Attacker, p, "DamageDirectAdd"));
		addPctLines(lines, getParts(_c.Data, _c.Attacker, p, typeField));
		addMultLines(lines, getParts(_c.Data, _c.Attacker, p, "DamageDirectMult"));
		local total = p.DamageDirectMult * (own + p.DamageDirectAdd + p[typeField]);
		if (total > 1.0005)
		{
			lines.push({ Icon = B.Minus, Text = "At most 100%" });
			total = 1.0;
		}
		foreach (part in getInfoParts(_c.Hit.InfoSteps, "DamageDirect", atEntry - total))
		{
			// Reforged's limit is a nameless skill: 95% at most, with a chance to ignore armor completely instead
			if (part[0] == "special.rf_direct_damage_limiter")
				part[0] = atEntry >= 1.0 ? "Lucky hit: ignores armor completely" : "Limit";
			addPctLines(lines, [part]);
		}
	}
	else
	{
		lines.push({ Icon = B.BaseIcon, Text = "[b]" + pct(atEntry) + " base[/b]" });
	}
	foreach (step in _c.InfoSteps)
	{
		if ("DamageDirect" in step.Changes)
			addPctLines(lines, [[step.Name, step.Changes.DamageDirect]], OfTarget);
	}
	addMultLines(lines, getParts(_c.Data, _c.Entity, _c.Received, "DamageReceivedDirectMult"), OfTarget);
	return lines;
}

// What multiplies the damage that gets to the hitpoints: a head hit, and what changes it
local function getBodyPartLines( _c )
{
	local lines = [];
	local partName = _c.Info.BodyPart == ::Const.BodyPart.Head ? "Head hit" : "Body hit";
	local value = 1.0;
	// Changes are kept as differences, but this is a multiplier: show the ratio
	local addSteps = function( _steps, _suffix )
	{
		foreach (step in _steps)
		{
			if (!("BodyDamageMult" in step.Changes) || value == 0)
				continue;
			local after = value + step.Changes.BodyDamageMult;
			addMultLines(lines, [[step.Name, after / value]], _suffix);
			value = after;
		}
	};

	if (_c.Use != null)
	{
		addMultLines(lines, getParts(_c.Data, _c.Attacker, _c.Use, "DamageAgainstMult#" + _c.Info.BodyPart, partName));
		value = _c.Hit.Start.BodyDamageMult;
		addSteps(_c.Hit.InfoSteps, "");
	}

	// Before the target's skills run, the game sets it to 1 for a target that is immune to head hits
	local atTarget = _c.Info.BodyDamageMult;
	foreach (step in _c.InfoSteps)
	{
		if ("BodyDamageMult" in step.Changes)
			atTarget -= step.Changes.BodyDamageMult;
	}
	if (value != 0 && absf(atTarget - value) >= 0.005)
	{
		local isImmune = _c.Use != null && absf(atTarget - 1.0) < 0.005;
		addMultLines(lines, [[isImmune ? "Immune to head hits" : partName, atTarget / value]], isImmune ? OfTarget : "");
	}
	value = atTarget;
	addSteps(_c.InfoSteps, OfTarget);
	return lines;
}

// The details of a hit's damage, one short line per step:
//   Damage roll 37.4 / Rolled 52 of 45 to 70 Greatsword / ×1.2 Executioner / ×0.6 Nimble (target)
//   52 ×1.2 ×0.6 = 37.4
//   ----
//   Armor damage roll ... (the same for armor; left out when there is no armor)
//   ----
//   Ignores armor 35% / 25% Overhead Strike / +10% Bullseye
//   ----
//   Hitpoints lost 14 / Through the armor: 37.4 × 35% - 4 (10% of the 40 armor left) = 9.1 / ×1.5 Head hit
//   9.1 ×1.5 = 13.6, rounded to 14
// The same steps as Modular Vanilla's skill.onScheduledTargetHit and actor.MV_calc...DamageReceived.
// _before: the snapshot taken when the damage arrived (its Info: the hit info at that moment).
// Null when the game did not work out any damage.
B.getDamageLines <- function( _data, _entity, _attacker, _skill, _hitInfo, _before )
{
	local q = "MV_PropertiesForBeingHit" in _hitInfo ? _hitInfo.MV_PropertiesForBeingHit : null;
	if (_data == null || q == null)
		return null;

	local hit = null;
	foreach (h in _data.Hits)
	{
		if (h.HitInfo == _hitInfo)
			hit = h;
	}
	local build = B.findBuild(_data, q);
	local c = {
		Data = _data,
		Entity = _entity,
		Attacker = _attacker,
		Skill = _skill,
		IsRanged = _skill != null && _skill.isRanged(),
		Info = _hitInfo,
		Entry = _before.Info,
		Hit = hit,
		Use = hit != null ? _hitInfo.MV_PropertiesForUse : null,	// the attacker's properties; null: not an attack
		Received = q,
		InfoSteps = build != null ? build.InfoSteps : [],
		Distance = _before.Distance
	};

	local ret = [];
	local full = _hitInfo.DamageRegular;
	local ignoresAll = _hitInfo.DamageDirect >= 1.0;	// then the game leaves the armor alone
	local stopped = ignoresAll ? 0 : _hitInfo.DamageInflictedArmor;
	local armorLeft = ignoresAll ? 0 : _hitInfo.MV_ArmorRemaining;
	local hasArmor = stopped + armorLeft > 0;

	pushDamageSection(ret, hasArmor ? "Hitpoint damage roll" : "Damage roll", "ui/icons/regular_damage.png", getDamageSection("Regular", c), full);

	// Damage to armor has a roll of its own
	if (hasArmor)
	{
		ret.push(::CompactLog.Divider);
		pushDamageSection(ret, "Armor damage roll", "ui/icons/armor_damage.png", getDamageSection("Armor", c), _hitInfo.DamageArmor);
		if (armorLeft <= 0 && _hitInfo.DamageArmor >= stopped + 1)	// the game may round what it took off
			ret.push({ Icon = "ui/icons/armor_damage.png", Text = "Only " + B.num(stopped) + " armor was left to destroy" });
	}

	// Without any armor the split makes no difference to the result
	local share = _hitInfo.DamageDirect * q.DamageReceivedDirectMult;
	if (hasArmor || (ignoresAll && c.Use != null))
	{
		ret.push(::CompactLog.Divider);
		ret.push({ Icon = "ui/icons/direct_damage.png", Text = "[b]Ignores armor " + pct(share) + "[/b]" });
		ret.extend(getDirectLines(c));
	}

	// The hitpoints
	ret.push(::CompactLog.Divider);
	ret.push({ Icon = "ui/icons/health.png", Text = "[b]Hitpoints lost " + B.num(_hitInfo.DamageInflictedHitpoints) + "[/b]" });
	local mitigation = ::Const.Combat.ArmorDirectDamageMitigationMult;
	local through = ::Math.maxf(0.0, full * share - armorLeft * mitigation);
	local rest = full * ::Math.maxf(0.0, 1.0 - share);
	local over = armorLeft <= 0 ? ::Math.max(0, rest - stopped) : 0;	// Math.max as in the game, with its rounding
	local sum;
	if (hasArmor)
	{
		local text = B.num(full) + " × " + pct(share);
		if (armorLeft > 0)
			text += " - " + B.num(armorLeft * mitigation) + " (" + pct(mitigation) + " of the " + B.num(armorLeft) + " armor left)";
		ret.push({ Icon = "ui/icons/direct_damage.png", Text = "Through the armor: " + text + " = " + B.num(through) + (full * share < armorLeft * mitigation ? ", at least 0" : "") });
		if (armorLeft <= 0)
			ret.push({ Icon = "ui/icons/armor_damage.png", Text = "Armor destroyed, the rest: " + B.num(full) + " × " + pct(::Math.maxf(0.0, 1.0 - share)) + " - " + B.num(stopped) + " armor = " + B.num(over) + (rest < stopped ? ", at least 0" : "") });
		sum = newSum(through);
		sumAdd(sum, over);
	}
	else
	{
		sum = newSum(through + over);
	}
	ret.extend(getBodyPartLines(c));
	sumMult(sum, _hitInfo.BodyDamageMult);

	local result = ::Math.max(0, ::Math.round(sum.Value));
	local minimum = ::Math.min(::Math.round(_hitInfo.DamageMinimum), ::Math.round(_hitInfo.DamageMinimum * q.DamageReceivedTotalMult));
	local text = sum.Text;
	if (text != B.num(sum.Value))
		text += " = " + B.num(sum.Value);
	if (minimum > result)
	{
		result = minimum;
		text += ", minimum " + B.num(minimum);
	}
	else if (absf(sum.Value - result) >= 0.05)
	{
		text += ", rounded to " + B.num(result);
	}
	if (text != B.num(_hitInfo.DamageInflictedHitpoints))	// nothing to explain when it is the same number again
		ret.push({ Icon = "ui/icons/health.png", Text = text });
	if (absf(result - _hitInfo.DamageInflictedHitpoints) >= 1)
		ret.push({ Icon = "ui/tooltips/warning.png", Text = B.signed(_hitInfo.DamageInflictedHitpoints - result) + " from something not listed" });
	return ret;
}
