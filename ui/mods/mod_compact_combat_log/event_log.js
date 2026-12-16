// Compact Combat Log: one log line per event. Squirrel sends the parts of an event ("fragments") with the event's
// ID as they happen (CompactLog.send); each fragment is appended to that event's line. A line that has already
// scrolled out of the log is started again.
// Every line has a category (hit, miss, skill, morale, other) and a side (ally, enemy). A small tool strip at the
// bottom right of the log turns them on and off, and opens a search box.

var CompactLog = {
	ModID: "mod_compact_combat_log",
	MaxTrackedLines: 200,
	StorageKey: "mod_compact_combat_log.hidden",
	Filters: [
		{ id: "hit", icon: "ui/icons/regular_damage.png" },
		{ id: "miss", icon: "ui/icons/melee_defense.png" },
		{ id: "skill", icon: "ui/icons/skills.png" },
		{ id: "morale", icon: "ui/icons/morale.png" },
		{ id: "other", icon: "ui/icons/papers.png" },
		{ id: "ally", icon: "ui/icons/asset_brothers.png", group: "side" },
		{ id: "enemy", icon: "ui/icons/icon_contract_swords.png", group: "side" }
	],
	// Category of a line whose first fragments do not name one
	CategoryOfKind: { head: "other", roll: "other", damage: "hit", kill: "hit", shield: "miss", morale: "morale", "morale-summary": "morale", stats: "skill", effects: "other", extra: "other", discovery: "other" },

	loadHidden: function ()
	{
		try
		{
			var stored = window.localStorage.getItem(this.StorageKey);
			return stored ? JSON.parse(stored) : {};
		}
		catch (e)
		{
			return {};
		}
	},

	saveHidden: function (_hidden)
	{
		try
		{
			window.localStorage.setItem(this.StorageKey, JSON.stringify(_hidden));
		}
		catch (e) {}
	}
};

// ---------------------------------------------------------------- tool strip: search toggle, search box, filter buttons

CompactLog.createDIV = TacticalScreenTopbarEventLogModule.prototype.createDIV;
TacticalScreenTopbarEventLogModule.prototype.createDIV = function (_parentDiv)
{
	CompactLog.createDIV.call(this, _parentDiv);
	this.mCLSearch = "";
	this.CL_createToolStrip();
};

TacticalScreenTopbarEventLogModule.prototype.CL_createToolStrip = function ()
{
	var self = this;
	var strip = $('<div class="cl-tool-strip"></div>');
	var row = $('<div class="cl-tool-row"></div>');	// the buttons share the strip's whole width
	strip.append(row);
	// Inside the list frame, next to its scrolling content (so it does not scroll away): it sits on the bottom edge
	// of the list and moves with it when the log is made bigger or smaller
	this.mEventsListContainer.append(strip);
	this.mEventsListScrollContainer.addClass("cl-has-tool-strip");
	this.mCLToolStrip = strip;

	// Search: a magnifier at the left; the box opens next to it
	var search = $('<input type="text" class="cl-search-input" placeholder="Search..."/>');
	var searchButton = $('<div class="cl-tool-button cl-search-button"><div class="cl-magnifier"></div></div>');
	var searchCell = $('<div class="cl-search-cell"></div>');	// a table cell: the box fills it
	searchCell.append(search);
	row.append(searchButton);
	row.append(searchCell);
	searchButton.click(function ()
	{
		self.CL_openSearch(!strip.hasClass("is-searching"));
	});
	searchButton.bindTooltip({ contentType: 'msu-generic', modId: CompactLog.ModID, elementId: "Filter.search" });
	search.on("input", function ()
	{
		self.CL_setSearch(search.val());
	});
	search.on("keydown", function (_event)
	{
		if (_event.which === 27)	// Escape: clear and close
		{
			self.CL_openSearch(false);
		}
		else if (_event.which === 13)	// Enter: keep the search, give the keyboard back to the game
		{
			search.blur();
		}
		_event.stopPropagation();
	});
	search.on("focus", function () { self.CL_setSearchFocus(true); });
	search.on("blur", function () { self.CL_setSearchFocus(false); });
	this.mCLSearchInput = search;

	row.append($('<div class="cl-tool-separator"></div>'));

	// Filters: lit = these lines are shown; click to hide them, click again to show them.
	// Right click: show only this one (of its group); right click it again: show all again.
	var hidden = CompactLog.loadHidden();
	CompactLog.Filters.forEach(function (_filter)
	{
		if (_filter.group === "side" && !strip.find(".cl-side-separator").length)
		{
			row.append($('<div class="cl-tool-separator cl-side-separator"></div>'));
		}
		var button = $('<div class="cl-tool-button cl-filter-button" data-filter="' + _filter.id + '"></div>');
		button.append($('<img src="' + Path.GFX + _filter.icon + '"/>'));
		row.append(button);
		self.CL_setFilter(_filter.id, hidden[_filter.id] !== true, false);
		button.click(function ()
		{
			self.CL_setFilter(_filter.id, button.hasClass("is-off"), true);
		});
		button.on("mousedown", function (_event)
		{
			if (_event.which !== 3)
			{
				return;
			}
			var group = CompactLog.Filters.filter(function (f) { return (f.group || "type") === (_filter.group || "type"); });
			var isAlone = group.every(function (f) { return (f.id === _filter.id) !== self.mContainer.hasClass("cl-hide-" + f.id); });
			group.forEach(function (f)
			{
				self.CL_setFilter(f.id, isAlone || f.id === _filter.id, true);
			});
		});
		button.bindTooltip({ contentType: 'msu-generic', modId: CompactLog.ModID, elementId: "Filter." + _filter.id });
		if (_filter.id === "morale")
		{
			self.CL_createCollapseButton(row);
		}
	});
};

// ---------------------------------------------------------------- morale checks folded into a summary

// Next to the morale filter: opens or closes the morale checks of every line
TacticalScreenTopbarEventLogModule.prototype.CL_createCollapseButton = function (_row)
{
	var self = this;
	var button = $('<div class="cl-tool-button cl-collapse-button"><div class="cl-arrow"></div></div>');
	_row.append(button);
	button.click(function ()
	{
		self.CL_setMoraleCollapsed(!self.mCLMoraleCollapsed);
		self.mEventsListContainer.scrollListToBottom();
	});
	button.bindTooltip({ contentType: 'msu-generic', modId: CompactLog.ModID, elementId: "Filter.collapseMorale" });
	this.CL_setMoraleCollapsed(this.mCLMoraleCollapsed === true);
};

// For every line there is, and for the lines to come
TacticalScreenTopbarEventLogModule.prototype.CL_setMoraleCollapsed = function (_isCollapsed)
{
	this.mCLMoraleCollapsed = _isCollapsed;
	this.mCLToolStrip.find(".cl-collapse-button").toggleClass("is-collapsed", _isCollapsed);
	this.mEventsListScrollContainer.children(".cl-entry").toggleClass("is-morale-collapsed", _isCollapsed);
};

// The summary of a line's morale checks (morale_summary.nut) sits in front of the first of them, behind an arrow.
// Clicking it opens or closes the checks of this line. It comes with every check and replaces the one before.
TacticalScreenTopbarEventLogModule.prototype.CL_setMoraleSummary = function (_line, _html)
{
	var self = this;
	var summary = _line.children(".cl-morale-summary");
	if (summary.length === 0)
	{
		summary = $('<span class="cl-part cl-morale-summary"><div class="cl-arrow"></div><img src="' + Path.GFX + 'ui/icons/morale.png"/><span class="cl-morale-text"></span></span>');
		summary.click(function ()
		{
			_line.toggleClass("is-morale-collapsed");
			if (_line.is(":last-child"))
			{
				self.mEventsListContainer.scrollListToBottom();	// what opened would be below the edge
			}
			else
			{
				self.mEventsListContainer.trigger('update', true);
			}
		});
		_line.append(summary);
	}
	summary.children(".cl-morale-text").html(_html);
};

TacticalScreenTopbarEventLogModule.prototype.CL_setFilter = function (_id, _isShown, _save)
{
	this.mContainer.toggleClass("cl-hide-" + _id, !_isShown);
	this.mCLToolStrip.find('.cl-filter-button[data-filter="' + _id + '"]').toggleClass("is-off", !_isShown);
	if (_save)
	{
		var state = CompactLog.loadHidden();
		state[_id] = !_isShown;
		CompactLog.saveHidden(state);
		this.mEventsListContainer.scrollListToBottom();
	}
};

// ---------------------------------------------------------------- search

TacticalScreenTopbarEventLogModule.prototype.CL_openSearch = function (_isOpen)
{
	this.mCLToolStrip.toggleClass("is-searching", _isOpen);
	if (_isOpen)
	{
		this.mCLSearchInput.focus();
	}
	else
	{
		this.mCLSearchInput.val("");
		this.mCLSearchInput.blur();
		this.CL_setSearch("");
	}
};

TacticalScreenTopbarEventLogModule.prototype.CL_setSearchFocus = function (_value)
{
	if (this.mSQHandle !== null && this.mSQHandle !== undefined)
	{
		SQ.call(this.mSQHandle, 'CL_setSearchFocus', _value);
	}
};

TacticalScreenTopbarEventLogModule.prototype.CL_setSearch = function (_text)
{
	this.mCLSearch = (_text || "").trim().toLowerCase();
	var self = this;
	this.mEventsListScrollContainer.children().each(function ()
	{
		self.CL_applySearch($(this));
	});
	this.mEventsListContainer.scrollListToBottom();
};

// Lines without the searched text are hidden (names, skills, effects: everything written in the line);
// in the lines that stay, every place the text appears is marked
TacticalScreenTopbarEventLogModule.prototype.CL_applySearch = function (_line)
{
	var isMatch = !this.mCLSearch || _line.text().toLowerCase().indexOf(this.mCLSearch) !== -1;
	_line.toggleClass("cl-search-miss", !isMatch);
	CompactLog.unmark(_line[0]);
	if (this.mCLSearch && isMatch)
	{
		CompactLog.mark(_line[0], this.mCLSearch);
	}
	// Found inside folded morale checks: show them while the search lasts
	_line.toggleClass("cl-morale-found", _line.find(".cl-morale .cl-hl").length !== 0);
};

// Takes the marks out of a line: their text goes back where it was
CompactLog.unmark = function (_element)
{
	var marks = _element.querySelectorAll("span.cl-hl");
	for (var i = 0; i < marks.length; ++i)
	{
		var mark = marks[i];
		var parent = mark.parentNode;
		parent.replaceChild(document.createTextNode(mark.textContent), mark);
		parent.normalize();
	}
};

// Marks every place _search (lower case) appears in the text of _element. A match can run across colored parts
// (a name and the word after it): each text piece it covers gets its own mark.
CompactLog.mark = function (_element, _search)
{
	var nodes = [];
	var collect = function (_node)
	{
		for (var child = _node.firstChild; child !== null; child = child.nextSibling)
		{
			if (child.nodeType === 3)
			{
				nodes.push(child);
			}
			else if (child.nodeType === 1)
			{
				collect(child);
			}
		}
	};
	collect(_element);

	var full = "";
	var starts = [];
	nodes.forEach(function (_node)
	{
		starts.push(full.length);
		full += _node.nodeValue;
	});
	full = full.toLowerCase();

	// The ranges to mark, in each text piece
	var ranges = nodes.map(function () { return []; });
	var at = full.indexOf(_search);
	while (at !== -1)
	{
		var end = at + _search.length;
		for (var i = 0; i < nodes.length; ++i)
		{
			var from = Math.max(at, starts[i]);
			var to = Math.min(end, starts[i] + nodes[i].nodeValue.length);
			if (from < to)
			{
				ranges[i].push([from - starts[i], to - starts[i]]);
			}
		}
		at = full.indexOf(_search, end);
	}

	nodes.forEach(function (_node, _i)
	{
		var list = ranges[_i];
		if (list.length === 0)
		{
			return;
		}
		var text = _node.nodeValue;
		var pieces = document.createDocumentFragment();
		var done = 0;
		list.forEach(function (_range)
		{
			if (_range[0] > done)
			{
				pieces.appendChild(document.createTextNode(text.substring(done, _range[0])));
			}
			var mark = document.createElement("span");
			mark.className = "cl-hl";
			mark.appendChild(document.createTextNode(text.substring(_range[0], _range[1])));
			pieces.appendChild(mark);
			done = _range[1];
		});
		if (done < text.length)
		{
			pieces.appendChild(document.createTextNode(text.substring(done)));
		}
		_node.parentNode.replaceChild(pieces, _node);
	});
};

CompactLog.destroyDIV = TacticalScreenTopbarEventLogModule.prototype.destroyDIV;
TacticalScreenTopbarEventLogModule.prototype.destroyDIV = function ()
{
	if (this.mCLToolStrip)
	{
		this.CL_setSearchFocus(false);
		this.mCLToolStrip.find(".cl-tool-button").unbindTooltip();
		this.mCLToolStrip.remove();
		this.mCLToolStrip = null;
	}
	CompactLog.destroyDIV.call(this);
};

// ---------------------------------------------------------------- lines of the normal log (sighted enemies, turns, ...)

CompactLog.createEventLogEntryDIV = TacticalScreenTopbarEventLogModule.prototype.createEventLogEntryDIV;
TacticalScreenTopbarEventLogModule.prototype.createEventLogEntryDIV = function (_text)
{
	var entry = CompactLog.createEventLogEntryDIV.call(this, _text);
	if (entry !== null)
	{
		entry.addClass("cl-cat-other cl-plain-entry");	// icons in it (a heal) get the compact size too
		if (this.mCLSearch)
		{
			this.CL_applySearch(entry);
		}
	}
	return entry;
};

// ---------------------------------------------------------------- compact lines

TacticalScreenTopbarEventLogModule.prototype.CL_getLine = function (_eventID)
{
	if (this.mCLLines === undefined)
	{
		this.mCLLines = {};
		this.mCLOrder = [];
	}

	var line = this.mCLLines[_eventID];
	if (line !== undefined && line.parent().length !== 0)
	{
		return line;
	}

	line = $('<div class="entry text-font-very-small font-color-ink cl-entry"></div>');
	line.toggleClass("is-morale-collapsed", this.mCLMoraleCollapsed === true);

	// Same cap on the number of lines as the normal log
	if (this.mEventsListScrollContainer.children().length > this.mMaxVisibleEntries)
	{
		var firstDiv = this.mEventsListScrollContainer.children(':first');
		if (firstDiv.length > 0)
		{
			firstDiv.remove();
		}
	}
	this.mEventsListScrollContainer.append(line);

	this.mCLLines[_eventID] = line;
	this.mCLOrder.push(_eventID);
	while (this.mCLOrder.length > CompactLog.MaxTrackedLines)
	{
		delete this.mCLLines[this.mCLOrder.shift()];
	}
	return line;
};

// The first fragment that names a category decides it; until then it is guessed from the kind of fragment
TacticalScreenTopbarEventLogModule.prototype.CL_classify = function (_line, _data)
{
	var current = _line.data("clCat");
	var isExplicit = _line.data("clCatExplicit") === true;
	if (_data.Cat && !isExplicit)
	{
		if (current)
		{
			_line.removeClass("cl-cat-" + current);
		}
		_line.addClass("cl-cat-" + _data.Cat);
		_line.data("clCat", _data.Cat);
		_line.data("clCatExplicit", true);
	}
	else if (!current)
	{
		var guessed = CompactLog.CategoryOfKind[_data.Kind] || "other";
		_line.addClass("cl-cat-" + guessed);
		_line.data("clCat", guessed);
	}

	if (_data.Side && !_line.data("clSide"))
	{
		_line.addClass("cl-side-" + _data.Side);
		_line.data("clSide", _data.Side);
	}
};

// _data: { EventID, Text (BBCode, may hold MSU nested tooltip tags), Kind, Side, Cat, Replace }
TacticalScreenTopbarEventLogModule.prototype.CL_addFragment = function (_data)
{
	if (this.mEventsListScrollContainer === null || this.mEventsListScrollContainer === undefined)
	{
		return;
	}

	// The setting says how morale checks start; it is sent along, so a change takes effect right away
	if (_data.CollapseMorale !== this.mCLCollapseSetting)
	{
		this.mCLCollapseSetting = _data.CollapseMorale;
		this.CL_setMoraleCollapsed(_data.CollapseMorale === true);
	}

	var line = this.CL_getLine(_data.EventID);
	this.CL_classify(line, _data);
	var parsed = XBBCODE.process({
		text: _data.Text,
		removeMisalignedTags: false,
		addInLineBreaks: false
	});
	if (_data.Kind === "morale-summary")
	{
		this.CL_setMoraleSummary(line, parsed.html);
		if (this.mCLSearch)
		{
			this.CL_applySearch(line);
		}
		return;	// always followed by the check itself
	}
	var part = $('<span class="cl-part cl-' + _data.Kind + '"></span>');
	part.html(parsed.html);
	if (_data.Replace === true)	// a line that is sent whole each time it changes (sighted enemies)
	{
		line.children().remove();
	}
	line.append(part);
	if (this.mCLSearch)
	{
		this.CL_applySearch(line);
	}
	this.mEventsListContainer.scrollListToBottom();
};

CompactLog.clear = TacticalScreenTopbarEventLogModule.prototype.clear;
TacticalScreenTopbarEventLogModule.prototype.clear = function ()
{
	this.mCLLines = {};
	this.mCLOrder = [];
	this.mCLCollapseSetting = undefined;	// a new battle starts as the setting says
	CompactLog.clear.call(this);
};
