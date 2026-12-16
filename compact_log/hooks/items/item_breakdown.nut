// Items that change a hit on their wearer (armor attachments like Additional Padding or Bone Platings, some named
// shields): measured for the damage breakdown, see damage_breakdown.nut. Outside a recorded hit it is one check.
::CompactLog.HooksMod.hookTree("scripts/items/item", function(q) {
	q.onBeforeDamageReceived = @(__original) { function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
	{
		if (::CompactLog.Breakdown.HitData == null)
			return __original(_attacker, _skill, _hitInfo, _properties);
		return ::CompactLog.Breakdown.recordItem(this, _hitInfo, _properties, __original, [_attacker, _skill, _hitInfo, _properties]);
	}}.onBeforeDamageReceived;
});
