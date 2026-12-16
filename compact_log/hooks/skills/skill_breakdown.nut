// Measures what each skill changes in the character properties, for the attack breakdown (see breakdown.nut).
// hookTree wraps these functions in every skill class, including the ones that do not override them. A subclass that
// calls its parent's version runs two wrappers; the recording's Depth makes only the outermost one count.
// Without an open recording (all the time, except during an attack of the compact log) each wrapper is one check.
::CompactLog.HooksMod.hookTree("scripts/skills/skill", function(q) {
	q.onUpdate = @(__original) { function onUpdate( _properties )
	{
		if (!::CompactLog.Breakdown.isRecorded(this))
			return __original(_properties);
		return ::CompactLog.Breakdown.record(this, _properties, __original, [_properties]);
	}}.onUpdate;

	q.onAfterUpdate = @(__original) { function onAfterUpdate( _properties )
	{
		if (!::CompactLog.Breakdown.isRecorded(this))
			return __original(_properties);
		return ::CompactLog.Breakdown.record(this, _properties, __original, [_properties]);
	}}.onAfterUpdate;

	q.onAnySkillUsed = @(__original) { function onAnySkillUsed( _skill, _targetEntity, _properties )
	{
		if (!::CompactLog.Breakdown.isRecorded(this))
			return __original(_skill, _targetEntity, _properties);
		return ::CompactLog.Breakdown.record(this, _properties, __original, [_skill, _targetEntity, _properties]);
	}}.onAnySkillUsed;

	q.onBeingAttacked = @(__original) { function onBeingAttacked( _attacker, _skill, _properties )
	{
		if (!::CompactLog.Breakdown.isRecorded(this))
			return __original(_attacker, _skill, _properties);
		return ::CompactLog.Breakdown.record(this, _properties, __original, [_attacker, _skill, _properties]);
	}}.onBeingAttacked;

	// While a hit lands (damage_breakdown.nut): the attacker's skills changing the hit ...
	q.onBeforeTargetHit = @(__original) { function onBeforeTargetHit( _skill, _targetEntity, _hitInfo )
	{
		local B = ::CompactLog.Breakdown;
		if (!B.isRecorded(this) || B.Recording.Phase != "hit")
			return __original(_skill, _targetEntity, _hitInfo);
		return B.recordBeforeHit(this, _hitInfo, __original, [_skill, _targetEntity, _hitInfo]);
	}}.onBeforeTargetHit;

	// ... and the target's skills changing its properties against this hit, sometimes the hit itself
	q.onBeforeDamageReceived = @(__original) { function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
	{
		local B = ::CompactLog.Breakdown;
		if (!B.isRecorded(this) || B.Recording.Phase != "beinghit")
			return __original(_attacker, _skill, _hitInfo, _properties);
		return B.recordBeingHit(this, _hitInfo, _properties, __original, [_attacker, _skill, _hitInfo, _properties]);
	}}.onBeforeDamageReceived;
});
