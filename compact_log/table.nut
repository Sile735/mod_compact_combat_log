// Structured data for the Abilities table tab of the combat log.
// Each ability usage becomes a group (UseID) with one or more rows (EventID): single-target attacks and non-attack
// skills have one row; multi-target / multi-hit / stray-shot abilities group their attacks under the same usage so
// User and Ability appear once while each target gets its own row.
// Delayed projectile hits, rerolls, shield breaks, status effects, and morale checks update their row by EventID.

local CL = ::CompactLog;
local T = CL.Text;

CL.Table <- {
	RowTargets = {},		// event ID -> target entity ID
	RowTargetsOrder = [],
	MaxTrackedRows = 300,

	function reset()
	{
		this.RowTargets = {};
		this.RowTargetsOrder = [];
	}

	function trackRow( _eventID, _targetID )
	{
		if (!(_eventID in this.RowTargets))
		{
			this.RowTargetsOrder.push(_eventID);
			while (this.RowTargetsOrder.len() > this.MaxTrackedRows)
				delete this.RowTargets[this.RowTargetsOrder.remove(0)];
		}
		this.RowTargets[_eventID] <- _targetID;
	}

	function isAbilityEvent( _eventID )
	{
		// Ability frames have "e..." IDs; ambient events ("a...") and sightings ("d...") are not ability usages.
		return _eventID != null && _eventID.len() > 0 && _eventID.slice(0, 1) == "e";
	}

	function getEntityPortrait( _entity )
	{
		if (_entity == null || ::MSU.isNull(_entity))
			return null;
		local path = "";
		local offsetX = 0;
		local offsetY = 0;
		try { path = _entity.getImagePath(); } catch (e) {}
		if (path == null || path == "")
			return null;
		try { offsetX = _entity.getImageOffsetX(); } catch (e) {}
		try { offsetY = _entity.getImageOffsetY(); } catch (e) {}
		return {
			Path = path,
			OffsetX = offsetX,
			OffsetY = offsetY
		};
	}

	// Builds compact portrait + hover-tooltip payload for any actor (user, target, or affected character)
	function buildEntityData( _entity )
	{
		if (_entity == null || ::MSU.isNull(_entity))
			return null;
		local portrait = this.getEntityPortrait(_entity);
		local plainName = "";
		try { plainName = _entity.getName(); } catch (e) {}
		local background = "";
		if (::MSU.isKindOf(_entity, "player"))
		{
			try { background = _entity.getBackground().getNameOnly(); } catch (e) {}
		}
		return {
			ID = _entity.getID(),
			PlainName = plainName,
			Background = background,
			Name = T.entity(_entity),
			Tooltip = T.link("X", "Entity+" + _entity.getID()),
			Side = CL.sideOf(_entity),
			PortraitPath = portrait != null ? portrait.Path : "",
			PortraitOffsetX = portrait != null ? portrait.OffsetX : 0,
			PortraitOffsetY = portrait != null ? portrait.OffsetY : 0
		};
	}

	// Builds compact icon + hover-tooltip payload for an ability
	function buildAbilityData( _skill, _user )
	{
		local iconPath = "";
		try { iconPath = _skill.getIcon(); } catch (e) {}
		local tooltipID = T.skillTooltipID(_skill, _user);
		local iconBB = "";
		if (iconPath != null && iconPath != "")
			iconBB = tooltipID == null ? T.icon(iconPath) : T.iconLink(iconPath, tooltipID);
		local weapon = "";
		try
		{
			local item = _skill.getItem();
			if (item != null && !::MSU.isNull(item))
				weapon = item.getName();
		}
		catch (e) {}
		return {
			Weapon = weapon,
			PlainName = _skill.getName(),
			Icon = iconBB,
			Name = T.skillName(_skill, _user)
		};
	}

	function makeConsequence( _text, _entity = null )
	{
		return {
			Text = _text,
			Entity = _entity != null ? this.buildEntityData(_entity) : null
		};
	}

	// Called from CL.sendAttack: adds a row for one attack (grouped under _frame.UseID)
	function onAttack( _skill, _attackInfo, _frame, _chanceRecordID )
	{
		local user = _attackInfo.User;
		local target = _attackInfo.Target;
		local usesChance = _skill.isUsingHitchance();
		local isHit = _attackInfo.Roll <= _attackInfo.ChanceToHit;

		this.trackRow(_frame.ID, target.getID());

		local chancePct = usesChance
			? T.recordLink(_attackInfo.ChanceToHit + "%", _chanceRecordID)
			: T.recordLink("Always", _chanceRecordID);
		local chanceRoll = (usesChance && CL.getSetting("ShowRolls"))
			? T.recordIcon(T.Dice, _chanceRecordID) + _attackInfo.Roll
			: "";

		local useID = "UseID" in _frame && _frame.UseID != null ? _frame.UseID : _frame.ID;

		CL.sendUI("CL_tableAddRow", {
			EventID = _frame.ID + "",
			UseID = useID + "",
			Side = CL.sideOf(user),
			Cat = isHit ? "hit" : "miss",
			User = this.buildEntityData(user),
			Ability = this.buildAbilityData(_skill, user),
			Target = this.buildEntityData(target),
			IsAstray = _attackInfo.IsAstray == true,
			Round = CL.getRound(),
			Chance = usesChance ? _attackInfo.ChanceToHit : null,
			Roll = usesChance && CL.getSetting("ShowRolls") ? _attackInfo.Roll : null,
			ChancePct = chancePct,
			ChanceRoll = chanceRoll,
			HitState = isHit ? "hit" : "miss"
		});
	}

	// Called from CL.sendReroll: updates Hit/Miss coloring and shows the reroll in Consequences
	function onReroll( _frame, _recordID )
	{
		local info = _frame.AttackInfo;
		local isHit = info.Roll <= info.ChanceToHit;
		local note = T.recordLink("Rerolled", _recordID) + " " + T.icon(T.Dice) + T.color(info.Roll + "", isHit ? T.Positive : T.Negative);
		local target = "Target" in info ? info.Target : null;

		CL.sendUI("CL_tableUpdateRow", {
			EventID = _frame.ID + "",
			Cat = isHit ? "hit" : "miss",
			HitState = isHit ? "hit" : "miss",
			Roll = CL.getSetting("ShowRolls") ? info.Roll : null,
			Consequence = this.makeConsequence(note, target),
			ConsequenceKind = "reroll"
		});
	}

	// Called from CL.sendUse: adds a row for a non-attack skill (Shieldwall, Rally, Split Shield, Knock Back, ...)
	function onUse( _skill, _user, _target, _before, _statsRecordID, _statsParts, _frame )
	{
		local targetID = null;
		local targetData = null;
		local isSelf = false;
		if (_target != null && CL.isVisible(_target))
		{
			targetID = _target.getID();
			targetData = this.buildEntityData(_target);
		}
		else if (!_skill.isTargeted())
		{
			isSelf = true;
		}

		this.trackRow(_frame.ID, targetID);

		local userData = this.buildEntityData(_user);
		local consequences = [];
		if (_statsParts != null && _statsParts.len() != 0 && _statsRecordID != null)
		{
			local stats = "";
			foreach (i, part in _statsParts)
				stats += (i == 0 ? "" : " ") + (i == 0 ? T.recordIcon(part[0], _statsRecordID) : T.icon(part[0])) + part[1];
			consequences.push({ Text = stats, Entity = userData });
		}
		// Fatigue recovery (e.g. Recover)
		local fatDiff = _before.Fatigue - _user.getFatigue();
		if (fatDiff > 0)
			consequences.push({ Text = T.icon("ui/icons/fatigue.png") + T.color("-" + fatDiff, T.Positive) + T.color("(" + _user.getFatigue() + ")", T.Muted), Entity = userData });

		local payload = {
			EventID = _frame.ID + "",
			UseID = _frame.ID + "",
			Side = CL.sideOf(_user),
			Cat = "skill",
			User = userData,
			Ability = this.buildAbilityData(_skill, _user),
			Target = targetData,
			IsSelf = isSelf,
			Round = CL.getRound(),
			ChancePct = "",
			ChanceRoll = "",
			HitState = "skill"
		};
		if (consequences.len() != 0)
			payload.InitialConsequences <- consequences;

		CL.sendUI("CL_tableAddRow", payload);
	}

	// Called from CL.sendDamage: adds damage numbers and combat consequences (destroyed armor, injuries, kill)
	function onDamage( _eventID, _entity, _hitInfo, _before, _hpDamage, _armorDamage, _hpAfter, _armorAfter, _isHead, _isArmorDestroyed, _newInjuries, _isDead, _isStruckDown, _deathIcon, _deathWord, _recordID, _deathText = "", _attacker = null, _skill = null )
	{
		// The numbers themselves, for the battle report
		local hit = {
			Entity = this.buildEntityData(_entity),
			HP = ::Math.min(_hpDamage, _before.HP),
			HPText = _hpDamage > 0 ? T.recordLink("-" + _hpDamage, _recordID) : "",
			HPLeft = _hpAfter,
			HPMax = _before.HPMax,
			Armor = _armorDamage,
			ArmorText = _armorDamage > 0 ? T.recordLink("-" + _armorDamage, _recordID) : "",
			ArmorLeft = _armorAfter,
			ArmorMax = _before.ArmorMax,
			IsHead = _isHead,
			IsDead = _isDead,
			IsStruckDown = _isStruckDown,
			ResultText = T.recordLink(_isDead ? (_isStruckDown ? "Struck down" : "Killed") : _isHead ? "Headshot" : "Hit", _recordID),
			DeathText = _isDead ? _deathText : "",
			Attacker = _attacker != null && !::MSU.isNull(_attacker) ? this.buildEntityData(_attacker) : null,
			Source = _skill != null && !::MSU.isNull(_skill) ? this.buildAbilityData(_skill, null) : null,
			Round = CL.getRound()
		};
		if (!this.isAbilityEvent(_eventID))
		{
			// Bleeding, fire and the like: no one's skill, so only the report lists it
			hit.Injuries <- [];
			foreach (s in _newInjuries)
				hit.Injuries.push({ Text = T.skill(s, _entity), Entity = hit.Entity });
			CL.sendUI("CL_historyDamage", { EventID = _eventID + "", Hit = hit });
			return;
		}

		local isDifferentTarget = (_eventID in this.RowTargets) && this.RowTargets[_eventID] != null && this.RowTargets[_eventID] != _entity.getID();
		local hasNoTarget = !(_eventID in this.RowTargets) || this.RowTargets[_eventID] == null;
		local entityData = this.buildEntityData(_entity);

		local partIcon = _isHead ? "ui/icons/armor_head.png" : "ui/icons/armor_body.png";
		local dmgParts = [T.recordIcon(partIcon, _recordID)];
		if (_armorDamage > 0)
			dmgParts.push(T.recordIcon("ui/icons/armor_damage.png", _recordID) + T.recordLink("-" + _armorDamage, _recordID));
		if (_hpDamage > 0)
			dmgParts.push(T.recordIcon("ui/icons/health.png", _recordID) + T.recordLink("-" + _hpDamage, _recordID));
		if (_armorDamage <= 0 && _hpDamage <= 0)
			dmgParts.push(T.color(T.recordLink("0", _recordID), T.Muted));

		local consequences = [];
		if (_isArmorDestroyed && _before.Item != null)
		{
			local pieceWord = _isHead ? "Helmet broken" : "Armor broken";
			consequences.push({ Text = T.recordIcon("ui/items/" + _before.Item.getIcon(), _recordID) + T.color(T.recordLink(pieceWord, _recordID), T.Negative), Entity = entityData });
		}
		foreach (s in _newInjuries)
			consequences.push({ Text = T.skill(s, _entity), Entity = entityData });

		local payload = {
			EventID = _eventID + "",
			DamageParts = dmgParts,
			Hit = hit
		};
		if (_isDead)
			payload.Death <- T.recordIcon(_deathIcon, _recordID) + _deathWord;
		if (isDifferentTarget)
			payload.DamageEntity <- entityData;
		if (hasNoTarget || isDifferentTarget)
			payload.AddTarget <- entityData;
		if (consequences.len() != 0)
			payload.Consequences <- consequences;

		CL.sendUI("CL_tableUpdateRow", payload);
	}

	// Called from CL.sendShieldHit (missed attack striking a shield) or checkShieldChanges (e.g. Split Shield)
	function onShieldHit( _eventID, _shieldName, _damage, _after, _isDestroyed, _recordID, _isFromAttack, _entity = null )
	{
		if (!this.isAbilityEvent(_eventID))
			return;

		local text = T.recordIcon("ui/icons/shield_damage.png", _recordID);
		if (_isDestroyed)
			text += T.color(T.recordLink("Shield broken", _recordID), T.Negative);
		else
			text += T.recordLink("Shield -" + _damage, _recordID) + T.color("(" + ::Math.floor(_after) + ")", T.Muted);

		local payload = {
			EventID = _eventID + "",
			Consequence = this.makeConsequence(text, _entity),
			ConsequenceKind = "shield"
		};
		if (_isFromAttack)
			payload.HitState <- "shield";

		CL.sendUI("CL_tableUpdateRow", payload);
	}

	// Detects shield damage or destruction that happened outside onShieldHit (such as Split Shield)
	function checkShieldChanges( _frame, _eventID = null )
	{
		local eventID = _eventID != null ? _eventID : _frame.ID;
		if (!this.isAbilityEvent(eventID))
			return;

		foreach (id, snap in _frame.Snapshots)
		{
			// Skip the user's own shield so swapping weapons / bagging a shield is never mistaken for breaking it
			if (id == _frame.UserID || snap.ShieldName == null)
				continue;

			local entity = snap.Entity;
			if (entity == null || !entity.isAlive() || entity.isDying())
				continue;
			if (!entity.isPlayerControlled() && entity.isHiddenToPlayer())
				continue;

			local shield = snap.Shield;
			local isDestroyed = ::MSU.isNull(shield) || shield.getCondition() <= 0;
			local after = isDestroyed ? 0 : shield.getCondition();
			local damage = ::Math.floor(snap.ShieldCond - after);
			if (!isDestroyed && damage <= 0)
				continue;

			if (!CL.markReportedOnce(_frame, eventID, id + "#shield"))
				continue;

			local record = CL.addRecord(snap.ShieldName, [
				{ Icon = "ui/icons/shield_damage.png", Text = "Condition: " + ::Math.floor(snap.ShieldCond) + " to " + ::Math.floor(after) + " of " + ::Math.floor(snap.ShieldMax) + " (-" + damage + ")" }
			]);
			this.onShieldHit(eventID, snap.ShieldName, damage, after, isDestroyed, record, false, entity);
		}
	}

	function onEffectChanges( _eventID, _entity, _parts )
	{
		if (!this.isAbilityEvent(_eventID) || _parts == null || _parts.len() == 0)
			return;

		local entityData = this.buildEntityData(_entity);
		local items = [];
		foreach (p in _parts)
			items.push({ Text = p, Entity = entityData });

		CL.sendUI("CL_tableUpdateRow", {
			EventID = _eventID + "",
			Consequences = items,
			ConsequenceKind = "effects"
		});
	}

	// Sends both a compact collapsed badge and the full expanded text for morale checks linked to an ability.
	// A single check (_singleEntity) is short enough to show as it is: the UI does not fold it.
	function onMorale( _eventID, _compactText, _expandedText, _singleEntity = null )
	{
		if (!this.isAbilityEvent(_eventID))
			return;

		local payload = {
			EventID = _eventID + "",
			MoraleCompact = _compactText,
			MoraleFull = _expandedText,
			CollapseMorale = CL.getSetting("CollapseMorale")
		};
		if (_singleEntity != null)
			payload.MoraleEntity <- this.buildEntityData(_singleEntity);

		CL.sendUI("CL_tableUpdateRow", payload);
	}

	// Only compact heals are forwarded from unreplaced lines; third-party mod log lines (e.g. mod_learning_weapons)
	// stay in the text-stream Log tab and are excluded from the Abilities table.
	function onHeal( _eventID, _line )
	{
		if (!this.isAbilityEvent(_eventID) || _line == null || _line == "")
			return;

		CL.sendUI("CL_tableUpdateRow", {
			EventID = _eventID + "",
			Consequence = { Text = _line, Entity = null },
			ConsequenceKind = "heal"
		});
	}
};

// Safety wrapper: an error in table tracking must never break the fight
local function guardTable( _name )
{
	local original = CL.Table[_name];
	CL.Table[_name] = function( ... )
	{
		local args = [this];
		args.extend(vargv);
		try
		{
			return original.acall(args);
		}
		catch (error)
		{
			::logError("Compact Combat Log: Table." + _name + " failed: " + error);
			return null;
		}
	};
}

foreach (name in ["onAttack", "onReroll", "onUse", "onDamage", "onShieldHit", "checkShieldChanges", "onEffectChanges", "onMorale", "onHeal"])
	guardTable(name);
