// Attacks: every attackEntity call is one event (one line). Modular Vanilla splits the attack into steps; this mod
// replaces its log step (MV_printAttackToLog) and groups the later steps under the same event:
// - MV_onAttackRolled tags the attack info with the event, so a hit that lands later (projectile) finds it again
// - onScheduledTargetHit (the hit itself, now or after the projectile flew) runs inside the event's frame
// - onShieldHit (a miss that hits the shield) too
::CompactLog.HooksMod.hook("scripts/skills/skill", function(q) {
	q.attackEntity = @(__original) { function attackEntity( _user, _targetEntity, _allowDiversion = true )
	{
		local CL = ::CompactLog;
		if (!CL.isActive() || _user == null || _targetEntity == null)
			return __original(_user, _targetEntity, _allowDiversion);

		local eventID = CL.newEventID();
		CL.LastEventByUser[_user.getID()] <- eventID;
		// Walk up the frame stack so recursive attacks by the same user (such as a diverted stray crossbow/bow shot)
		// group under the enclosing skill.use instead of creating a duplicate ability usage row.
		local useFrame = null;
		local userID = _user.getID();
		for (local i = CL.Frames.len() - 1; i >= 0; i--)
		{
			local f = CL.Frames[i];
			if (f.IsUse && f.UserID == userID)
			{
				useFrame = f;
				break;
			}
		}
		if (useFrame != null)
			useFrame.LastAttackID = eventID;
		local frame = CL.openFrame(eventID, [_user, _targetEntity]);
		if (useFrame != null)
			frame.UseID = useFrame.ID;
		frame.TargetID = _targetEntity.getID();
		frame.Skill = this;

		local ret, error = null;
		try
		{
			// Breakdown of the attack's numbers: rebuild both sides' current properties while recording what each
			// skill adds, then let the attack record its own property builds (breakdown.nut)
			if (CL.getSetting("ShowBreakdown"))
			{
				local data = CL.Breakdown.newAttackData();
				data.Updates[_user.getID()] <- CL.Breakdown.recordUpdate(_user, CL.Breakdown.AttackFields);
				data.Updates[_targetEntity.getID()] <- CL.Breakdown.recordUpdate(_targetEntity, CL.Breakdown.DefenseFields);
				frame.Breakdown = data;
			}
			ret = __original(_user, _targetEntity, _allowDiversion);
		}
		catch (e)
		{
			error = e;
		}

		// The defender rolled again after the roll was printed (e.g. a reroll-defense effect)
		if (error == null && frame.AttackInfo != null && frame.PrintedRoll != null && frame.AttackInfo.Roll != frame.PrintedRoll)
			CL.sendReroll(frame);

		CL.closeFrame(frame);
		if (error != null)
			throw error;
		return ret;
	}}.attackEntity;

	// Any skill use is an event too. Attacks inside it get their own lines (above); for other skills (Shieldwall,
	// Warcry, Rotation, ...) the line names who used what on whom, the stats it changed and the effects it gave.
	q.use = @(__original) { function use( _targetTile, _forFree = false )
	{
		local CL = ::CompactLog;
		local user = this.getContainer() != null ? this.getContainer().getActor() : null;
		if (!CL.isActive() || user == null || ::MSU.isNull(user) || !user.isPlacedOnMap())
			return __original(_targetTile, _forFree);

		local target = CL.getTargetOf(this, user, _targetTile);
		local stats = CL.getStats(user);
		if (stats == null)
			return __original(_targetTile, _forFree);
		local before = { Stats = stats, AP = user.getActionPoints(), Fatigue = user.getFatigue() };
		local frame = CL.openFrame(CL.newEventID(), target != null ? [user, target] : [user]);
		frame.IsUse = true;
		frame.Skill = this;
		CL.beginBuffer();	// morale checks and the like inside it go after the head

		local r, error = null;
		try
		{
			r = CL.callCapturing(this, __original, [_targetTile, _forFree]);
		}
		catch (e)
		{
			error = e;
		}
		local held = CL.endBuffer();

		if (error == null && r.Result && frame.LastAttackID == null && !::MSU.isNull(user) && user.isAlive())
			CL.sendUse(this, user, target, before, r.Lines, frame);
		else if (error == null)
			CL.sendExtras(frame.LastAttackID != null ? frame.LastAttackID : frame.ID, r.Lines);
		CL.flushBuffer(held);
		CL.closeFrame(frame);
		if (error != null)
			throw error;
		return r.Result;
	}}.use;

	q.MV_onAttackRolled = @(__original) { function MV_onAttackRolled( _attackInfo )
	{
		__original(_attackInfo);
		local frame = ::CompactLog.getCurrentFrame();
		if (frame != null)
		{
			_attackInfo.CL_EventID <- frame.ID;
			_attackInfo.CL_Breakdown <- frame.Breakdown;	// for the damage, which may land after the attack is over
			frame.AttackInfo = _attackInfo;
		}
	}}.MV_onAttackRolled;

	// Only called when both sides are visible to the player, like the line it replaces
	q.MV_printAttackToLog = @(__original) { function MV_printAttackToLog( _attackInfo )
	{
		local frame = ::CompactLog.getCurrentFrame();
		if (frame == null || !::CompactLog.isActive())
			return __original(_attackInfo);
		if (::CompactLog.IsNormalLog)
			::CompactLog.callCapturing(this, __original, [_attackInfo]);	// shown, and not again in the report
		::CompactLog.sendAttack(this, _attackInfo, frame);
	}}.MV_printAttackToLog;

	q.onScheduledTargetHit = @(__original) { function onScheduledTargetHit( _info )
	{
		local CL = ::CompactLog;
		if (!CL.isActive())
			return __original(_info);

		local eventID = null;
		if ("MV_AttackInfo" in _info && _info.MV_AttackInfo != null && "CL_EventID" in _info.MV_AttackInfo)
			eventID = _info.MV_AttackInfo.CL_EventID;
		else if ("User" in _info && !::MSU.isNull(_info.User) && _info.User.getID() in CL.LastEventByUser)
			eventID = CL.LastEventByUser[_info.User.getID()];
		if (eventID == null)
			return __original(_info);

		local target = "TargetEntity" in _info ? _info.TargetEntity : null;
		local data = "MV_AttackInfo" in _info && _info.MV_AttackInfo != null && "CL_Breakdown" in _info.MV_AttackInfo ? _info.MV_AttackInfo.CL_Breakdown : null;
		local self = this;
		local original = __original;
		return CL.Breakdown.withHitData(data, function() {
			return CL.callInFrame(eventID, [_info.User, target], self, original, [_info], function( _frame ) {
				if (target != null && !::MSU.isNull(target))
					_frame.TargetID = target.getID();
			});
		});
	}}.onScheduledTargetHit;

	q.onShieldHit = @(__original) { function onShieldHit( _info )
	{
		local CL = ::CompactLog;
		if (!CL.isActive())
			return __original(_info);

		local eventID = null;
		if (CL.getCurrentFrame() != null)
			eventID = CL.getCurrentEventID();
		else if ("User" in _info && !::MSU.isNull(_info.User) && _info.User.getID() in CL.LastEventByUser)
			eventID = CL.LastEventByUser[_info.User.getID()];
		if (eventID == null)
			return __original(_info);

		local shield = "Shield" in _info ? _info.Shield : null;
		local conditionBefore = shield != null ? shield.getCondition() : 0;
		local self = this;
		local run = function()
		{
			local r = CL.callCapturing(self, __original, [_info]);
			CL.sendShieldHit(_info, shield, conditionBefore, r.Lines, eventID);
			return r.Result;
		};

		if (CL.getCurrentFrame() != null)
			return run();
		local target = "TargetEntity" in _info ? _info.TargetEntity : null;
		return CL.callInFrame(eventID, [_info.User, target], this, run, [], function( _frame ) {
			if (target != null && !::MSU.isNull(target))
				_frame.TargetID = target.getID();
		});
	}}.onShieldHit;
});
