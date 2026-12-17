// The summary of a line's morale checks, shown while they are folded: "3 allies failed, 2 enemies succeeded".
// Hovering it lists who, with the chance, the roll and the change of each. It is sent again with every check of the
// event, and the UI replaces the one before it (event_log.js, CL_setMoraleSummary).

local CL = ::CompactLog;
local T = CL.Text;

CL.MoraleSummaries <- {};		// event ID -> { RecordID, Checks = [{ Entity ID, Name, Side, Outcome, Text }] }
CL.MoraleSummariesOrder <- [];
CL.MaxMoraleDetails <- 20;		// longer lists would not fit on the screen

// In the order they are named. "gained": morale rose. "unchanged": it could have risen, but did not.
CL.MoraleOutcomes <- [
	{ ID = "failed", Text = "failed", Color = T.Negative },
	{ ID = "succeeded", Text = "succeeded", Color = T.Positive },
	{ ID = "gained", Text = "gained morale", Color = T.Positive },
	{ ID = "unchanged", Text = "unchanged", Color = T.Muted }
];

CL.getMoraleOutcome <- function( _change, _isGood )
{
	if (_change > 0)
		return _isGood ? "gained" : "unchanged";
	return _isGood ? "succeeded" : "failed";
}

// _text: the details of this check, e.g. "62%, rolled 71: Steady to Wavering"
CL.addMoraleCheck <- function( _eventID, _entity, _outcome, _text, _singleText = null )
{
	if (!(_eventID in CL.MoraleSummaries))
	{
		CL.MoraleSummaries[_eventID] <- { RecordID = CL.addRecord("Morale checks", []), Checks = [] };
		CL.MoraleSummariesOrder.push(_eventID);
		if (CL.MoraleSummariesOrder.len() > 100)
			delete CL.MoraleSummaries[CL.MoraleSummariesOrder.remove(0)];
	}
	local summary = CL.MoraleSummaries[_eventID];
	summary.Checks.push({ EntityID = _entity.getID(), Name = _entity.getName(), Side = CL.sideOf(_entity), Outcome = _outcome, Text = _text });

	local parts = [], lines = [];
	foreach (outcome in CL.MoraleOutcomes)
	{
		foreach (side in ["ally", "enemy"])
		{
			local checks = summary.Checks.filter(@(_, c) c.Outcome == outcome.ID && c.Side == side);
			if (checks.len() == 0)
				continue;

			// Someone can be checked more than once in one event: count the people
			local ids = [];
			foreach (c in checks)
			{
				if (ids.find(c.EntityID) == null)
					ids.push(c.EntityID);
			}
			local who = ids.len() + " " + (side == "ally" ? (ids.len() == 1 ? "ally" : "allies") : (ids.len() == 1 ? "enemy" : "enemies"));
			parts.push(T.color(T.recordLink(who + " " + outcome.Text, summary.RecordID), outcome.Color));
			lines.push({ Icon = "ui/icons/morale.png", Text = "[b]" + T.color(who + " " + outcome.Text, outcome.Color) + "[/b]" });
			foreach (c in checks)
				lines.push({ Icon = null, Text = c.Name + ": " + c.Text });
		}
	}
	if (lines.len() > CL.MaxMoraleDetails)
	{
		local rest = lines.len() - CL.MaxMoraleDetails;
		lines = lines.slice(0, CL.MaxMoraleDetails);
		lines.push({ Icon = null, Text = "... and " + rest + " more lines: open the checks to see them all" });
	}
	if (summary.RecordID in CL.Records)
		CL.Records[summary.RecordID].Lines = lines;

	local text = parts[0];
	for (local i = 1; i < parts.len(); i++)
		text += ", " + parts[i];
	CL.send(_eventID, text, "morale-summary", CL.sideOf(_entity), "morale");

	// Compact collapsed badge for the Abilities table: counts failed / gained checks behind a hoverable morale icon
	local failedCount = 0;
	local gainedCount = 0;
	foreach (c in summary.Checks)
	{
		if (c.Outcome == "failed")
			failedCount++;
		else if (c.Outcome == "gained")
			gainedCount++;
	}
	local badgeParts = [];
	if (failedCount > 0)
		badgeParts.push(T.color(T.recordLink("-" + failedCount, summary.RecordID), T.Negative));
	if (gainedCount > 0)
		badgeParts.push(T.color(T.recordLink("+" + gainedCount, summary.RecordID), T.Positive));
	if (badgeParts.len() == 0)
		badgeParts.push(T.color(T.recordLink(summary.Checks.len() + "", summary.RecordID), T.Muted));
	local compactText = T.recordIcon("ui/icons/morale.png", summary.RecordID) + badgeParts.reduce(@(a, b) a + "/" + b);
	local expandedText = summary.Checks.len() == 1 && _singleText != null ? _singleText : (T.icon("ui/icons/morale.png") + text);
	local singleEntity = summary.Checks.len() == 1 ? _entity : null;
	if (singleEntity != null)
		compactText = expandedText;
	CL.markReported(_eventID, _entity.getID() + "~morale");	// see CL.sendEffectChanges
	CL.Table.onMorale(_eventID, compactText, expandedText, singleEntity);
}
