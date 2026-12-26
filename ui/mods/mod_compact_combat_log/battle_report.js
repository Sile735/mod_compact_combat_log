// The battle report: a large window with the whole battle.
// - CompactLog.History keeps everything the log and the Abilities table are sent, for the whole battle (both of those
//   drop their oldest entries). It outlives the log, so the window can still show it after the battle.
// - CompactLogReport is the window: a table, the text of the log, and a summary per character.
"use strict";

// ---------------------------------------------------------------- the history of the battle

CompactLog.History = {
	Battle: null,
	Round: 1,
	Uses: [],		// { round, index, side, user, ability, rows: [...] }, one per skill used
	UseByID: {},
	RowByID: {},
	CountByRound: {},
	Portraits: {},	// entity ID -> the newest picture seen of it: the game renames them during the battle
	Dead: {},		// entity ID -> true. The pictures of the dead are gone.
	Lines: [],		// the lines that the log itself has dropped
	Log: null,		// the log module, while there is one
	Listener: null,

	begin: function (_battle)
	{
		if (_battle === this.Battle)
		{
			return;
		}
		this.Battle = _battle;
		this.Round = 1;
		this.Uses = [];
		this.UseByID = {};
		this.RowByID = {};
		this.CountByRound = {};
		this.Portraits = {};
		this.Dead = {};
		this.Lines = [];
		this.changed();
	},

	changed: function ()
	{
		if (this.Listener !== null)
		{
			this.Listener();
		}
	},

	seeEntity: function (_entity)
	{
		if (_entity && _entity.PortraitPath)
		{
			this.Portraits[_entity.ID] = _entity.PortraitPath;
		}
	},

	seeHit: function (_hit)
	{
		this.seeEntity(_hit.Attacker);
		this.seeEntity(_hit.Entity);
		if (_hit.Entity && _hit.IsDead && !_hit.IsStruckDown && this.Dead[_hit.Entity.ID] !== true)
		{
			this.Dead[_hit.Entity.ID] = true;
			// The pictures already drawn in the Abilities table go blank now: they become skulls
			if (this.Log !== null)
			{
				this.Log.CL_markDeadPortraits(_hit.Entity.ID);
			}
		}
	},

	setRound: function (_round)
	{
		if (_round)
		{
			this.Round = _round;
		}
	},

	addUse: function (_id, _side, _user, _ability)
	{
		var index = (this.CountByRound[this.Round] || 0) + 1;
		this.CountByRound[this.Round] = index;
		var use = { round: this.Round, index: index, side: _side, user: _user || null, ability: _ability || null, rows: [] };
		this.Uses.push(use);
		this.UseByID[_id] = use;
		return use;
	},

	addRow: function (_use, _id, _target, _state)
	{
		var row = { use: _use, target: _target || null, state: _state, chance: null, roll: null, chanceText: "", isSelf: false, isAstray: false, hits: [], effects: [], morale: null, hay: null };
		_use.rows.push(row);
		this.RowByID[_id] = row;
		return row;
	},

	onRow: function (_data)
	{
		if (!_data || !_data.EventID || this.RowByID[_data.EventID] !== undefined)
		{
			return;
		}
		this.setRound(_data.Round);
		this.seeEntity(_data.User);
		this.seeEntity(_data.Target);
		var useID = _data.UseID || _data.EventID;
		var use = this.UseByID[useID] || this.addUse(useID, _data.Side, _data.User, _data.Ability);
		var row = this.addRow(use, _data.EventID, _data.Target, _data.HitState);
		row.chance = typeof _data.Chance === "number" ? _data.Chance : null;
		row.roll = typeof _data.Roll === "number" ? _data.Roll : null;
		row.chanceText = _data.ChancePct || "";
		row.isSelf = _data.IsSelf === true;
		row.isAstray = _data.IsAstray === true;
		row.effects = (_data.InitialConsequences || []).slice();
		this.changed();
	},

	onUpdate: function (_data)
	{
		if (!_data || !_data.EventID)
		{
			return;
		}
		var row = this.RowByID[_data.EventID];
		if (row === undefined)
		{
			if (!_data.Hit)
			{
				return;
			}
			row = this.addUnseen(_data.EventID, _data.Hit);	// an attack out of the dark: only the damage was seen
		}
		row.hay = null;
		if (_data.HitState)
		{
			row.state = _data.HitState;
		}
		if (typeof _data.Roll === "number")
		{
			row.roll = _data.Roll;
		}
		if (_data.Hit)
		{
			this.seeHit(_data.Hit);
			row.hits.push(_data.Hit);
		}
		if (_data.Consequence)
		{
			row.effects.push(_data.Consequence);
		}
		if (_data.Consequences)
		{
			row.effects = row.effects.concat(_data.Consequences);
		}
		if (_data.MoraleFull)
		{
			row.morale = { Text: _data.MoraleFull, Entity: _data.MoraleEntity || null };
		}
		this.changed();
	},

	addUnseen: function (_id, _hit)
	{
		this.setRound(_hit.Round);
		var side = _hit.Attacker ? _hit.Attacker.Side : null;
		return this.addRow(this.addUse(_id, side, _hit.Attacker, _hit.Source), _id, _hit.Entity, "hit");
	},

	// Damage outside of any skill: bleeding, fire, ...
	onDamage: function (_data)
	{
		if (!_data || !_data.Hit)
		{
			return;
		}
		this.setRound(_data.Hit.Round);
		this.seeHit(_data.Hit);
		var id = _data.EventID + "#" + this.Uses.length;	// one moment can hurt several characters
		var side = _data.Hit.Entity ? _data.Hit.Entity.Side : null;
		var row = this.addRow(this.addUse(id, side, _data.Hit.Attacker, _data.Hit.Source), id, _data.Hit.Entity, "effect");
		row.hits.push(_data.Hit);
		row.effects = (_data.Hit.Injuries || []).slice();
		this.changed();
	},

	// A copy of a line of the log, without what the log's own search did to it
	copyLine: function (_line)
	{
		var copy = _line.clone();
		CompactLog.unmark(copy[0]);
		return copy.removeClass("cl-search-miss cl-morale-found").removeAttr("style");
	},

	archive: function (_line)
	{
		this.Lines.push(this.copyLine(_line));
	},

	// Per character: what they did and what was done to them. _company: what the game knows of your own men (getCompany in report.nut)
	getSummary: function (_company)
	{
		var people = {};
		var order = [];
		var get = function (_entity)
		{
			if (!_entity)
			{
				return null;
			}
			var p = people[_entity.ID];
			if (p === undefined)
			{
				p = people[_entity.ID] = { entity: _entity, side: _entity.Side, attacks: 0, rolled: 0, hits: 0, expected: 0, dealtHP: 0, dealtArmor: 0, takenHP: 0, takenArmor: 0, kills: 0, xp: null, xpBar: null, injuries: [], isDead: false, isStruckDown: false };
				order.push(p);
			}
			return p;
		};
		this.Uses.forEach(function (_use)
		{
			var user = get(_use.user);
			_use.rows.forEach(function (_row)
			{
				get(_row.target);
				if (user !== null && (_row.state === "hit" || _row.state === "miss" || _row.state === "shield"))
				{
					++user.attacks;
					if (_row.chance !== null)
					{
						++user.rolled;
						user.expected += Math.max(0, Math.min(100, _row.chance)) / 100;
						if (_row.state === "hit")
						{
							++user.hits;
						}
					}
				}
				_row.hits.forEach(function (_hit)
				{
					var target = get(_hit.Entity);
					if (target === null)
					{
						return;
					}
					var hp = Math.max(0, _hit.HP || 0), armor = Math.max(0, _hit.Armor || 0);
					target.takenHP += hp;
					target.takenArmor += armor;
					target.injuries = target.injuries.concat(_hit.Injuries || []);
					if (_hit.IsDead)
					{
						target.isDead = true;
						target.isStruckDown = _hit.IsStruckDown === true;
					}
					if (user !== null && user !== target && !(user.side === "ally" && target.side === "ally"))
					{
						user.dealtHP += hp;
						user.dealtArmor += armor;
						user.kills += _hit.IsDead ? 1 : 0;
					}
				});
			});
		});
		(_company || []).forEach(function (_member)
		{
			// Someone who did nothing and was never a target is listed only for the experience
			var p = people[_member.ID] || (_member.XP > 0 ? get(_member.Entity) : null);
			if (p)
			{
				p.xp = _member.XP;
				p.xpBar = _member.XPBar || null;
				p.injuries = p.injuries.concat(_member.Injuries || []);
			}
		});
		return order;
	}
};

// ---------------------------------------------------------------- listening in on the log

(function ()
{
	var P = TacticalScreenTopbarEventLogModule.prototype;
	var H = CompactLog.History;

	P.CL_newBattle = function (_battle)
	{
		H.begin(_battle);
		CompactLog.PortraitCache = {};
	};

	P.CL_historyDamage = function (_data)
	{
		H.onDamage(_data);
	};

	var addRow = P.CL_tableAddRow;
	P.CL_tableAddRow = function (_data)
	{
		H.onRow(_data);
		addRow.call(this, _data);
	};

	var updateRow = P.CL_tableUpdateRow;
	P.CL_tableUpdateRow = function (_data)
	{
		H.onUpdate(_data);
		updateRow.call(this, _data);
	};

	var addFragment = P.CL_addFragment;
	P.CL_addFragment = function (_data)
	{
		H.setRound(_data.Round);
		addFragment.call(this, _data);
		H.changed();
	};

	// The log drops its oldest line for a new one: keep it
	var keepFirst = function (_module, _function)
	{
		var first = _module.mCLLinesContainer ? _module.mCLLinesContainer.children(":first") : $();
		var result = _function();
		if (first.length !== 0 && first.parent().length === 0)
		{
			H.archive(first);
		}
		return result;
	};

	var getLine = P.CL_getLine;
	P.CL_getLine = function (_eventID)
	{
		var self = this;
		var line = keepFirst(this, function () { return getLine.call(self, _eventID); });
		if (line.attr("data-cl-round") === undefined)
		{
			line.attr("data-cl-round", H.Round);
		}
		return line;
	};

	var log = P.log;
	P.log = function (_text)
	{
		var self = this;
		keepFirst(this, function () { log.call(self, _text); });
		H.changed();
	};

	var logToReport = P.CL_logToReport;
	P.CL_logToReport = function (_text)
	{
		var self = this;
		keepFirst(this, function () { logToReport.call(self, _text); });
		H.changed();
	};

	var createEntry = P.createEventLogEntryDIV;
	P.createEventLogEntryDIV = function (_text)
	{
		var entry = createEntry.call(this, _text);
		if (entry !== null)
		{
			entry.attr("data-cl-round", H.Round);
		}
		return entry;
	};

	var keepAll = function (_module)
	{
		if (_module.mCLLinesContainer)
		{
			_module.mCLLinesContainer.children().each(function () { H.archive($(this)); });
		}
	};

	var clear = P.clear;
	P.clear = function ()
	{
		keepAll(this);
		clear.call(this);
	};

	// The button that opens the window: below the arrow that opens the log
	var createDIV = P.createDIV;
	P.createDIV = function (_parentDiv)
	{
		createDIV.call(this, _parentDiv);
		H.Log = this;
		var layout = $('<div class="cl-report-open-button"></div>');
		this.ExpandButton.parent().append(layout);
		this.mCLReportButton = layout.createImageButton(Path.GFX + "ui/icons/papers.png", function ()
		{
			CompactLog.callReport("onOpenPressed");
		}, '', 6);
		this.mCLReportButton.bindTooltip({ contentType: 'msu-generic', modId: CompactLog.ModID, elementId: "Report.open" });
	};

	var destroyDIV = P.destroyDIV;
	P.destroyDIV = function ()
	{
		keepAll(this);
		H.Log = null;
		if (this.mCLReportButton)
		{
			this.mCLReportButton.unbindTooltip();
			this.mCLReportButton.parent().remove();
			this.mCLReportButton = null;
		}
		destroyDIV.call(this);
	};

	// The screen after the battle: the same window, behind a button next to "Continue"
	if (typeof TacticalCombatResultScreen === "undefined")
	{
		return;
	}
	var R = TacticalCombatResultScreen.prototype;
	var createResult = R.createDIV;
	R.createDIV = function (_parentDiv)
	{
		createResult.call(this, _parentDiv);
		var layout = $('<div class="cl-report-result-button"></div>');
		this.mDialogContainer.findDialogFooterContainer().append(layout);
		layout.createTextButton("Battle Report", function ()
		{
			CompactLog.callReport("onOpenPressed");
		}, '', 1);
		this.mCLReportLayout = layout;
	};

	var showResult = R.show;
	R.show = function (_data)
	{
		if (this.mCLReportLayout)
		{
			this.mCLReportLayout.css("display", H.Uses.length !== 0 ? "block" : "none");
		}
		showResult.call(this, _data);
	};
})();

// ---------------------------------------------------------------- a long list of which only the visible part exists

// _draw(block element, items) draws 20 items at a time; a block outside of the view is an empty box of the same height
CompactLog.BlockList = function (_scroll, _draw)
{
	this.mScroll = _scroll;
	this.mDraw = _draw;
	this.mBlocks = [];
	var self = this;
	_scroll.on("scroll", function () { self.update(); });
};

CompactLog.BlockList.prototype.set = function (_items, _itemHeight)
{
	this.mScroll.empty();
	this.mBlocks = [];
	var rem = parseFloat(window.getComputedStyle(document.documentElement).fontSize) || 10;
	for (var i = 0; i < _items.length; i += 20)
	{
		var items = _items.slice(i, i + 20);
		var block = { items: items, element: $('<div class="cl-report-block"></div>'), height: items.length * _itemHeight * rem, isDrawn: false };
		block.element.height(block.height);
		this.mScroll.append(block.element);
		this.mBlocks.push(block);
	}
};

CompactLog.BlockList.prototype.update = function ()
{
	var scroll = this.mScroll[0];
	var view = scroll.clientHeight || 600;
	var top = scroll.scrollTop;
	var y = 0;
	for (var i = 0; i < this.mBlocks.length; ++i)
	{
		var block = this.mBlocks[i];
		var isNear = y + block.height > top - view && y < top + 2 * view;
		if (isNear && !block.isDrawn)
		{
			block.isDrawn = true;
			block.element.css("height", "auto");
			this.mDraw(block.element, block.items);
			var height = block.element.outerHeight() || block.height;
			if (y + block.height <= top && height !== block.height)
			{
				top += height - block.height;	// what is in view stays where it is
				scroll.scrollTop = top;
			}
			block.height = height;
		}
		else if (!isNear && block.isDrawn)
		{
			block.isDrawn = false;
			block.height = block.element.outerHeight() || block.height;
			block.element.empty().height(block.height);
		}
		y += block.height;
	}
};

CompactLog.BlockList.prototype.scrollTo = function (_top)
{
	this.mScroll[0].scrollTop = _top;
	this.update();
};

CompactLog.BlockList.prototype.scrollToEnd = function ()
{
	for (var i = 0; i < 3; ++i)		// the heights are only known once drawn
	{
		this.scrollTo(this.mScroll[0].scrollHeight);
	}
};

CompactLog.BlockList.prototype.isAtEnd = function ()
{
	var scroll = this.mScroll[0];
	return scroll.scrollHeight - scroll.scrollTop - scroll.clientHeight < 30;
};

// ---------------------------------------------------------------- the window

var CompactLogReport = function ()
{
	MSUUIScreen.call(this);
	this.mID = "CompactLogReport";
	this.mTab = "table";
	this.mFilter = { table: "all", text: "all" };
	this.mSide = "all";
	this.mSearch = "";
	this.mSort = { key: "dealtHP", isDown: true };
	this.mIsShown = false;
	this.mPortraits = null;	// entity ID -> current picture of everyone still there, sent when the window opens
	this.mCompany = null;	// the experience and permanent injuries of your men, sent when the window opens
	this.mStartAtEnd = true;
	this.mRefreshTimer = null;
};

CompactLogReport.prototype = Object.create(MSUUIScreen.prototype);
Object.defineProperty(CompactLogReport.prototype, 'constructor', {
	value: CompactLogReport,
	enumerable: false,
	writable: true
});

CompactLogReport.Tabs = [
	{ id: "table", label: "Table" },
	{ id: "text", label: "Text" },
	{ id: "summary", label: "Summary" }
];

CompactLogReport.Filters = {
	table: [
		{ id: "all", label: "All" },
		{ id: "attacks", label: "Attacks", test: function (_row) { return _row.state === "hit" || _row.state === "miss" || _row.state === "shield"; } },
		{ id: "damage", label: "Damage", test: function (_row) { return _row.hits.length !== 0; } },
		{ id: "status", label: "Status", test: function (_row) { return _row.effects.length !== 0 || _row.morale !== null; } },
		{ id: "kills", label: "Kills", test: function (_row) { return _row.hits.some(function (h) { return h.IsDead; }); } }
	],
	text: [
		{ id: "all", label: "All" },
		{ id: "attacks", label: "Attacks", classes: ".cl-cat-hit, .cl-cat-miss" },
		{ id: "skills", label: "Skills", classes: ".cl-cat-skill" },
		{ id: "morale", label: "Morale", classes: ".cl-cat-morale" },
		{ id: "other", label: "Other", classes: ".cl-cat-other" }
	],
	summary: []
};

CompactLogReport.Sides = [
	{ id: "all", label: "Everyone" },
	{ id: "ally", label: "Your side" },
	{ id: "enemy", label: "Enemies" }
];

CompactLogReport.Columns = {
	table: [
		{ cls: "cl-r-turn", label: "Turn" },
		{ cls: "cl-r-user", label: "Attacker" },
		{ cls: "cl-r-target", label: "Defender" },
		{ cls: "cl-r-ability", label: "Ability" },
		{ cls: "cl-r-roll", label: "Roll / Chance" },
		{ cls: "cl-r-result", label: "Result" },
		{ cls: "cl-r-armor", label: "Armor Dmg" },
		{ cls: "cl-r-hp", label: "HP Dmg" },
		{ cls: "cl-r-effects", label: "Status / Effects" }
	],
	summary: [
		{ cls: "cl-r-name", label: "Character", key: "name" },
		{ cls: "cl-r-count", label: "Attacks", key: "attacks" },
		{ cls: "cl-r-number", label: "Hits", key: "rate" },
		{ cls: "cl-r-number", label: "Expected", key: "expectedRate", tooltip: "expected" },
		{ cls: "cl-r-number", label: "HP dealt", key: "dealtHP", tooltip: "dealt" },
		{ cls: "cl-r-number", label: "Armor dealt", key: "dealtArmor", tooltip: "dealt" },
		{ cls: "cl-r-number", label: "HP taken", key: "takenHP", tooltip: "taken" },
		{ cls: "cl-r-number", label: "Armor taken", key: "takenArmor", tooltip: "taken" },
		{ cls: "cl-r-count", label: "Kills", key: "kills" },
		{ cls: "cl-r-xp", label: "XP", key: "xp", tooltip: "xp" },
		{ cls: "cl-r-injuries", label: "Injuries", key: "injuryCount", tooltip: "injuries" }
	]
};

CompactLog.callReport = function (_function, _value)
{
	var handle = Screens.CompactLogReport.mSQHandle;
	if (handle !== null && handle !== undefined)
	{
		SQ.call(handle, _function, _value === undefined ? null : _value);
	}
};

CompactLogReport.prototype.createDIV = function (_parentDiv)
{
	var self = this;
	this.mContainer = $('<div class="cl-report ui-control dialog-modal-background display-none opacity-none"></div>');
	_parentDiv.append(this.mContainer);
	var frame = $('<div class="cl-report-window"><div class="cl-report-top"></div><div class="cl-report-bottom"></div></div>');
	this.mContainer.append(frame);
	this.mFrame = frame;

	frame.append($('<div class="cl-report-title title-font-very-big font-bold font-bottom-shadow font-color-title">Battle Report</div>'));
	var close = $('<div class="cl-report-close"><span></span><span></span></div>');
	close.click(function () { CompactLog.callReport("onClosePressed"); });
	frame.append(close);

	var tabs = $('<div class="cl-report-tabs"></div>');
	CompactLogReport.Tabs.forEach(function (_tab)
	{
		tabs.append(self.createButton(_tab, "cl-report-tab title-font-normal", function () { self.setTab(_tab.id); }));
	});
	frame.append(tabs);
	this.mTabs = tabs;

	var page = $('<div class="cl-report-page"></div>');
	frame.append(page);
	this.mHeader = $('<div class="cl-report-header"></div>');
	this.mScroll = $('<div class="cl-report-scroll text-font-small font-color-ink"></div>');
	this.mEmpty = $('<div class="cl-report-empty text-font-medium"></div>');
	page.append(this.mHeader, this.mScroll, this.mEmpty);
	this.mScroll.on("mousewheel wheel", function (_event) { _event.stopPropagation(); });
	this.mList = new CompactLog.BlockList(this.mScroll, function (_element, _items) { self.drawBlock(_element, _items); });

	// The log's folded morale checks open here too. The lines are copies, so the original remembers it.
	this.mScroll.on("click", ".cl-morale-summary", function ()
	{
		var line = $(this).closest(".cl-entry");
		line.toggleClass("is-morale-collapsed");
		line.data("clSource").toggleClass("is-morale-collapsed", line.hasClass("is-morale-collapsed"));
	});

	var footer = $('<div class="cl-report-footer"></div>');
	frame.append(footer);
	this.mFilterRow = $('<div class="cl-report-filters"></div>');
	this.mSideRow = $('<div class="cl-report-sides"></div>');
	CompactLogReport.Sides.forEach(function (_side)
	{
		var button = self.createButton(_side, "cl-report-filter", function ()
		{
			self.mSide = _side.id;
			self.refresh(true);
		});
		button.bindTooltip({ contentType: 'msu-generic', modId: CompactLog.ModID, elementId: "Report.side" });
		self.mSideRow.append(button);
	});
	this.mInput = $('<input type="text" class="cl-report-search" placeholder="Search"/>');
	footer.append(this.mFilterRow, this.mSideRow, this.mInput);
	this.bindSearch();

	CompactLog.History.Listener = function () { self.onHistoryChanged(); };
};

CompactLogReport.prototype.destroyDIV = function ()
{
	CompactLog.History.Listener = null;
	clearTimeout(this.mRefreshTimer);
	this.mIsShown = false;
	this.mSideRow.children().unbindTooltip();
	this.mHeader.find("th.has-tooltip").unbindTooltip();
	MSUUIScreen.prototype.destroyDIV.call(this);
};

CompactLogReport.prototype.createButton = function (_entry, _classes, _callback)
{
	var button = $('<div class="' + _classes + '" data-id="' + _entry.id + '"></div>').text(_entry.label);
	button.click(_callback);
	return button;
};

CompactLogReport.prototype.bindSearch = function ()
{
	var self = this;
	this.mInput.on("focus", function () { CompactLog.callReport("onSearchFocus", true); });
	this.mInput.on("blur", function ()
	{
		// A little later: the key that ended the typing must not reach the game, or Escape would close the window too
		setTimeout(function () { CompactLog.callReport("onSearchFocus", false); }, 150);
	});
	this.mInput.on("input keyup", function (_event)
	{
		if (_event.which === 27)
		{
			self.mInput.val("");
		}
		if (_event.which === 27 || _event.which === 13)
		{
			self.mInput.blur();
		}
		var search = self.mInput.val().trim().toLowerCase();
		if (search !== self.mSearch)
		{
			self.mSearch = search;
			self.refresh(true);
		}
	});
};

CompactLogReport.prototype.show = function (_data)
{
	// During the battle the last moments matter; after it, the story from the start
	this.mIsShown = true;
	this.mStartAtEnd = !_data || _data.IsInBattle === true;
	this.mPortraits = _data && _data.Portraits ? _data.Portraits : null;
	this.mCompany = _data && _data.Company ? _data.Company : null;
	this.mInput.val("");
	this.mSearch = "";
	this.mContainer.removeClass('display-none').addClass('display-block');	// the heights are measured while drawing
	this.fit();
	this.setTab(this.mTab);
	MSUUIScreen.prototype.show.call(this);
};

// Most of the screen, with some of the battlefield around it. Where even the smallest size does not fit (a large UI scale
// on a small screen), the whole window is drawn smaller instead.
CompactLogReport.prototype.fit = function ()
{
	var width = this.mContainer.width(), height = this.mContainer.height();
	if (!width || !height)
	{
		return;
	}
	var rem = parseFloat(window.getComputedStyle(document.documentElement).fontSize) || 10;
	var w = Math.round(Math.max(122 * rem, Math.min(width * 0.74, 220 * rem)));
	var h = Math.round(Math.max(76.8 * rem, height * 0.8));
	var scale = Math.min(1, width / w, height / h);
	var transform = scale < 1 ? "scale(" + scale.toFixed(4) + ")" : "none";
	this.mFrame.css({ width: w, height: h, left: Math.round((width - w) / 2), top: Math.round((height - h) / 2), "-webkit-transform": transform, transform: transform });
};

CompactLogReport.prototype.hide = function ()
{
	this.mIsShown = false;
	this.mInput.blur();
	MSUUIScreen.prototype.hide.call(this);
};

CompactLogReport.prototype.onHide = function ()
{
	var self = this;
	setTimeout(function ()
	{
		if (!self.mIsShown && self.mContainer !== null)
		{
			self.mList.set([], 1);	// the portraits are live pictures: none of them while the window is closed
		}
	}, 600);
};

CompactLogReport.prototype.onHistoryChanged = function ()
{
	if (!this.mIsShown)
	{
		return;
	}
	var self = this;
	clearTimeout(this.mRefreshTimer);
	this.mRefreshTimer = setTimeout(function ()
	{
		if (self.mIsShown)
		{
			self.refresh(false);
		}
	}, 200);
};

CompactLogReport.prototype.setTab = function (_tab)
{
	var self = this;
	this.mTab = _tab;
	CompactLogReport.Tabs.forEach(function (t) { self.mContainer.toggleClass("is-" + t.id, t.id === _tab); });
	this.mTabs.children().each(function () { $(this).toggleClass("is-active", $(this).attr("data-id") === _tab); });

	this.mFilterRow.empty();
	CompactLogReport.Filters[_tab].forEach(function (_filter)
	{
		self.mFilterRow.append(self.createButton(_filter, "cl-report-filter", function ()
		{
			self.mFilter[_tab] = _filter.id;
			self.refresh(true);
		}));
	});
	this.drawHeader();
	this.refresh(true);
};

CompactLogReport.prototype.drawHeader = function ()
{
	var self = this;
	this.mHeader.find("th.has-tooltip").unbindTooltip();
	this.mHeader.empty();
	var columns = CompactLogReport.Columns[this.mTab];
	if (!columns)
	{
		return;
	}
	var table = this.createTable();
	var row = $('<tr></tr>');
	columns.forEach(function (_column)
	{
		var cell = $('<th class="title-font-small ' + _column.cls + '"></th>').text(_column.label);
		if (_column.key)
		{
			cell.addClass("is-sortable").attr("data-key", _column.key);
			cell.click(function ()
			{
				self.mSort = { key: _column.key, isDown: self.mSort.key === _column.key ? !self.mSort.isDown : _column.key !== "name" };
				self.refresh(true);
			});
		}
		if (_column.tooltip)
		{
			cell.addClass("has-tooltip").bindTooltip({ contentType: 'msu-generic', modId: CompactLog.ModID, elementId: "Report." + _column.tooltip });
		}
		row.append(cell);
	});
	this.mHeader.append(table.append(row));
};

CompactLogReport.prototype.createTable = function ()
{
	var table = $('<table class="cl-report-table"></table>');
	var group = $('<colgroup></colgroup>');
	CompactLogReport.Columns[this.mTab].forEach(function (_column) { group.append($('<col class="' + _column.cls + '"/>')); });
	return table.append(group);
};

// _isNewView: other lines than before are shown, so the place in the list means nothing
CompactLogReport.prototype.refresh = function (_isNewView)
{
	var self = this;
	var H = CompactLog.History;
	var mark = function (_row, _id) { _row.children().each(function () { $(this).toggleClass("is-active", $(this).attr("data-id") === _id); }); };
	mark(this.mSideRow, this.mSide);
	mark(this.mFilterRow, this.mFilter[this.mTab]);

	var top = this.mScroll[0].scrollTop;
	var isAtEnd = this.mList.isAtEnd();
	var items = this.mTab === "table" ? this.getTableItems() : this.mTab === "text" ? this.getTextItems() : [];
	this.mList.set(items, this.mTab === "table" ? 4.6 : 2.2);
	var isEmpty = items.length === 0;
	if (this.mTab === "summary")
	{
		isEmpty = !this.drawSummary();
		this.mHeader.find("th").each(function ()
		{
			var isSorted = $(this).attr("data-key") === self.mSort.key;
			$(this).toggleClass("is-sorted", isSorted).toggleClass("is-up", isSorted && !self.mSort.isDown);
		});
	}
	var hasAny = H.Uses.length !== 0 || H.Lines.length !== 0 || (H.Log !== null && H.Log.mCLLinesContainer.children().length !== 0);
	this.mEmpty.text(hasAny ? "Nothing matches." : "Nothing has happened yet.").css("display", isEmpty ? "block" : "none");

	if (this.mTab === "summary")
	{
		this.mScroll[0].scrollTop = _isNewView ? 0 : top;
	}
	else if (_isNewView ? this.mStartAtEnd : isAtEnd)
	{
		this.mList.scrollToEnd();
	}
	else
	{
		this.mList.scrollTo(_isNewView ? 0 : top);
	}
};

// Shows the search's matches in what was just drawn
CompactLogReport.prototype.markSearch = function (_elements)
{
	if (this.mSearch)
	{
		var search = this.mSearch;
		_elements.each(function () { CompactLog.mark(this, search); });
	}
};

// ---------------------------------------------------------------- the window: table

// The text someone can search a row by
CompactLogReport.prototype.getSearchText = function (_row)
{
	if (_row.hay === null)
	{
		var cells = this.createRow(_row, true).children();
		_row.hay = cells.map(function () { return $(this).text(); }).get().join(" | ").toLowerCase();
	}
	return _row.hay;
};

CompactLogReport.prototype.getTableItems = function ()
{
	var self = this;
	var filter = CompactLogReport.Filters.table.filter(function (f) { return f.id === self.mFilter.table; })[0];
	var items = [];
	var round = null;
	CompactLog.History.Uses.forEach(function (_use)
	{
		if (self.mSide !== "all" && _use.side !== self.mSide)
		{
			return;
		}
		var isFirst = true;
		_use.rows.forEach(function (_row)
		{
			if ((filter.test && !filter.test(_row)) || (self.mSearch && self.getSearchText(_row).indexOf(self.mSearch) === -1))
			{
				return;
			}
			if (_use.round !== round)
			{
				round = _use.round;
				items.push({ round: round });
			}
			items.push({ row: _row, isFirst: isFirst });
			isFirst = false;
		});
	});
	return items;
};

CompactLogReport.prototype.drawBlock = function (_element, _items)
{
	var self = this;
	if (this.mTab === "text")
	{
		_items.forEach(function (_item)
		{
			if (_item.round !== undefined)
			{
				_element.append(self.createDivider(_item.round));
				return;
			}
			var line = _item.line.clone().data("clSource", _item.line);
			_element.append(line);
			self.markSearch(line);
			line.toggleClass("cl-morale-found", line.find(".cl-morale .cl-hl").length !== 0);
		});
		return;
	}
	var table = this.createTable();
	_items.forEach(function (_item)
	{
		if (_item.round !== undefined)
		{
			var cell = $('<td colspan="' + CompactLogReport.Columns.table.length + '"></td>').append(self.createDivider(_item.round));
			table.append($('<tr class="cl-report-round-row"></tr>').append(cell));
			return;
		}
		var row = self.createRow(_item.row, _item.isFirst);
		table.append(row);
		self.markSearch(row.children());
	});
	_element.append(table);
};

CompactLogReport.prototype.createDivider = function (_round)
{
	return $('<div class="cl-report-round title-font-small"></div>').text("Round " + _round);
};

// A skull for the dead, whose pictures the game drops. Someone who is gone for another reason (fled) gets their initials.
CompactLogReport.prototype.createPortrait = function (_entity)
{
	var H = CompactLog.History;
	var current = this.mPortraits ? this.mPortraits[_entity.ID] : undefined;
	var isDead = H.Dead[_entity.ID] === true;
	var isGone = !isDead && this.mPortraits !== null && current === undefined && _entity.Side !== "ally";
	var shown = $.extend({}, _entity, { PortraitPath: current || H.Portraits[_entity.ID] || _entity.PortraitPath });
	if (isDead || isGone)
	{
		$.extend(shown, { PortraitPath: CompactLog.SkullPath, PortraitOffsetX: 0, PortraitOffsetY: 0 });
	}
	var node = TacticalScreenTopbarEventLogModule.prototype.CL_buildPortraitNode.call(null, shown);
	var frame = node.hasClass("cl-portrait") ? node : node.find(".cl-portrait");
	if (isDead)
	{
		frame.addClass("is-dead");
	}
	else if (isGone)
	{
		frame.empty().addClass("is-fallback").text((_entity.PlainName || "?").substring(0, 3));
	}
	return node;
};

// Portrait, name and, for your own, the background
CompactLogReport.prototype.createPerson = function (_entity)
{
	if (!_entity)
	{
		return $('<span class="cl-muted">\u2014</span>');
	}
	var person = $('<div class="cl-report-person"></div>');
	var portrait = this.createPortrait(_entity);
	var picture = $('<div class="cl-report-picture"></div>').append(portrait);
	var name = $('<div class="cl-report-name"></div>').html(CompactLog.parseBBCode(_entity.Name || _entity.PlainName));
	if (_entity.Background)
	{
		name.append($('<div class="cl-muted cl-report-note"></div>').text(_entity.Background));
	}
	return person.append(picture, name);
};

CompactLogReport.prototype.getResult = function (_row)
{
	var hits = _row.hits;
	var pick = function (_test) { return hits.filter(_test)[0]; };
	var dead = pick(function (h) { return h.IsDead; });
	if (dead !== undefined)
	{
		return { text: dead.ResultText, cls: dead.IsStruckDown ? "is-down" : "is-kill" };
	}
	if (_row.state === "effect")
	{
		return { text: "Effect", cls: "is-miss" };
	}
	var head = pick(function (h) { return h.IsHead; });
	if (head !== undefined)
	{
		return { text: head.ResultText, cls: "is-head" };
	}
	if (_row.state === "hit" || hits.length !== 0)
	{
		return { text: hits.length !== 0 ? hits[0].ResultText : "Hit", cls: "is-hit" };
	}
	if (_row.state === "shield")
	{
		return { text: "Shield", cls: "is-shield" };
	}
	if (_row.state === "miss")
	{
		return { text: "Miss", cls: "is-miss" };
	}
	return { text: "Used", cls: "is-used" };
};

// _isFirst: the first row shown of a skill use names the user and the skill
CompactLogReport.prototype.createRow = function (_row, _isFirst)
{
	var use = _row.use;
	var bb = function (_text) { return CompactLog.parseBBCode(_text); };
	var dash = function () { return $('<span class="cl-muted">\u2014</span>'); };
	var tr = $('<tr class="' + (_isFirst ? "is-first" : "is-more") + (use.side ? " is-" + use.side : "") + '"></tr>');
	var cell = function (_class)
	{
		var td = $('<td class="' + _class + '"></td>');
		tr.append(td);
		return td;
	};

	var turn = cell("cl-r-turn"), user = cell("cl-r-user"), target = cell("cl-r-target"), ability = cell("cl-r-ability");
	if (_isFirst)
	{
		turn.text(use.round + "." + use.index);
		user.append(use.user || _row.state === "effect" ? this.createPerson(use.user) : $('<span class="cl-muted">Unseen</span>'));
		if (use.ability)
		{
			var icon = $('<div class="cl-report-skill"></div>').html(bb(use.ability.Icon));
			var name = $('<div class="cl-report-name"></div>').html(bb(use.ability.Name || use.ability.PlainName));
			if (use.ability.Weapon)
			{
				name.append($('<div class="cl-muted cl-report-note"></div>').text(use.ability.Weapon));
			}
			ability.append($('<div class="cl-report-person"></div>').append(icon, name));
		}
		else
		{
			ability.append(dash());
		}
	}

	if (_row.target)
	{
		target.append(this.createPerson(_row.target));
		if (_row.isAstray)
		{
			target.find(".cl-report-name").append($('<div class="cl-report-note cl-report-stray">stray shot</div>'));
		}
	}
	else
	{
		target.append(_row.isSelf ? $('<span class="cl-muted">Self</span>') : dash());
	}

	var roll = cell("cl-r-roll");
	if (_row.chanceText)
	{
		roll.html((_row.roll !== null ? _row.roll + " / " : "") + bb(_row.chanceText));
	}
	else
	{
		roll.append(dash());
	}

	var result = this.getResult(_row);
	cell("cl-r-result").append($('<span class="cl-report-result title-font-small ' + result.cls + '"></span>').html(bb(result.text)));

	// What each of them lost: "-14 (96/110)". Someone other than the target is named.
	var damage = function (_cell, _text, _left, _max)
	{
		var isAny = false;
		_row.hits.forEach(function (_hit)
		{
			if (!_hit[_text])
			{
				return;
			}
			isAny = true;
			var line = $('<div></div>');
			if (_hit.Entity && (!_row.target || _hit.Entity.ID !== _row.target.ID))
			{
				line.append($('<div class="cl-muted cl-report-note"></div>').text(_hit.Entity.PlainName));
			}
			line.append($('<span class="cl-report-value"></span>').html(bb(_hit[_text])));
			if (typeof _hit[_left] === "number" && typeof _hit[_max] === "number")
			{
				line.append($('<div class="cl-muted cl-report-note"></div>').text("(" + _hit[_left] + "/" + _hit[_max] + ")"));
			}
			_cell.append(line);
		});
		if (!isAny)
		{
			_cell.append(dash());
		}
	};
	damage(cell("cl-r-armor"), "ArmorText", "ArmorLeft", "ArmorMax");
	damage(cell("cl-r-hp"), "HPText", "HPLeft", "HPMax");

	var effects = cell("cl-r-effects");
	var expectedID = _row.target ? _row.target.ID : use.user ? use.user.ID : null;
	var add = function (_text, _entity, _class)
	{
		var line = $('<div class="' + (_class || "") + '"></div>').html(bb(_text));
		if (_entity && _entity.ID !== expectedID)
		{
			line.prepend($('<span class="cl-muted"></span>').text(_entity.PlainName + ": "));
		}
		effects.append(line);
	};
	_row.hits.forEach(function (_hit)
	{
		if (_hit.IsDead && _hit.DeathText && _hit.DeathText !== "Killed" && !_hit.IsStruckDown)
		{
			add(_hit.DeathText, _hit.Entity, "cl-report-death");
		}
	});
	_row.effects.forEach(function (_effect) { add(_effect.Text, _effect.Entity); });
	if (_row.morale !== null)
	{
		add(_row.morale.Text, _row.morale.Entity);
	}
	if (effects.children().length === 0)
	{
		effects.append(dash());
	}
	return tr;
};

// ---------------------------------------------------------------- the window: text

CompactLogReport.prototype.getTextItems = function ()
{
	var self = this;
	var H = CompactLog.History;
	var filter = CompactLogReport.Filters.text.filter(function (f) { return f.id === self.mFilter.text; })[0];
	var lines = H.Lines.slice();
	if (H.Log !== null)
	{
		H.Log.mCLLinesContainer.children().each(function () { lines.push(H.copyLine($(this))); });
	}
	var items = [];
	var round = null;
	lines.forEach(function (_line)
	{
		if ((filter.classes && !_line.is(filter.classes)) || (self.mSide !== "all" && !_line.hasClass("cl-side-" + self.mSide)))
		{
			return;
		}
		if (self.mSearch && _line.text().toLowerCase().indexOf(self.mSearch) === -1)
		{
			return;
		}
		var lineRound = _line.attr("data-cl-round") || "1";
		if (lineRound !== round)
		{
			round = lineRound;
			items.push({ round: round });
		}
		items.push({ line: _line });
	});
	return items;
};

// ---------------------------------------------------------------- the window: summary

// Returns false if there is no one to show
CompactLogReport.prototype.drawSummary = function ()
{
	var self = this;
	var sort = this.mSort;
	var people = CompactLog.History.getSummary(this.mCompany);
	people.forEach(function (p)
	{
		p.name = p.entity.PlainName;
		p.rate = p.rolled !== 0 ? p.hits / p.rolled : -1;
		p.expectedRate = p.rolled !== 0 ? p.expected / p.rolled : -1;
		p.injuryCount = p.injuries.length;
	});
	var isAny = false;
	[{ id: "ally", label: "Your side" }, { id: "enemy", label: "Enemies" }].forEach(function (_side)
	{
		if (self.mSide !== "all" && self.mSide !== _side.id)
		{
			return;
		}
		var members = people.filter(function (p)
		{
			return (p.side === "ally" ? "ally" : "enemy") === _side.id && (!self.mSearch || (p.name + " " + (p.entity.Background || "")).toLowerCase().indexOf(self.mSearch) !== -1);
		});
		if (members.length === 0)
		{
			return;
		}
		isAny = true;
		members.sort(function (a, b)
		{
			var x = a[sort.key], y = b[sort.key];
			var order = x < y ? -1 : x > y ? 1 : 0;
			return (sort.isDown ? -order : order) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
		});
		self.mScroll.append($('<div class="cl-report-round title-font-small"></div>').text(_side.label));
		var table = self.createTable();
		members.forEach(function (p)
		{
			var row = self.createSummaryRow(p);
			table.append(row);
			self.markSearch(row.children(":first"));
		});
		if (members.length > 1)
		{
			var total = { entity: null, name: "Total" };
			["attacks", "rolled", "hits", "expected", "dealtHP", "dealtArmor", "takenHP", "takenArmor", "kills", "xp", "injuryCount"].forEach(function (_key)
			{
				total[_key] = members.reduce(function (_sum, p) { return _sum + p[_key]; }, 0);
			});
			table.append(self.createSummaryRow(total).addClass("is-total"));
		}
		self.mScroll.append(table);
	});
	return isAny;
};

// The experience gained, on a bar from the level someone had to the next one
CompactLogReport.prototype.createXPCell = function (_person)
{
	var cell = $('<td class="cl-r-xp"></td>');
	var bar = _person.xpBar;
	if (!bar || bar.End <= bar.Start)
	{
		return cell.text(_person.xp || "\u2014").toggleClass("cl-muted", !_person.xp);
	}
	var place = function (_xp) { return Math.max(0, Math.min(100, 100 * (_xp - bar.Start) / (bar.End - bar.Start))); };
	var before = place(bar.Before), after = place(bar.After);
	if (_person.xp > 0 && after - before < 2)
	{
		before = Math.min(before, 98);	// a small gain still has to be seen
		after = before + 2;
	}
	var node = $('<div class="cl-report-xp"></div>');
	node.append($('<div class="cl-xp-before"></div>').css("width", before + "%"));
	node.append($('<div class="cl-xp-gained"></div>').css({ left: before + "%", width: (after - before) + "%" }));
	bar.LevelUps.forEach(function (_xp) { node.append($('<div class="cl-xp-level"></div>').css("left", place(_xp) + "%")); });
	node.append($('<div class="cl-xp-text"></div>').text(_person.xp > 0 ? "+" + _person.xp : "\u2014"));
	return cell.append(node);
};

CompactLogReport.prototype.createSummaryRow = function (_person)
{
	var row = $('<tr class="is-first"></tr>');
	var name = $('<td class="cl-r-name"></td>');
	if (_person.entity)
	{
		name.append(this.createPerson(_person.entity));
		if (_person.isDead)
		{
			name.find(".cl-report-name").append($('<div class="cl-report-note ' + (_person.isStruckDown ? "cl-report-down" : "cl-report-death") + '"></div>').text(_person.isStruckDown ? "Struck down" : "Dead"));
		}
	}
	else
	{
		name.text(_person.name);
	}
	row.append(name);

	var add = function (_text, _class)
	{
		row.append($('<td class="cl-r-number ' + (_class || "") + '"></td>').text(_text));
	};
	var number = function (_value) { add(_value !== 0 ? _value : "\u2014", _value !== 0 ? "" : "cl-muted"); };
	var percent = function (_part) { return Math.round(100 * _part / _person.rolled) + "%"; };
	number(_person.attacks);
	if (_person.rolled !== 0)
	{
		// Green or red only for a clear difference: at least one hit and a tenth of the attacks
		var luck = _person.hits - _person.expected;
		var isClear = Math.abs(luck) >= 1 && Math.abs(luck) >= _person.rolled * 0.1;
		add(_person.hits + " (" + percent(_person.hits) + ")", isClear ? (luck > 0 ? "is-lucky" : "is-unlucky") : "");
		add(_person.expected.toFixed(1) + " (" + percent(_person.expected) + ")");
	}
	else
	{
		add("\u2014", "cl-muted");
		add("\u2014", "cl-muted");
	}
	[_person.dealtHP, _person.dealtArmor, _person.takenHP, _person.takenArmor, _person.kills].forEach(number);
	row.append(this.createXPCell(_person));
	if (_person.injuries && _person.injuries.length !== 0)
	{
		var injuries = $('<td class="cl-r-injuries"></td>');
		_person.injuries.forEach(function (_injury) { injuries.append($('<div></div>').html(CompactLog.parseBBCode(_injury.Text))); });
		row.append(injuries);
	}
	else
	{
		row.append($('<td class="cl-r-injuries"></td>').text(_person.injuryCount || "\u2014").toggleClass("cl-muted", !_person.injuryCount));
	}
	return row;
};

registerScreen("CompactLogReport", new CompactLogReport());
