// Measures what each skill changes in the character properties, for the attack breakdown (see breakdown.nut).
// No skill class is hooked: while a recording runs, each skill of that one character gets a wrapper for the function
// being recorded, set on the skill object itself, and loses it right after. All other calls of the battle (the AI
// builds properties thousands of times per turn) run the skills exactly as without this mod.
// A wrapper on the object is only met by calls through the object (`skill.onUpdate(...)`); a subclass calling its
// parent's version goes past it, so each skill is measured once, as a whole.

local B = ::CompactLog.Breakdown;

// The functions each kind of recording measures
B.PhaseFunctions <- {
	update = ["onUpdate", "onAfterUpdate"],		// the actor's current properties being rebuilt
	use = ["onAnySkillUsed"],					// the attacker's properties for one attack
	defense = ["onBeingAttacked"],				// the target's properties against it
	hit = ["onBeforeTargetHit"],				// the attacker's skills changing the hit (damage_breakdown.nut)
	beinghit = ["onBeforeDamageReceived"]		// the target's skills against the hit
};

// What a wrapper does with a call, by function: _args are the call's arguments, without the skill
B.Recorders <- {
	onUpdate = @(_skill, _call, _args) B.record(_skill, _args[0], _call, _args),
	onAfterUpdate = @(_skill, _call, _args) B.record(_skill, _args[0], _call, _args),
	onAnySkillUsed = @(_skill, _call, _args) B.record(_skill, _args[2], _call, _args),
	onBeingAttacked = @(_skill, _call, _args) B.record(_skill, _args[2], _call, _args),
	onBeforeTargetHit = @(_skill, _call, _args) B.recordBeforeHit(_skill, _args[2], _call, _args),
	onBeforeDamageReceived = @(_skill, _call, _args) B.recordBeingHit(_skill, _args[2], _args[3], _call, _args)
};

// A function of its own, so that each wrapper keeps its own skill and original
local function makeWrapper( _skill, _original, _recorder, _recording )
{
	return function( ... )
	{
		// A skill calling another skill's function while one runs (Nimble working out its armor limit) is part of
		// the running one; and nothing is recorded once the recording is over
		if (_recording.Depth != 0 || B.Recording != _recording)
		{
			vargv.insert(0, _skill);
			return _original.acall(vargv);
		}
		return _recorder(_skill, _original, vargv);
	};
}

// Puts the wrappers on every skill of _container (also those waiting to be added) for the functions _names.
// Returns what B.unwrapSkills needs to undo it.
B.wrapSkills <- function( _container, _names )
{
	local undo = [];
	local lists = [_container.m.Skills];
	if ("SkillsToAdd" in _container.m)
		lists.push(_container.m.SkillsToAdd);
	foreach (list in lists)
	{
		foreach (skill in list)
		{
			if (typeof skill != "table")
				continue;
			foreach (name in _names)
			{
				local original = skill[name];
				// The skill's own slot (set by another mod) is put back afterwards; otherwise the slot is removed again
				undo.push([skill, name, skill.rawin(name) ? original : null]);
				skill.rawset(name, makeWrapper(skill, original, B.Recorders[name], B.Recording));
			}
		}
	}
	return undo;
}

B.unwrapSkills <- function( _undo )
{
	for (local i = _undo.len() - 1; i >= 0; i--)
	{
		local u = _undo[i];
		if (u[2] != null)
			u[0].rawset(u[1], u[2]);
		else
			u[0].rawdelete(u[1]);
	}
}

// Runs _call (with _args, `this` first) while the skills of _container are wrapped for _names
B.runWrapped <- function( _container, _names, _call, _args )
{
	local undo = B.wrapSkills(_container, _names);
	local result;
	try
	{
		result = _call.acall(_args);
	}
	catch (e)
	{
		B.unwrapSkills(undo);
		throw e;
	}
	B.unwrapSkills(undo);
	return result;
}
