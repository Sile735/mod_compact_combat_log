// Compact Combat Log: one log line per event. Squirrel sends the parts of an event ("fragments") with the event's
// ID as they happen (CompactLog.send); each fragment is appended to that event's line. A line that has already
// scrolled out of the log is started again.
// Every line has a category (hit, miss, skill, morale, other) and a side (ally, enemy). A small tool strip at the
// bottom right of the log turns them on and off, and opens a search box.

// The fine lines between the parts of a tooltip (CompactLog.Divider in compact_log/core.nut)
(function ()
{
	if (typeof TooltipModule === "undefined")
	{
		return;
	}
	["addContentTextDiv", "updateContentTextDiv"].forEach(function (_name)
	{
		var original = TooltipModule.prototype[_name];
		TooltipModule.prototype[_name] = function (_parentDIV, _data)
		{
			if (!_data || _data.text !== "cl_divider")
			{
				return original.apply(this, arguments);
			}
			var id = "tooltip-module-content-text-container-" + _data.id;
			var line = _parentDIV.find("#" + id + ":first");
			if (line.length === 0)
			{
				line = $('<div class="row cl-tooltip-divider"></div>').attr("id", id);
				_parentDIV.append(line);
			}
			return line;
		};
	});
})();

var CompactLog = {
	ModID: "mod_compact_combat_log",
	MaxTrackedLines: 200,
	MaxTableGroups: 150,
	StorageKey: "mod_compact_combat_log.hidden",
	TabStorageKey: "mod_compact_combat_log.tab",
	Tabs: [
		{ id: "log", label: "Log", icon: "ui/icons/papers.png" },
		{ id: "table", label: "Abilities", icon: "ui/icons/skills.png" }
	],
	TableColumns: [
		{ cls: "cl-col-user", label: "User" },
		{ cls: "cl-col-ability", label: "Skill" },
		{ cls: "cl-col-target", label: "Tgt" },
		{ cls: "cl-col-chance", label: "Hit %" },
		{ cls: "cl-col-damage", label: "Dmg" },
		{ cls: "cl-col-consequences", label: "Consequences" }
	],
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
	},

	loadTab: function ()
	{
		try
		{
			var stored = window.localStorage.getItem(this.TabStorageKey);
			return stored === "table" ? "table" : "log";
		}
		catch (e)
		{
			return "log";
		}
	},

	saveTab: function (_tab)
	{
		try
		{
			window.localStorage.setItem(this.TabStorageKey, _tab);
		}
		catch (e) {}
	},

	parseBBCode: function (_text)
	{
		if (!_text)
		{
			return "";
		}
		return XBBCODE.process({
			text: _text,
			removeMisalignedTags: false,
			addInLineBreaks: false
		}).html;
	},

	resolvePortraitSrc: function (_path)
	{
		if (!_path)
		{
			return "";
		}
		if (_path.indexOf("coui://") === 0)
		{
			return _path;
		}
		if (typeof Path !== "undefined" && Path.PROCEDURAL)
		{
			return Path.PROCEDURAL + _path;
		}
		return "coui://" + _path;
	}
};

// ---------------------------------------------------------------- tab bar, abilities table, and tool strip

CompactLog.createDIV = TacticalScreenTopbarEventLogModule.prototype.createDIV;
TacticalScreenTopbarEventLogModule.prototype.createDIV = function (_parentDiv)
{
	// Without Reforged the closed log is one line high: make room for the tabs, the strip and a few lines
	if (parseFloat(this.mNormalHeight) < 11)
	{
		this.mNormalHeight = "11.0rem";
	}
	CompactLog.createDIV.call(this, _parentDiv);
	this.mEventsListContainer.css("height", this.mNormalHeight);
	// Tag the vanilla event log scroll children before appending our tabs, table view, and tool strip
	this.mEventsListContainer.children().addClass("cl-log-view");
	this.mEventsListContainer.addClass("cl-log-frame");	// keeps the lines between the tabs and the tool strip

	this.mCLSearch = "";
	this.mCLActiveTab = CompactLog.loadTab();
	this.mCLTableRows = {};
	this.mCLTableGroups = {};
	this.mCLTableGroupOrder = [];
	this.mCLExpandTimer = null;
	this.mCLScrollTimer = null;
	this.mCLTableFollow = true;	// stay at the newest row, until the player scrolls up
	this.mCLTableLastTop = 0;

	this.CL_createTabBar();
	this.CL_createTableView();
	this.CL_createToolStrip();
	this.CL_setTab(this.mCLActiveTab, false);
	this.mEventsListContainer.trigger('update', true);	// the scrollbar measures the frame again
};

TacticalScreenTopbarEventLogModule.prototype.CL_createTabBar = function ()
{
	var self = this;
	var bar = $('<div class="cl-tab-bar"></div>');
	var row = $('<div class="cl-tab-row"></div>');
	bar.append(row);

	CompactLog.Tabs.forEach(function (_tab)
	{
		var button = $('<div class="cl-tab-button" data-tab="' + _tab.id + '"></div>');
		button.append($('<img src="' + Path.GFX + _tab.icon + '"/>'));
		button.append($('<span class="cl-tab-label"></span>').text(_tab.label));
		button.click(function ()
		{
			self.CL_setTab(_tab.id, true);
		});
		button.bindTooltip({ contentType: 'msu-generic', modId: CompactLog.ModID, elementId: "Tab." + _tab.id });
		row.append(button);
	});

	this.mEventsListContainer.append(bar);
	this.mCLTabBar = bar;
};

TacticalScreenTopbarEventLogModule.prototype.CL_createColGroup = function ()
{
	var colgroup = $('<colgroup></colgroup>');
	CompactLog.TableColumns.forEach(function (_col)
	{
		colgroup.append($('<col class="' + _col.cls + '"/>'));
	});
	return colgroup;
};

TacticalScreenTopbarEventLogModule.prototype.CL_createTableView = function ()
{
	var self = this;
	// Fixed header row right beneath the tab bar (Coherent UI WebKit does not support position: sticky)
	var header = $('<div class="cl-table-header"></div>');
	var headTable = $('<table class="cl-ability-table cl-ability-table-head"></table>');
	headTable.append(this.CL_createColGroup());
	var thead = $('<thead></thead>');
	var headRow = $('<tr></tr>');
	CompactLog.TableColumns.forEach(function (_col)
	{
		headRow.append($('<th class="' + _col.cls + '"></th>').text(_col.label));
	});
	thead.append(headRow);
	headTable.append(thead);
	header.append(headTable);
	this.mEventsListContainer.append(header);
	this.mCLTableHeader = header;

	// Dedicated native scrollable container for the table (avoids nesting Battle Brothers' aciScrollBar
	// inside mEventsListContainer's aciScrollBar, so scrollTop pinning works reliably).
	var panel = $('<div class="cl-table-panel"></div>');
	var scroll = $('<div class="cl-table-scroll"></div>');
	scroll.on("mousewheel wheel", function (_event)
	{
		_event.stopPropagation();
	});
	scroll.on("scroll", function ()
	{
		if (this.scrollHeight - this.scrollTop - this.clientHeight < 20)
		{
			self.mCLTableFollow = true;
		}
		else if (this.scrollTop < self.mCLTableLastTop - 2)
		{
			self.mCLTableFollow = false;	// only moving up counts: new rows also leave the end out of view
		}
		self.mCLTableLastTop = this.scrollTop;
	});
	panel.append(scroll);
	this.mEventsListContainer.append(panel);
	this.mCLTablePanel = panel;
	this.mCLTableScroll = scroll;

	var table = $('<table class="cl-ability-table cl-ability-table-body text-font-very-small font-color-ink"></table>');
	table.append(this.CL_createColGroup());
	this.mCLTable = table;
	scroll.append(table);

	var empty = $('<div class="cl-table-empty text-font-very-small font-color-ink">No abilities used yet.</div>');
	this.mCLTableEmpty = empty;
	scroll.append(empty);
};

TacticalScreenTopbarEventLogModule.prototype.CL_setTab = function (_tab, _save)
{
	var isTable = _tab === "table";
	this.mCLActiveTab = isTable ? "table" : "log";
	this.mContainer.toggleClass("cl-tab-table", isTable);
	if (this.mCLTabBar)
	{
		this.mCLTabBar.find(".cl-tab-button").each(function ()
		{
			var btn = $(this);
			btn.toggleClass("is-active", btn.attr("data-tab") === (isTable ? "table" : "log"));
		});
	}
	if (_save)
	{
		CompactLog.saveTab(this.mCLActiveTab);
	}
	if (isTable)
	{
		if (_save)
		{
			this.CL_updateTableScroll(true);
		}
	}
	else if (_save)
	{
		this.CL_scrollLogToBottom();
	}
};

// Vanilla ui/controls/list.js scrollListToBottom() crashes on an empty list (element[0].offsetTop)
TacticalScreenTopbarEventLogModule.prototype.CL_scrollLogToBottom = function ()
{
	if (!this.mEventsListContainer || !this.mEventsListScrollContainer || this.mEventsListScrollContainer.children().length === 0)
	{
		return;
	}
	try
	{
		this.mEventsListContainer.scrollListToBottom();
	}
	catch (e) {}
};

TacticalScreenTopbarEventLogModule.prototype.CL_scrollTableNow = function (_scrollToBottom)
{
	if (!_scrollToBottom || !this.mCLTableScroll)
	{
		return;
	}
	var el = this.mCLTableScroll[0];
	if (el)
	{
		el.scrollTop = el.scrollHeight;
		this.mCLTableLastTop = el.scrollTop;
	}
};

TacticalScreenTopbarEventLogModule.prototype.CL_updateTableScroll = function (_scrollToBottom)
{
	if (!_scrollToBottom || !this.mCLTableScroll)
	{
		return;
	}
	this.mCLTableFollow = true;
	this.CL_scrollTableNow(true);
	var self = this;
	if (this.mCLScrollTimer !== null && this.mCLScrollTimer !== undefined)
	{
		clearTimeout(this.mCLScrollTimer);
	}
	// Re-pin after Coherent UI completes asynchronous table layout / image sizing
	this.mCLScrollTimer = setTimeout(function ()
	{
		self.mCLScrollTimer = null;
		self.CL_scrollTableNow(self.mCLTableFollow);
	}, 50);
};

// After new content: to the end, unless the player scrolled up to read older rows
TacticalScreenTopbarEventLogModule.prototype.CL_followTable = function ()
{
	if (this.mCLTableFollow)
	{
		this.CL_updateTableScroll(true);
	}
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
		if (self.mCLActiveTab === "table")
		{
			self.CL_followTable();
		}
		else
		{
			self.CL_scrollLogToBottom();
		}
	});
	button.bindTooltip({ contentType: 'msu-generic', modId: CompactLog.ModID, elementId: "Filter.collapseMorale" });
	this.CL_setMoraleCollapsed(this.mCLMoraleCollapsed === true);
};

// For every line there is, and for the lines to come, in the log and in the table
TacticalScreenTopbarEventLogModule.prototype.CL_setMoraleCollapsed = function (_isCollapsed)
{
	this.mCLMoraleCollapsed = _isCollapsed;
	this.mCLToolStrip.find(".cl-collapse-button").toggleClass("is-collapsed", _isCollapsed);
	this.mEventsListScrollContainer.children(".cl-entry").toggleClass("is-morale-collapsed", _isCollapsed);
	if (this.mCLTable)
	{
		this.mCLTable.find(".cl-cons-morale").toggleClass("is-collapsed", _isCollapsed);
	}
};

// The setting says how morale checks start; it is sent along, so a change takes effect right away
TacticalScreenTopbarEventLogModule.prototype.CL_applyCollapseSetting = function (_isCollapsed)
{
	if (_isCollapsed !== this.mCLCollapseSetting)
	{
		this.mCLCollapseSetting = _isCollapsed;
		this.CL_setMoraleCollapsed(_isCollapsed === true);
	}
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
				self.CL_scrollLogToBottom();	// what opened would be below the edge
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
	if (this.mCLTable)
	{
		var self = this;
		this.mCLTable.children("tbody.cl-use-group").each(function ()
		{
			self.CL_refreshGroup($(this));
		});
	}
	if (_save)
	{
		var state = CompactLog.loadHidden();
		state[_id] = !_isShown;
		CompactLog.saveHidden(state);
		if (this.mCLActiveTab === "table")
		{
			this.CL_updateTableScroll(true);
		}
		else
		{
			this.CL_scrollLogToBottom();
		}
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
	if (this.mCLTable)
	{
		this.mCLTable.children("tbody.cl-use-group").each(function ()
		{
			self.CL_applyTableSearch($(this));
		});
	}
	if (this.mCLActiveTab === "table")
	{
		this.CL_updateTableScroll(true);
	}
	else
	{
		this.CL_scrollLogToBottom();
	}
};

TacticalScreenTopbarEventLogModule.prototype.CL_applyTableSearch = function (_group)
{
	var terms = _group.data("clSearchTerms") || "";
	var haystack = (_group.text() + " " + terms).toLowerCase();
	var isMatch = !this.mCLSearch || haystack.indexOf(this.mCLSearch) !== -1;
	_group.toggleClass("cl-search-miss", !isMatch);
	var search = this.mCLSearch;
	_group.find("td").each(function ()
	{
		CompactLog.unmark(this);
		if (search && isMatch)
		{
			CompactLog.mark(this, search);
		}
	});
	// Expand collapsed morale badges when the searched text appears inside their full text
	_group.find(".cl-cons-morale").each(function ()
	{
		var m = $(this);
		m.toggleClass("cl-morale-found", m.find(".cl-table-morale-full .cl-hl").length !== 0);
	});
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
	if (this.mCLExpandTimer !== null && this.mCLExpandTimer !== undefined)
	{
		clearTimeout(this.mCLExpandTimer);
		this.mCLExpandTimer = null;
	}
	if (this.mCLScrollTimer !== null && this.mCLScrollTimer !== undefined)
	{
		clearTimeout(this.mCLScrollTimer);
		this.mCLScrollTimer = null;
	}
	if (this.mCLTabBar)
	{
		this.mCLTabBar.find(".cl-tab-button").unbindTooltip();
		this.mCLTabBar.remove();
		this.mCLTabBar = null;
	}
	if (this.mCLTableHeader)
	{
		this.mCLTableHeader.remove();
		this.mCLTableHeader = null;
	}
	if (this.mCLTablePanel)
	{
		this.mCLTablePanel.remove();
		this.mCLTablePanel = null;
		this.mCLTableScroll = null;
		this.mCLTable = null;
		this.mCLTableEmpty = null;
	}
	if (this.mCLToolStrip)
	{
		this.CL_setSearchFocus(false);
		this.mCLToolStrip.find(".cl-tool-button").unbindTooltip();
		this.mCLToolStrip.remove();
		this.mCLToolStrip = null;
	}
	CompactLog.destroyDIV.call(this);
};

// Keep the Abilities table scrollbar in sync when the user expands or collapses the combat log
if (typeof TacticalScreenTopbarEventLogModule.prototype.expand === "function")
{
	CompactLog.expand = TacticalScreenTopbarEventLogModule.prototype.expand;
	TacticalScreenTopbarEventLogModule.prototype.expand = function (_value)
	{
		CompactLog.expand.call(this, _value);
		var self = this;
		if (this.mCLExpandTimer !== null && this.mCLExpandTimer !== undefined)
		{
			clearTimeout(this.mCLExpandTimer);
		}
		this.CL_updateTableScroll(true);
		this.mCLExpandTimer = setTimeout(function ()
		{
			self.mCLExpandTimer = null;
			self.CL_updateTableScroll(true);
		}, 350);
	};
}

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

	this.CL_applyCollapseSetting(_data.CollapseMorale);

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
	if (this.mCLActiveTab !== "table")
	{
		this.CL_scrollLogToBottom();
	}
};

// ---------------------------------------------------------------- abilities table

TacticalScreenTopbarEventLogModule.prototype.CL_setChanceState = function (_cell, _state)
{
	_cell.removeClass("cl-state-hit cl-state-miss cl-state-shield cl-state-skill");
	if (_state === "hit" || _state === "miss" || _state === "shield" || _state === "skill")
	{
		_cell.addClass("cl-state-" + _state);
	}
};

TacticalScreenTopbarEventLogModule.prototype.CL_setRowCategory = function (_info, _cat)
{
	_info.row.removeClass("cl-cat-hit cl-cat-miss cl-cat-skill").addClass("cl-cat-" + _cat);
	_info.cat = _cat;
	this.CL_refreshGroup(_info.group);
};

// The filters hide single rows. The user and the ability stand in the first row of the use that is still shown.
TacticalScreenTopbarEventLogModule.prototype.CL_refreshGroup = function (_group)
{
	var head = _group.data("clHead");
	var ids = _group.data("clEventIds") || [];
	var main = null;
	for (var i = 0; i < ids.length; ++i)
	{
		var info = this.mCLTableRows[ids[i]];
		if (info && (main === null || (main.isHidden && !this.mContainer.hasClass("cl-hide-" + info.cat))))
		{
			main = { info: info, isHidden: this.mContainer.hasClass("cl-hide-" + info.cat) };
		}
	}
	if (main === null || !head || main.info.row.hasClass("cl-row-main"))
	{
		return;
	}
	_group.children("tr").removeClass("cl-row-main").addClass("cl-row-sub");
	main.info.row.removeClass("cl-row-sub").addClass("cl-row-main");
	main.info.userCell.append(head.user);
	main.info.abilityCell.append(head.ability);
};

TacticalScreenTopbarEventLogModule.prototype.CL_addSearchTerm = function (_group, _term)
{
	if (!_term)
	{
		return;
	}
	var existing = _group.data("clSearchTerms") || "";
	if (existing.indexOf(_term) === -1)
	{
		_group.data("clSearchTerms", existing ? (existing + " " + _term) : _term);
	}
};

// Renders a compact framed character portrait wrapped inside its MSU Entity tooltip link.
// Falls back to the character's name if no portrait path is available or if the image fails to load.
TacticalScreenTopbarEventLogModule.prototype.CL_buildPortraitNode = function (_entity)
{
	if (!_entity)
	{
		return $('<span class="cl-muted">\u2014</span>');
	}
	var sideClass = _entity.Side ? (" cl-portrait-" + _entity.Side) : "";
	var portraitSrc = CompactLog.resolvePortraitSrc(_entity.PortraitPath);
	var content;
	if (portraitSrc)
	{
		var frame = $('<div class="cl-portrait' + sideClass + '"></div>');
		var img = $('<img/>');
		img.attr("src", portraitSrc);
		var offsetX = _entity.PortraitOffsetX || 0;
		var offsetY = _entity.PortraitOffsetY || 0;
		if (offsetX !== 0 || offsetY !== 0)
		{
			img.css({
				"margin-left": Math.round(offsetX * 0.25) + "px",
				"margin-top": Math.round(offsetY * 0.25) + "px"
			});
		}
		var fallbackName = _entity.PlainName || "?";
		img.on("error", function ()
		{
			frame.empty().addClass("is-fallback").text(fallbackName.substring(0, 3));
		});
		frame.append(img);
		content = frame;
	}
	else
	{
		content = $('<span class="cl-entity-fallback"></span>').html(CompactLog.parseBBCode(_entity.Name || _entity.PlainName || ""));
	}

	if (_entity.Tooltip)
	{
		var tmp = $('<div></div>').html(CompactLog.parseBBCode(_entity.Tooltip));
		var source = tmp.find(".msu-nested-tooltip-source");
		if (source.length > 0)
		{
			var link = $(source[0]);
			link.empty().addClass("cl-portrait-link").append(content);
			return link;
		}
	}
	return content;
};

TacticalScreenTopbarEventLogModule.prototype.CL_buildAbilityNode = function (_ability)
{
	if (!_ability)
	{
		return $('<span class="cl-muted">\u2014</span>');
	}
	if (_ability.Icon)
	{
		var wrap = $('<span class="cl-ability-icon"></span>');
		wrap.html(CompactLog.parseBBCode(_ability.Icon));
		return wrap;
	}
	return $('<span class="cl-ability-fallback"></span>').html(CompactLog.parseBBCode(_ability.Name || _ability.PlainName || ""));
};

TacticalScreenTopbarEventLogModule.prototype.CL_appendConsequence = function (_info, _entry, _kind)
{
	if (!_entry)
	{
		return;
	}
	var bbcode = typeof _entry === "string" ? _entry : _entry.Text;
	var entity = typeof _entry === "string" ? null : _entry.Entity;
	if (!bbcode)
	{
		return;
	}
	var cell = _info.consequencesCell;
	if (!_info.hasConsequences)
	{
		cell.empty();
		_info.hasConsequences = true;
	}
	var item = $('<div class="cl-cons-item' + (_kind ? ' cl-cons-' + _kind : '') + (entity ? ' has-portrait' : '') + '"></div>');
	if (entity)
	{
		if (entity.PlainName)
		{
			this.CL_addSearchTerm(_info.group, entity.PlainName);
		}
		var pCol = $('<span class="cl-cons-portrait"></span>');
		pCol.append(this.CL_buildPortraitNode(entity));
		item.append(pCol);
	}
	var textCol = $('<span class="cl-cons-text"></span>');
	textCol.html(CompactLog.parseBBCode(bbcode));
	item.append(textCol);
	cell.append(item);
};

// _data: { EventID, UseID, Side, Cat, User, Ability, Target, IsAstray, IsSelf, ChancePct, ChanceRoll, HitState, InitialConsequences }
TacticalScreenTopbarEventLogModule.prototype.CL_tableAddRow = function (_data)
{
	if (!this.mCLTable || !_data || !_data.EventID)
	{
		return;
	}
	if (this.mCLTableRows === undefined)
	{
		this.mCLTableRows = {};
		this.mCLTableGroups = {};
		this.mCLTableGroupOrder = [];
	}
	// Never duplicate a row if the same EventID is reported twice
	if (this.mCLTableRows[_data.EventID] !== undefined)
	{
		return;
	}

	var useID = _data.UseID || _data.EventID;
	var group = this.mCLTableGroups[useID];
	var isFirstRow = false;

	if (group === undefined || group.parent().length === 0)
	{
		isFirstRow = true;
		group = $('<tbody class="cl-use-group"></tbody>');
		if (_data.Side)
		{
			group.addClass("cl-side-" + _data.Side);
		}
		group.data("clEventIds", []);
		group.data("clSearchTerms", "");

		this.mCLTable.append(group);
		this.mCLTableGroups[useID] = group;
		this.mCLTableGroupOrder.push(useID);

		while (this.mCLTableGroupOrder.length > CompactLog.MaxTableGroups)
		{
			var oldUseID = this.mCLTableGroupOrder.shift();
			var oldGroup = this.mCLTableGroups[oldUseID];
			if (oldGroup)
			{
				var oldIds = oldGroup.data("clEventIds") || [];
				for (var i = 0; i < oldIds.length; ++i)
				{
					delete this.mCLTableRows[oldIds[i]];
				}
				oldGroup.remove();
				delete this.mCLTableGroups[oldUseID];
			}
		}

		if (this.mCLTableEmpty)
		{
			this.mCLTableEmpty.hide();
		}
	}

	if (_data.User && _data.User.PlainName)
	{
		this.CL_addSearchTerm(group, _data.User.PlainName);
	}
	if (_data.Ability && _data.Ability.PlainName)
	{
		this.CL_addSearchTerm(group, _data.Ability.PlainName);
	}
	if (_data.Target && _data.Target.PlainName)
	{
		this.CL_addSearchTerm(group, _data.Target.PlainName);
	}

	var tr = $('<tr class="' + (isFirstRow ? 'cl-row-main' : 'cl-row-sub') + '"></tr>');

	var userCell = $('<td class="cl-col-user"></td>');
	var abilityCell = $('<td class="cl-col-ability"></td>');
	if (isFirstRow)
	{
		var head = { user: this.CL_buildPortraitNode(_data.User), ability: this.CL_buildAbilityNode(_data.Ability) };
		userCell.append(head.user);
		abilityCell.append(head.ability);
		group.data("clHead", head);
	}

	var targetCell = $('<td class="cl-col-target"></td>');
	var hasRealTarget = _data.Target !== null && _data.Target !== undefined;
	if (hasRealTarget)
	{
		var tWrap = $('<div class="cl-target-wrap"></div>');
		tWrap.append(this.CL_buildPortraitNode(_data.Target));
		if (_data.IsAstray)
		{
			tWrap.append($('<div class="cl-astray-tag">stray</div>'));
		}
		targetCell.append(tWrap);
	}
	else if (_data.IsSelf)
	{
		targetCell.append($('<span class="cl-muted cl-self-tag">Self</span>'));
	}
	else
	{
		targetCell.append($('<span class="cl-muted">\u2014</span>'));
	}

	var chanceCell = $('<td class="cl-col-chance"></td>');
	this.CL_setChanceState(chanceCell, _data.HitState);
	if (_data.ChancePct)
	{
		chanceCell.append($('<div class="cl-chance-pct"></div>').html(CompactLog.parseBBCode(_data.ChancePct)));
		if (_data.ChanceRoll)
		{
			chanceCell.append($('<div class="cl-chance-roll"></div>').html(CompactLog.parseBBCode(_data.ChanceRoll)));
		}
	}
	else
	{
		chanceCell.append($('<span class="cl-muted">\u2014</span>'));
	}

	var damageCell = $('<td class="cl-col-damage"></td>');
	damageCell.append($('<span class="cl-muted">\u2014</span>'));

	var consequencesCell = $('<td class="cl-col-consequences"></td>');
	consequencesCell.append($('<span class="cl-muted">\u2014</span>'));

	tr.append(userCell, abilityCell, targetCell, chanceCell, damageCell, consequencesCell);
	group.append(tr);

	var eventIds = group.data("clEventIds");
	eventIds.push(_data.EventID);

	var rowInfo = {
		row: tr,
		group: group,
		cat: _data.Cat || "skill",
		userCell: userCell,
		abilityCell: abilityCell,
		targetCell: targetCell,
		chanceCell: chanceCell,
		damageCell: damageCell,
		consequencesCell: consequencesCell,
		targetIds: hasRealTarget && _data.Target.ID !== undefined ? [_data.Target.ID] : [],
		hasRealTarget: hasRealTarget,
		hasDamage: false,
		hasConsequences: false,
		moraleEl: null
	};
	this.mCLTableRows[_data.EventID] = rowInfo;
	this.CL_setRowCategory(rowInfo, rowInfo.cat);

	if (_data.InitialConsequences && _data.InitialConsequences.length > 0)
	{
		for (var j = 0; j < _data.InitialConsequences.length; ++j)
		{
			this.CL_appendConsequence(rowInfo, _data.InitialConsequences[j], "stats");
		}
	}

	if (this.mCLSearch)
	{
		this.CL_applyTableSearch(group);
	}
	this.CL_followTable();
};

// _data: { EventID, Cat, HitState, AddTarget, DamageEntity, DamageParts, Consequence, ConsequenceKind, Consequences, MoraleCompact, MoraleFull, MoraleEntity }
TacticalScreenTopbarEventLogModule.prototype.CL_tableUpdateRow = function (_data)
{
	if (!this.mCLTableRows || !_data || !_data.EventID)
	{
		return;
	}
	var info = this.mCLTableRows[_data.EventID];
	if (info === undefined || info.row.parent().length === 0)
	{
		return;
	}

	if (_data.Cat)
	{
		this.CL_setRowCategory(info, _data.Cat);
	}
	if (_data.HitState)
	{
		this.CL_setChanceState(info.chanceCell, _data.HitState);
	}
	if (_data.AddTarget)
	{
		var tid = _data.AddTarget.ID;
		var already = tid !== null && tid !== undefined && info.targetIds.indexOf(tid) !== -1;
		if (!already)
		{
			if (tid !== null && tid !== undefined)
			{
				info.targetIds.push(tid);
			}
			if (_data.AddTarget.PlainName)
			{
				this.CL_addSearchTerm(info.group, _data.AddTarget.PlainName);
			}
			if (!info.hasRealTarget)
			{
				info.targetCell.empty();
				info.hasRealTarget = true;
			}
			var item = $('<span class="cl-target-multi"></span>');
			item.append(this.CL_buildPortraitNode(_data.AddTarget));
			info.targetCell.append(item);
		}
	}
	if (_data.DamageParts && _data.DamageParts.length > 0)
	{
		if (!info.hasDamage)
		{
			info.damageCell.empty();
			info.hasDamage = true;
		}
		var dmgLine = $('<div class="cl-dmg-line"></div>');
		if (_data.DamageEntity)
		{
			if (_data.DamageEntity.PlainName)
			{
				this.CL_addSearchTerm(info.group, _data.DamageEntity.PlainName);
			}
			dmgLine.append($('<span class="cl-dmg-portrait"></span>').append(this.CL_buildPortraitNode(_data.DamageEntity)));
		}
		for (var d = 0; d < _data.DamageParts.length; ++d)
		{
			dmgLine.append($('<span class="cl-dmg-part"></span>').html(CompactLog.parseBBCode(_data.DamageParts[d])));
		}
		info.damageCell.append(dmgLine);
	}
	if (_data.Death)
	{
		if (!info.hasDamage)
		{
			info.damageCell.empty();
			info.hasDamage = true;
		}
		info.damageCell.append($('<div class="cl-dmg-death"></div>').html(CompactLog.parseBBCode(_data.Death)));
	}
	if (_data.Consequences && _data.Consequences.length > 0)
	{
		for (var i = 0; i < _data.Consequences.length; ++i)
		{
			this.CL_appendConsequence(info, _data.Consequences[i], _data.ConsequenceKind || "combat");
		}
	}
	if (_data.Consequence)
	{
		this.CL_appendConsequence(info, _data.Consequence, _data.ConsequenceKind || "");
	}
	if (_data.MoraleCompact)
	{
		this.CL_applyCollapseSetting(_data.CollapseMorale);
		if (!info.hasConsequences)
		{
			info.consequencesCell.empty();
			info.hasConsequences = true;
		}
		if (info.moraleEl === null)
		{
			var self = this;
			var mEl = $('<div class="cl-cons-item cl-cons-morale"></div>');
			mEl.toggleClass("is-collapsed", this.mCLMoraleCollapsed === true);
			var mPortrait = $('<span class="cl-cons-portrait cl-morale-portrait"></span>');
			var mBody = $('<span class="cl-cons-text"></span>');
			var toggle = $('<span class="cl-table-morale-toggle"><span class="cl-arrow"></span><span class="cl-table-morale-compact"></span></span>');
			var full = $('<span class="cl-table-morale-full"></span>');
			toggle.click(function ()
			{
				mEl.toggleClass("is-collapsed");
				self.CL_followTable();
			});
			mBody.append(toggle, full);
			mEl.append(mPortrait, mBody);
			info.consequencesCell.append(mEl);
			info.moraleEl = mEl;
		}
		var mp = info.moraleEl.children(".cl-morale-portrait");
		mp.empty();
		if (_data.MoraleEntity)
		{
			if (_data.MoraleEntity.PlainName)
			{
				this.CL_addSearchTerm(info.group, _data.MoraleEntity.PlainName);
			}
			mp.append(this.CL_buildPortraitNode(_data.MoraleEntity));
			info.moraleEl.addClass("has-portrait is-single");	// one check: nothing to fold
		}
		else
		{
			info.moraleEl.removeClass("has-portrait is-single");
		}
		info.moraleEl.find(".cl-table-morale-compact").html(CompactLog.parseBBCode(_data.MoraleCompact));
		info.moraleEl.find(".cl-table-morale-full").html(CompactLog.parseBBCode(_data.MoraleFull || _data.MoraleCompact));
	}

	if (this.mCLSearch)
	{
		this.CL_applyTableSearch(info.group);
	}
	this.CL_followTable();
};

CompactLog.clear = TacticalScreenTopbarEventLogModule.prototype.clear;
TacticalScreenTopbarEventLogModule.prototype.clear = function ()
{
	this.mCLLines = {};
	this.mCLOrder = [];
	this.mCLCollapseSetting = undefined;	// a new battle starts as the setting says
	this.mCLTableRows = {};
	this.mCLTableGroups = {};
	this.mCLTableGroupOrder = [];
	this.mCLTableFollow = true;
	this.mCLTableLastTop = 0;
	if (this.mCLTable)
	{
		this.mCLTable.children("tbody").remove();
	}
	if (this.mCLTableEmpty)
	{
		this.mCLTableEmpty.show();
	}
	CompactLog.clear.call(this);
};
