// Opens the recordings of the attack breakdown (see breakdown.nut). These wrap MSU's versions of the same functions
// (MSU replaces buildPropertiesForUse/ForDefense and wraps update), so the skills run exactly as without this mod.
::CompactLog.HooksMod.hook("scripts/skills/skill_container", function(q) {
	// Only the rebuild asked for by Breakdown.recordUpdate is recorded, not the many other updates of a battle
	q.update = @(__original) { function update()
	{
		local B = ::CompactLog.Breakdown;
		local actor = this.m.Actor;
		// Any rebuild makes the actor's kept morale recording out of date (morale_breakdown.nut)
		if (actor != null && !::MSU.isNull(actor) && (actor.getID() in B.MoraleUpdates))
			delete B.MoraleUpdates[actor.getID()];
		if (B.WantUpdate == null || B.Recording != null || actor == null || ::MSU.isNull(actor) || actor.getID() != B.WantUpdate)
			return __original();

		B.WantUpdate = null;	// one recording per request, even if a skill triggers another update inside
		local fields = B.WantFields;
		local recording = B.begin(actor, "update", B.snap(actor.getBaseProperties(), fields), fields);
		try
		{
			__original();
		}
		catch (e)
		{
			B.Recording = null;
			throw e;
		}
		B.Recording = null;
		if (recording.Ran)
		{
			// The update's result is the actor's new current properties; changes to any other object were scratch work
			B.keepStepsOn(recording, actor.getCurrentProperties());
			B.LastUpdate = recording;
		}
	}}.update;

	// The attacker's properties for one attack: recorded while an attack of the compact log is being made
	q.buildPropertiesForUse = @(__original) { function buildPropertiesForUse( _caller, _targetEntity )
	{
		local data = ::CompactLog.Breakdown.getAttackData();
		if (data == null)
			return __original(_caller, _targetEntity);
		return ::CompactLog.Breakdown.recordBuild(data, this.m.Actor, "use", this, __original, [_caller, _targetEntity]);
	}}.buildPropertiesForUse;

	// The target's properties against one attack
	q.buildPropertiesForDefense = @(__original) { function buildPropertiesForDefense( _attacker, _skill )
	{
		local data = ::CompactLog.Breakdown.getAttackData();
		if (data == null)
			return __original(_attacker, _skill);
		return ::CompactLog.Breakdown.recordBuild(data, this.m.Actor, "defense", this, __original, [_attacker, _skill]);
	}}.buildPropertiesForDefense;
});
