// While you type in the combat log's search box, the keys go to the box only: not to hotkeys like
// ending the turn or waiting. Escape and Enter are handled by the box itself (they leave it).
::CompactLog.IsSearchFocused <- false;

::CompactLog.HooksMod.hook("scripts/states/tactical_state", function(q) {
	q.onKeyInput = @(__original) { function onKeyInput( _key )
	{
		if (::CompactLog.IsSearchFocused)
			return true;
		return __original(_key);
	}}.onKeyInput;

	// Never carry the typing state into the next battle
	q.onInit = @(__original) { function onInit()
	{
		::CompactLog.IsSearchFocused = false;
		::CompactLog.Breakdown.MoraleUpdates = {};	// kept morale recordings (morale_breakdown.nut) are per battle
		::CompactLog.MoraleSummaries = {};
		::CompactLog.MoraleSummariesOrder = [];
		::CompactLog.Table.reset();
		return __original();
	}}.onInit;

	q.onFinish = @(__original) { function onFinish()
	{
		::CompactLog.IsSearchFocused = false;
		return __original();
	}}.onFinish;
});
