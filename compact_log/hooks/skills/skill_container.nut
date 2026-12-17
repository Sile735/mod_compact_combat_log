// Opens the recordings of the attack breakdown (see breakdown.nut). These wrap MSU's versions of the same functions
// (MSU replaces buildPropertiesForUse/ForDefense and wraps update), so the skills run exactly as without this mod.
// These run very often (the AI builds properties thousands of times per turn): outside a recording each one is a
// single check.
::CompactLog.HooksMod.hook("scripts/skills/skill_container", function(q) {
	// Only the rebuild asked for by Breakdown.recordUpdate is recorded, not the many other updates of a battle
	q.update = @(__original) { function update()
	{
		local B = ::CompactLog.Breakdown;
		if (B.WantUpdate == null)
			return __original();
		local actor = this.m.Actor;
		if (B.Recording != null || actor == null || ::MSU.isNull(actor) || actor.getID() != B.WantUpdate)
			return __original();

		B.WantUpdate = null;	// one recording per request, even if a skill triggers another update inside
		local fields = B.WantFields;
		local recording = B.begin(actor, "update", B.snap(actor.getBaseProperties(), fields), fields);
		try
		{
			B.runWrapped(this, B.PhaseFunctions.update, __original, [this]);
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
		if (::CompactLog.Frames.len() == 0)
			return __original(_caller, _targetEntity);
		local data = ::CompactLog.Breakdown.getAttackData();
		if (data == null)
			return __original(_caller, _targetEntity);
		return ::CompactLog.Breakdown.recordBuild(data, this.m.Actor, "use", this, __original, [_caller, _targetEntity], ::CompactLog.Breakdown.AttackFields);
	}}.buildPropertiesForUse;

	// The target's properties against one attack
	q.buildPropertiesForDefense = @(__original) { function buildPropertiesForDefense( _attacker, _skill )
	{
		if (::CompactLog.Frames.len() == 0)
			return __original(_attacker, _skill);
		local data = ::CompactLog.Breakdown.getAttackData();
		if (data == null)
			return __original(_attacker, _skill);
		return ::CompactLog.Breakdown.recordBuild(data, this.m.Actor, "defense", this, __original, [_attacker, _skill], ::CompactLog.Breakdown.DefenseFields);
	}}.buildPropertiesForDefense;

	// The attacker's skills changing a hit right before it lands, and the target's properties against that hit
	// (damage_breakdown.nut). HitData is only set while a hit is worked out.
	q.onBeforeTargetHit = @(__original) { function onBeforeTargetHit( _caller, _targetEntity, _hitInfo )
	{
		local B = ::CompactLog.Breakdown;
		if (B.HitData == null || B.Recording != null)
			return __original(_caller, _targetEntity, _hitInfo);
		return B.recordHit(B.HitData, this.m.Actor, _hitInfo, this, __original, [_caller, _targetEntity, _hitInfo]);
	}}.onBeforeTargetHit;

	q.buildPropertiesForBeingHit = @(__original) { function buildPropertiesForBeingHit( _attacker, _skill, _hitInfo )
	{
		local B = ::CompactLog.Breakdown;
		if (B.HitData == null || B.Recording != null)
			return __original(_attacker, _skill, _hitInfo);
		return B.recordBuild(B.HitData, this.m.Actor, "beinghit", this, __original, [_attacker, _skill, _hitInfo], B.ReceivedFields);
	}}.buildPropertiesForBeingHit;
});
