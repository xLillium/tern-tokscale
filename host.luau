--!strict
-- The `usage` block: what your coding agents use, what it costs, and how long
-- your limits last, from the tokscale CLI.
--
-- One block can show in a wide window and on a phone at the same time, so the
-- view never asks how wide it is: `tokscale.css` lays it out by container width.

local el = require("./lib/el")
local now = require("./views/now")
local habits = require("./views/habits")
local insight = require("./lib/insight")
local ledger = require("./lib/ledger")
local limits = require("./views/limits")
local spend = require("./views/spend")
local store = require("./lib/store")

local E, icon = el.E, el.icon
local ui = tern.ui

local TICK_MS = 60 * 1000

type State = {
	page: string,
	scope: spend.Scope,
	-- The full list of limits is open.
	limits: boolean,
	-- The weekday whose hours are open, 1 = Monday.
	weekday: number?,
	-- What to bring into view after the next draw, from the page's scroller.
	seek: ("row" | "top" | "detail" | "behind")?,
	-- The session last opened from a detail, by its place in the list.
	from: number,
	stop: () -> (),
}

local PAGES = {
	{ id = "now", label = "Now", icon = "gauge", key = "n" },
	{ id = "spend", label = "Spend", icon = "chart", key = "s" },
	{ id = "habits", label = "Habits", icon = "activity", key = "h" },
}

-- Parts ----------------------------------------------------------------------

local function updated(): string
	if store.busy() then
		return "Updating"
	end
	local at = math.max(store.graph.at or 0, store.limits.at or 0)
	return if at == 0 then "Refresh" elseif at < os.time() - 86400 then insight.day(at) else os.date("%H:%M", at)
end

local function nav(s: State, thumb: boolean): { Node }
	local out: { Node } = {}
	for _, page in PAGES do
		table.insert(
			out,
			el.tap(if page.id == s.page then "tab on" else "tab", "page=" .. page.id, {
				if thumb then icon(page.icon) else E("none"),
				E("", page.label),
				if thumb then E("none") else el.cap(string.upper(page.key)),
			}, page.label, { key = page.id, attrs = { role = "tab", ["aria-selected"] = page.id == s.page } })
		)
	end
	return out
end

local function refresh(label: string, class: string): Node
	return el.tap(class, "refresh", {
		if store.busy() then ui.node("spinner", { key = "i", style = "dots" }) else icon("repeat"),
		E("", label),
		el.cap("R"),
	}, "Refresh. " .. label, { key = "refresh" })
end

-- What failed to load, and how old what is shown is.
local function troubles(s: State): { Node }
	local out: { Node } = {}
	local sources: { { name: string, source: any } } = {
		{ name = "limits", source = store.limits },
		{ name = "spending", source = store.graph },
		{ name = "hourly spending", source = store.hours },
	}
	if s.page == "now" then
		table.insert(sources, { name = "projects", source = store.sessions.today })
	elseif s.page == "spend" then
		table.insert(sources, { name = "projects and sessions", source = spend.sessions(s.scope) })
	end
	for _, item in sources do
		local name, source = item.name, item.source :: store.Source<any>
		local problem = source.problem
		if problem and source.data and not source.loading then
			local why = if problem.kind == "timeout"
				then "tokscale took too long"
				elseif problem.kind == "missing" then "tokscale is gone from this computer"
				else "tokscale reported an error"
			table.insert(
				out,
				E("trouble", {
					icon("warn"),
					E("t wrap", string.format("Couldn't update %s: %s. Showing numbers from %s.", name, why, insight.ago(source.at :: number))),
				}, { key = name, title = problem.detail, attrs = { role = "status" } })
			)
		end
	end
	return out
end

local function missing(): boolean
	local problem = store.graph.problem
	return problem ~= nil and problem.kind == "missing" and not store.graph.data and not store.graph.loading
end

local function install(): Node
	return E("install", {
		E("claim", "Tokscale isn't installed here", { tag = "h2" }),
		E("t wrap quiet", "This block reads your coding agents' own logs through the tokscale command. Install it on this computer, then refresh."),
		ui.code("npm install -g tokscale", "bash"),
		E("t wrap quiet small", "Already installed? Restart Tern so it sees the new PATH."),
		ui.button("Refresh", { icon = "repeat", keys = { "r" }, variant = "primary", actions = { click = "refresh" } }),
	}, { key = "install" })
end

local function sheet(title: string, key: string, content: { Node }, back: boolean, class: string?): Node
	return ui.node("overlay", {
		key = key,
		role = class,
		side = "right",
		size = "sm",
		modal = true,
		head = title,
		["end"] = "layer." .. key .. ".end",
		actions = { outside = "close" },
	}, {
		E("shut", {
			if back then el.tap("arrow", "back", { icon("back") }, "Back") else E("none"),
			el.tap("arrow", "close", { icon("x"), el.cap("Esc") }, "Close"),
		}, { key = "end" }),
		E("sheet", content, { key = "body" }),
	})
end

local HINTS = {
	now = { { "L", "limits" }, { "S", "spending" }, { "R", "refresh" } },
	spend = { { "←→", "pick a day" }, { "↑↓", "select" }, { "↵", "open" }, { "Tab", "group by" }, { "1–4", "period" }, { "R", "refresh" } },
	habits = { { "S", "spending" }, { "R", "refresh" } },
}

local function legend(s: State): Node
	local out: { Node } = {}
	for _, hint in HINTS[s.page] do
		table.insert(out, E("key", { el.cap(hint[1]), E("", hint[2], { tag = "span" }) }))
	end
	table.insert(out, E("t quiet end", "Estimated at list prices, not what you are billed"))
	return E("legendbar", out, { attrs = { ["aria-hidden"] = true } })
end

local function view(s: State, cx: BlockCx): BlockView
	if s.page == "spend" then
		spend.settle(s.scope)
	end
	local quotas = insight.quotas(store.limits.data or {}, store.limits.at or 0)
	local body: { Node }
	if missing() then
		body = { install() }
	elseif s.page == "spend" then
		body = spend.view(s.scope)
	elseif s.page == "habits" then
		body = habits.view()
	else
		body = now.view(quotas)
	end
	if s.page ~= "spend" or missing() then
		table.insert(body, E("t quiet small fine wrap", "Costs are estimated at list prices, not what a subscription bills you.", { key = "fine" }))
	end
	local over: Node? = nil
	if s.limits then
		over = sheet("All limits", "limits", limits.all(quotas), false)
	elseif s.page == "habits" and s.weekday and store.hours.data then
		over = sheet(habits.weekday(s.weekday), "hours", habits.hours(s.weekday), false)
	elseif s.page == "spend" and s.scope.open and store.graph.data then
		local row = spend.subject(s.scope)
		if row then
			local title = string.upper(string.sub(row.kind, 1, 1)) .. string.sub(row.kind, 2, -2)
			over = sheet(title, "detail", spend.detail(s.scope, row), s.scope.session ~= nil, "tokscale.detail")
		end
	end
	local seek = s.seek
	if seek then
		s.seek = nil
		local scroller = "main.app." .. s.page
		local desk = scroller .. ".page.desk-" .. s.scope.kind
		if seek == "top" then
			cx:frame({ { "scroll", scroller, "start" } })
		elseif seek == "behind" then
			cx:frame({ { "reveal", "layer.detail.body.behind.s" .. s.from, "nearest" } })
		elseif seek == "detail" then
			cx:frame({ { "reveal", desk .. ".rail", "start" } })
		else
			cx:frame({ { "reveal", desk .. ".table.r" .. spend.index(s.scope, spend.rows(s.scope)), "nearest" } })
		end
	end
	return {
		main = ui.col({
			E("app body", {
				E("top", {
					E("tabs", nav(s, false), { key = "tabs", attrs = { role = "tablist" } }),
					refresh(if string.match(updated(), "%d") then "Updated " .. updated() else updated(), "sync"),
				}, { key = "top" }),
				E("troubles", troubles(s), { key = "troubles" }),
				-- Each page has its own scroller, so none opens half way down.
				E("scroller", { E("page p-" .. s.page, body, { key = "page" }) }, { key = s.page }),
			}, { key = "app" }),
		}),
		dock = ui.col({
			E("app", {
				E("thumb", { E("tabs", nav(s, true), { key = "tabs", attrs = { role = "tablist" } }), refresh(updated(), "tab sync") }, { key = "thumb" }),
				legend(s),
			}, { key = "app" }),
		}),
		layer = if over then ui.col({ over }) else nil,
	}
end

-- Input ----------------------------------------------------------------------

local function want(s: State)
	if s.page == "spend" and not s.scope.pick then
		store.want_sessions(s.scope.period)
	end
end

-- Back to the top of a changed list.
local function restart(s: State)
	local scope = s.scope
	scope.row, scope.open, scope.session, scope.limit = nil, false, nil, spend.STEP
	want(s)
end

local SCROLL = { page_up = "page-up", page_down = "page-down", home = "start", ["end"] = "end", up = "line-up", down = "line-down" }

local function go(s: State, page: string)
	s.page, s.limits, s.weekday = page, false, nil
	s.scope.open, s.scope.session = false, nil
	want(s)
end

local function set_period(s: State, period: any)
	s.scope.period, s.scope.pick = period, nil
	s.seek = "top"
	restart(s)
end

local function set_pick(s: State, pick: store.Range?)
	s.scope.pick = pick
	s.seek = "top"
	restart(s)
end

-- Opens a date in the shortest period whose chart has it; older ones keep the
-- chart of months.
local function open_day(s: State, date: string)
	s.page, s.limits, s.weekday = "spend", false, nil
	s.scope.period = if date >= insight.first("week") then "week" elseif date >= insight.first("month") then "month" else "all"
	set_pick(s, { from = date, to = date })
end

local function step(s: State, by: number)
	local scope = s.scope
	local points = spend.points(scope.period)
	local bar, pick = spend.bar(scope), scope.pick
	if scope.period == "today" then
		if by < 0 then
			-- Yesterday is a bar of the week.
			open_day(s, insight.date(-1))
		end
	elseif pick and pick.from == pick.to and scope.period == "all" then
		local to = insight.shift(pick.from, by)
		if to <= insight.date(0) then
			set_pick(s, { from = to, to = to })
		end
	elseif #points > 0 then
		local i = if bar then bar + by elseif by < 0 then #points - 1 else #points
		set_pick(s, points[math.clamp(i, 1, #points)].range)
	end
end

local function set_kind(s: State, kind: any)
	s.scope.kind = kind
	restart(s)
end

local function cycle(s: State, by: number)
	for i, kind in ledger.KINDS do
		if kind.id == s.scope.kind then
			return set_kind(s, ledger.KINDS[(i - 1 + by) % #ledger.KINDS + 1].id)
		end
	end
end

-- One layer back; false when nothing was open.
local function back(s: State): boolean
	local scope = s.scope
	if s.limits then
		s.limits = false
	elseif s.weekday then
		s.weekday = nil
	elseif scope.session then
		scope.session = nil
		s.seek = "behind"
	elseif scope.open then
		scope.open = false
	elseif s.page == "spend" and scope.pick then
		set_pick(s, nil)
	else
		return false
	end
	return true
end

local function select(s: State, by: number): boolean
	local rows = spend.rows(s.scope)
	if not rows or #rows == 0 then
		return false
	end
	local scope = s.scope
	local i = math.clamp(spend.index(scope, rows) + by, 1, #rows)
	scope.row, scope.session = rows[i].key, nil
	while i > scope.limit do
		scope.limit += spend.STEP
	end
	s.seek = "row"
	return true
end

local function key(s: State, k: Key, cx: BlockCx): boolean?
	if k.ctrl or k.alt or k.meta then
		return false
	end
	local name = k.name
	if name == "escape" then
		return back(s)
	elseif name == "r" then
		store.refresh()
		return true
	elseif name == "l" then
		s.limits = not s.limits
		return true
	end
	for _, page in PAGES do
		if name == page.key then
			go(s, page.id)
			return true
		end
	end
	local way = SCROLL[name]
	local line = name == "up" or name == "down"
	if way and not s.limits and not (line and s.page == "spend") then
		cx:frame({ { "scroll", "main.app." .. s.page, way } })
		return false
	elseif s.page ~= "spend" or s.limits then
		return false
	end
	local n = tonumber(name)
	if n and spend.PERIODS[n] then
		set_period(s, spend.PERIODS[n].id)
	elseif name == "tab" then
		cycle(s, if k.shift then -1 else 1)
	elseif name == "left" or name == "right" then
		step(s, if name == "left" then -1 else 1)
	elseif name == "down" or name == "j" then
		return select(s, 1)
	elseif name == "up" or name == "k" then
		return select(s, -1)
	elseif name == "enter" then
		s.scope.open = not s.scope.open
		s.seek = if s.scope.open then "detail" else "row"
	elseif name == "m" then
		s.scope.limit += spend.STEP
	else
		return false
	end
	return true
end

local function act(s: State, name: string?, value: string)
	local scope = s.scope
	if name == "refresh" then
		store.refresh()
	elseif name == "page" then
		go(s, value)
	elseif name == "today" then
		go(s, "spend")
		set_period(s, "today")
	elseif name == "limits" then
		s.limits = true
	elseif name == "open" then
		-- A cause on the front page: the same line, in today's ledger.
		local kind, i = string.match(value, "^(%a+):(%d+)$")
		go(s, "spend")
		scope.period, scope.pick = "today", nil
		set_kind(s, kind)
		local rows = spend.rows(scope)
		local row = rows and rows[tonumber(i) :: number]
		if row then
			scope.row, scope.open = row.key, true
		end
	elseif name == "day" then
		open_day(s, value)
	elseif name == "pick" then
		local i = tonumber(value) :: number
		local point = spend.points(scope.period)[i]
		local pick = scope.pick
		local again = pick and point and pick.from == point.range.from and pick.to == point.range.to
		set_pick(s, if point and not again then point.range else nil)
	elseif name == "step" then
		step(s, tonumber(value) :: number)
	elseif name == "kind" then
		set_kind(s, value)
	elseif name == "row" then
		local rows = spend.rows(scope)
		local row = rows and rows[tonumber(value) :: number]
		if row then
			scope.row, scope.session, scope.open = row.key, nil, true
		end
	elseif name == "hours" then
		s.weekday = tonumber(value)
	elseif name == "session" then
		local i, id = string.match(value, "^(%d+):(.*)$")
		s.from = tonumber(i) :: number
		scope.session, scope.open = id, true
	elseif name == "show" then
		scope.limit += spend.STEP
	elseif name == "back" then
		scope.session = nil
		s.seek = "behind"
	elseif name == "close" then
		s.limits, s.weekday, scope.open, scope.session = false, nil, false, nil
	end
end

local usage: BlockDef<State> = {
	font = "sans",
	init = function(cx, _args, saved)
		local prefs: any = saved or {}
		local scope: spend.Scope = {
			period = "today",
			kind = "projects",
			open = false,
			limit = spend.STEP,
		}
		for _, p in spend.PERIODS do
			if p.id == prefs.period then
				scope.period = prefs.period
			end
		end
		for _, k in ledger.KINDS do
			if k.id == prefs.kind then
				scope.kind = k.id
			end
		end
		local s: State = { page = "now", scope = scope, limits = false, from = 1, stop = function() end }
		for _, page in PAGES do
			if page.id == prefs.page then
				s.page = page.id
			end
		end
		-- The front page names today's projects.
		store.want_sessions("today")
		local unsubscribe = store.subscribe(function()
			cx:render()
		end)
		want(s)
		-- Countdowns move on without new numbers, and a new day needs some.
		local timer: TimerHandle
		local date = insight.date(0)
		local function tick()
			timer = tern.timer(TICK_MS, function()
				if insight.date(0) ~= date then
					date = insight.date(0)
					store.refresh()
				end
				cx:render()
				tick()
			end)
		end
		tick()
		s.stop = function()
			timer:cancel()
			unsubscribe()
		end
		return s
	end,
	unmount = function(s)
		s.stop()
	end,
	save = function(s)
		return { page = s.page, period = s.scope.period, kind = s.scope.kind }
	end,
	view = view,
	key = key,
	event = function(s, ev)
		if ev.ev == "select" then
			set_period(s, ev.item)
		elseif ev.ev == "action" then
			act(s, ev.act, tostring(ev.value or ""))
		end
	end,
}

tern.block.define("usage", usage)
