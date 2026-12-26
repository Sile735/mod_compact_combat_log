// Every combat log line goes through these three functions. While a hooked function of this mod runs, its lines are
// captured instead of shown (see core.nut); the hook decides which of them its compact fragment replaces.
// Lines outside of that are shortened where possible (heals, ...), and the blank lines between entries are dropped.
::CompactLog.HooksMod.hook("scripts/ui/screens/tactical/modules/topbar/tactical_screen_topbar_event_log", function(q) {
	q.log = @(__original) { function log( _text )
	{
		if (::CompactLog.IsNormalLog)
			__original(_text);
		if (::CompactLog.isCapturing())
			return ::CompactLog.captureLine(_text);
		if (!::CompactLog.isActive())
			return ::CompactLog.IsNormalLog ? null : __original(_text);
		local text = ::CompactLog.rewriteLine(_text);
		if (text != null)
			::CompactLog.writeRaw(text);	// without the blank line that log() puts in front
	}}.log;

	q.logEx = @(__original) { function logEx( _text )
	{
		if (::CompactLog.IsNormalLog)
			__original(_text);
		if (::CompactLog.isCapturing())
			return ::CompactLog.captureLine(_text);
		if (!::CompactLog.isActive())
			return ::CompactLog.IsNormalLog ? null : __original(_text);
		local text = ::CompactLog.rewriteLine(_text);
		if (text == null)
			return;
		if (::CompactLog.IsNormalLog)
			return ::CompactLog.writeRaw(text);
		::CompactLog.Discovery = null;
		__original(text);
	}}.logEx;

	q.log_newline = @(__original) { function log_newline()
	{
		if (::CompactLog.IsNormalLog || !::CompactLog.isActive())
			__original();
	}}.log_newline;

	// The search box of the log tells when it has the keyboard, so typing in it does not trigger hotkeys
	q.CL_setSearchFocus <- function( _value )
	{
		::CompactLog.IsSearchFocused = _value == true;
	}

	// The Abilities table is drawn only when opened (event_log.js): with the pictures the characters have by then
	q.CL_getPortraits <- function( ... )
	{
		return ::CompactLog.Report.getPortraits();
	}
});
