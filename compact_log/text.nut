// Text building blocks for the compact lines: colors, icons, and hoverable links (MSU nested tooltips).
// Link syntax "[text|TooltipID]" is turned into a hoverable link by MSU's parseString. TooltipIDs used here:
//   Event+<record>                      this mod's details of one fragment (tooltips.nut)
//   Entity+<entity id>                  MSU: the entity's tactical tooltip, with an arrow to it on the battlefield
//   Skill+<file>,entityId:<entity id>   MSU: the live skill or effect of that entity (or a generic one if it is gone)

local CL = ::CompactLog;

// The links are written here the way MSU's parseString writes them (Nested Tooltips' tooltips_mod_addon.nut), without
// its regular expression and its byte by byte format(): a line of an attack has a dozen links, and they add up.
// The tags, mod ID and tooltip ID are written as three digits per byte; the JS side reads them back.
local ByteCodes = [];
for (local i = 0; i < 256; i++)
	ByteCodes.push(format("%03d", i));

local function encode( _string )
{
	local ret = "";
	foreach (b in _string)
		ret += ByteCodes[b < 0 ? b + 256 : b];
	return ret;
}

local TooltipTag = encode("tooltip");
local ImageTag = encode("imgtooltip");
local ModOfKey = {};		// "Event" -> the mod whose tooltip it is (this mod's, or MSU's for Entity and Skill)
local EncodedIDs = {};		// tooltip ID -> its encoded "<mod>.<id>"; record IDs are new each time, so it is emptied now and then

local function getEncodedID( _tooltipID )
{
	if (_tooltipID in EncodedIDs)
		return EncodedIDs[_tooltipID];
	local key = split(_tooltipID, "+")[0];
	if (!(key in ModOfKey))
	{
		local myModID = CL.Mod.Tooltips.getMod().getID();
		local system = ::MSU.System.Tooltips;
		ModOfKey[key] <- !system.hasKey(myModID, _tooltipID) && system.hasKey(::MSU.ID, _tooltipID) ? ::MSU.ID : myModID;
	}
	if (EncodedIDs.len() > 2000)
		EncodedIDs.clear();
	local ret = encode(ModOfKey[key] + "." + _tooltipID);
	EncodedIDs[_tooltipID] <- ret;
	return ret;
}

// "[text|tooltipID]" as MSU's parseString would turn it into a link. Text with a "$" goes through MSU itself: there
// it may name a field of the tooltip's object.
local function makeLink( _text, _tooltipID )
{
	if (_text.find("$") != null || _text == "" || _tooltipID == "")
		return CL.Mod.Tooltips.parseString("[" + _text + "|" + _tooltipID + "]");
	local tag = TooltipTag;
	if (_text.find("Img/") == 0)
	{
		_text = _text.slice(4);
		tag = ImageTag;
	}
	return "[" + tag + "=" + getEncodedID(_tooltipID) + "]" + _text + "[/" + tag + "]";
}

// The key of each skill script for MSU's nested tooltips (see skillKey), worked out once per script
local SkillKeys = {};

CL.Text <- {
	// The log has a parchment background, so these are darker than the usual tooltip colors
	Positive = "#135213",
	Negative = "#8f1e1e",
	Muted = "#6e5e44",
	Friendly = "#1e468f",
	Dead = "#b01010",		// "DEAD" after a killing blow
	StruckDown = "#9a6a00",	// "Struck down": out of the fight but alive
	MoraleColors = [
		"#8f1e1e",	// Fleeing
		"#a5420b",	// Breaking
		"#9a6a00",	// Wavering
		"#3d3d3d",	// Steady
		"#135213",	// Confident
		"#3d3d3d"	// Unbreakable (Ignore)
	],

	// The die in front of every roll (attack, reroll, morale check). The game has no dice icon, so the mod brings one.
	Dice = "ui/mods/mod_compact_combat_log/dice.png",

	function color( _text, _color )
	{
		return "[color=" + _color + "]" + _text + "[/color]";
	}

	// _path is relative to gfx/, e.g. "ui/icons/health.png"
	function icon( _path )
	{
		return "[img]gfx/" + _path + "[/img]";
	}

	// Link text can't contain the characters of the link syntax itself
	function isSafe( _text )
	{
		return _text.find("[") == null && _text.find("]") == null && _text.find("|") == null;
	}

	function link( _text, _tooltipID )
	{
		if (!this.isSafe(_text))
			return _text;
		if (!this.isSafe(_tooltipID))
			return CL.Mod.Tooltips.parseString("[" + _text + "|" + _tooltipID + "]");
		return makeLink(_text, _tooltipID);
	}

	function iconLink( _path, _tooltipID )
	{
		if (!this.isSafe(_path) || !this.isSafe(_tooltipID))
			return CL.Mod.Tooltips.parseString("[Img/gfx/" + _path + "|" + _tooltipID + "]");
		return makeLink("Img/gfx/" + _path, _tooltipID);
	}

	function recordLink( _text, _recordID )
	{
		return this.link(_text, "Event+" + _recordID);
	}

	function recordIcon( _path, _recordID )
	{
		return this.iconLink(_path, "Event+" + _recordID);
	}

	// Name in the game's own faction color, hoverable for the entity's tooltip
	function entity( _entity )
	{
		local s = ::Const.UI.getColorizedEntityName(_entity);
		local open = s.find("]");
		local close = s.find("[/color]");
		if (open == null || close == null || close < open)
			return s;
		local name = s.slice(open + 1, close);
		return s.slice(0, open + 1) + this.link(name, "Entity+" + _entity.getID()) + s.slice(close);
	}

	// The key that MSU's nested tooltips know a skill script by: the shortest unique end of its path,
	// e.g. "staggered_effect" or "effects/staggered_effect". Null if the skill is not registered.
	function skillKey( _skill )
	{
		local hash = _skill.ClassNameHash;
		if (hash in SkillKeys)
			return SkillKeys[hash];
		local ret = this.findSkillKey(_skill);
		SkillKeys[hash] <- ret;
		return ret;
	}

	function findSkillKey( _skill )
	{
		local path = ::IO.scriptFilenameByHash(_skill.ClassNameHash);
		if (path == null)
			return null;
		local table = ::MSU.NestedTooltips.SkillObjectsByFilename;
		local parts = split(path, "/");
		local key = "";
		for (local i = parts.len() - 1; i >= 0; i--)
		{
			key = key == "" ? parts[i] : parts[i] + "/" + key;
			if (!(key in table))
				continue;
			local value = table[key];
			if ((typeof value == "string" && value == path) || (typeof value != "string" && value.ClassNameHash == _skill.ClassNameHash))
				return key;
		}
		return null;
	}

	function skillTooltipID( _skill, _entity )
	{
		local key = this.skillKey(_skill);
		if (key == null)
			return null;
		return "Skill+" + key + (_entity != null ? ",entityId:" + _entity.getID() : "");
	}

	// Skill name, hoverable for the skill's tooltip
	function skillName( _skill, _entity )
	{
		local id = this.skillTooltipID(_skill, _entity);
		return id == null ? _skill.getName() : this.link(_skill.getName(), id);
	}

	// Icon and name of an effect or injury, both hoverable
	function skill( _skill, _entity )
	{
		local id = this.skillTooltipID(_skill, _entity);
		local iconPath = _skill.getIcon();
		local ret = "";
		if (iconPath != null && iconPath != "")
			ret += id == null ? this.icon(iconPath) : this.iconLink(iconPath, id);
		return ret + (id == null ? _skill.getName() : this.link(_skill.getName(), id));
	}

	// An effect that ended during the event
	function lostSkill( _skill, _entity )
	{
		return this.color("-" + _skill.getName(), this.Muted);
	}

	function moraleState( _state )
	{
		local name = _state >= 0 && _state < ::Const.MoraleStateName.len() ? ::Const.MoraleStateName[_state] : "?";
		local col = _state >= 0 && _state < this.MoraleColors.len() ? this.MoraleColors[_state] : this.Muted;
		return this.color(name, col);
	}

	function keyOf( _table, _value )
	{
		foreach (k, v in _table)
		{
			if (v == _value)
				return k;
		}
		return "" + _value;
	}

	// 0.95 -> "95%"
	function pct( _value )
	{
		return ::Math.round(_value * 100) + "%";
	}
};
