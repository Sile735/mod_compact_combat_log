// Damage and morale. Both also happen outside attacks (bleeding, burning, an ally dying at the end of a turn):
// their fragments then go to an "ambient" line that groups everything of the same game frame.
::CompactLog.HooksMod.hook("scripts/entity/tactical/actor", function(q) {
	// Enemies that override onDamageReceived (sand golem, kraken, ...) call this base version, and Modular Vanilla
	// redirects the lindwurm tail to it. DamageDepth keeps a nested call for the same entity from logging twice.
	q.onDamageReceived = @(__original) { function onDamageReceived( _attacker, _skill, _hitInfo )
	{
		local CL = ::CompactLog;
		if (!CL.isActive() || CL.DamageDepth.find(this.getID()) != null || !this.isAlive() || !this.isPlacedOnMap())
			return __original(_attacker, _skill, _hitInfo);

		local eventID = CL.getCurrentEventID();
		local before = CL.getDamageSnapshot(this, _hitInfo, _attacker);
		// Damage outside of an attack (bleeding, burning, ...) has no breakdown data yet
		local data = !CL.getSetting("ShowBreakdown") ? null : CL.Breakdown.HitData != null ? CL.Breakdown.HitData : CL.Breakdown.newAttackData();
		CL.DamageDepth.push(this.getID());
		CL.beginBuffer();
		local r, error = null;
		try
		{
			local self = this;
			local original = __original;
			r = CL.Breakdown.withHitData(data, @() CL.callCapturing(self, original, [_attacker, _skill, _hitInfo]));
		}
		catch (e)
		{
			error = e;
		}
		CL.DamageDepth.pop();
		local held = CL.endBuffer();

		if (error == null)
			CL.sendDamage(this, _attacker, _skill, _hitInfo, before, r.Lines, eventID, data);
		CL.flushBuffer(held);	// morale checks and kills that happened inside, after the damage itself
		if (error != null)
			throw error;
		return r.Result;
	}}.onDamageReceived;

	q.MV_getFatalityType = @(__original) { function MV_getFatalityType( _skill, _hitInfo )
	{
		local ret = __original(_skill, _hitInfo);
		::CompactLog.LastFatality[this.getID()] <- ret;
		return ret;
	}}.MV_getFatalityType;

	q.checkMorale = @(__original) { function checkMorale( _change, _difficulty, _type = ::Const.MoraleCheckType.Default, _showIconBeforeMoraleIcon = "", _noNewLine = false )
	{
		local CL = ::CompactLog;
		if (!CL.isActive() || !this.isAlive() || this.isDying())
			return __original(_change, _difficulty, _type, _showIconBeforeMoraleIcon, _noNewLine);

		local eventID = CL.getCurrentEventID();
		local info = CL.beginMoraleCheck(this, _change, _difficulty, _type);
		if (info == null)	// failed (logged): just run the check
			return __original(_change, _difficulty, _type, _showIconBeforeMoraleIcon, _noNewLine);
		local r, error = null;
		try
		{
			r = CL.callCapturing(this, __original, [_change, _difficulty, _type, _showIconBeforeMoraleIcon, _noNewLine]);
		}
		catch (e)
		{
			error = e;
		}
		CL.endMoraleCheck();
		if (error != null)
			throw error;

		CL.sendMorale(this, info, r.Result, r.Lines, eventID);
		return r.Result;
	}}.checkMorale;

	// "X discovered!": gathered into one line per wave of sightings (see addDiscovery)
	q.onDiscovered = @(__original) { function onDiscovered()
	{
		local CL = ::CompactLog;
		if (!CL.isActive())
			return __original();

		local r = CL.callCapturing(this, __original, []);
		foreach (line in r.Lines)
		{
			if (line.find(" discovered!") != null)
				CL.addDiscovery(this);
			else
				CL.passLine(line);
		}
		return r.Result;
	}}.onDiscovered;
});

// What caused a morale check, so its details can name the parts of its difficulty (morale_breakdown.nut). Subclasses
// override the death and fleeing reactions (assassins, nomads, ...), so those are hooked in every class.
::CompactLog.HooksMod.hook("scripts/entity/tactical/actor", function(q) {
	q.MV_checkMoraleOnDamageReceived = @(__original) { function MV_checkMoraleOnDamageReceived( _skill, _attacker, _hitInfo )
	{
		::CompactLog.pushMoraleCause({ Kind = "hit", EntityID = this.getID(), Attacker = _attacker });
		try
		{
			__original(_skill, _attacker, _hitInfo);
		}
		catch (e)
		{
			::CompactLog.popMoraleCause();
			throw e;
		}
		::CompactLog.popMoraleCause();
	}}.MV_checkMoraleOnDamageReceived;
});

::CompactLog.HooksMod.hookTree("scripts/entity/tactical/actor", function(q) {
	// A morale check that is about to change the morale state: its details are worked out now, while the state is
	// still the one the check started from (CL.fillMoraleBreakdown). The player overrides this function.
	q.setMoraleState = @(__original) { function setMoraleState( _m )
	{
		local CL = ::CompactLog;
		if (CL.MoraleChecks.len() != 0)
		{
			local info = CL.MoraleChecks.top();
			if (info.WantBreakdown && info.EntityID == this.getID())
				CL.fillMoraleBreakdown(this, info);
		}
		return __original(_m);
	}}.setMoraleState;

	q.onOtherActorDeath = @(__original) { function onOtherActorDeath( _killer, _victim, _skill )
	{
		::CompactLog.pushMoraleCause({ Kind = "death", EntityID = this.getID(), Killer = _killer, Victim = _victim });
		local ret;
		try
		{
			ret = __original(_killer, _victim, _skill);
		}
		catch (e)
		{
			::CompactLog.popMoraleCause();
			throw e;
		}
		::CompactLog.popMoraleCause();
		return ret;
	}}.onOtherActorDeath;

	q.onOtherActorFleeing = @(__original) { function onOtherActorFleeing( _actor )
	{
		::CompactLog.pushMoraleCause({ Kind = "fleeing", EntityID = this.getID(), Actor = _actor });
		local ret;
		try
		{
			ret = __original(_actor);
		}
		catch (e)
		{
			::CompactLog.popMoraleCause();
			throw e;
		}
		::CompactLog.popMoraleCause();
		return ret;
	}}.onOtherActorFleeing;
});
