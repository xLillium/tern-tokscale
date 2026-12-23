--!strict
-- Spending over a period, or a day or month picked from its chart: the total,
-- the chart, and a ledger of where it went.

local el = require("../lib/el")
local now = require("./now")
local insight = require("../lib/insight")
local ledger = require("../lib/ledger")
local race = require("./race")
local store = require("../lib/store")

local E, icon = el.E, el.icon
local ui = tern.ui
local money = insight.money

type Row = ledger.Row
type Point = insight.Point

-- What the page shows. `pick` is the day or month it is narrowed to, `row` the
-- key of the selected line (the first without one), `open` its detail over the
-- page, `session` one line deeper. All by identity: new numbers reorder lines,
-- and midnight moves every bar.
export type Scope = {
	period: store.Period,
	pick: store.Range?,
	kind: ledger.Kind,
	row: string?,
	open: boolean,
	session: string?,
	limit: number,
}

local M = {}

M.PERIODS = {
	{ id = "today", label = "Today", said = "today" },
	{ id = "week", label = "7 days", said = "the last 7 days" },
	{ id = "month", label = "Month", said = "this month" },
	{ id = "all", label = "All", said = "all time" },
}

M.STEP = 12

function M.points(period: store.Period): { Point }
	local graph = store.graph.data
	if not graph or period == "today" then
		return {}
	end
	return el.memo("points", { graph, period, insight.date(0) }, function()
		return insight.series(graph.days, period)
	end)
end

-- The bar the pick is, or is in: a day picked from the calendar may be older
-- than any chart of days.
function M.bar(s: Scope): number?
	local pick = s.pick
	if pick then
		for i, p in M.points(s.period) do
			if pick.from >= p.range.from and pick.to <= p.range.to then
				return i
			end
		end
	end
	return nil
end

-- `Tue 22 Dec`, or `November 2026`.
local function title_of(range: store.Range): string
	local noon = insight.noon(range.from)
	return if range.from == range.to then os.date("%a", noon) .. " " .. insight.day(noon) else os.date("%B %Y", noon)
end

function M.range(s: Scope): store.Range
	return s.pick or insight.range(s.period)
end

local waiting: store.Source<{ store.Session }> = { loading = true }

function M.sessions(s: Scope): store.Source<{ store.Session }>
	if s.pick then
		return store.range_sessions(s.pick)
	end
	local source = store.sessions[s.period]
	return if source.data and source.loading and store.old(source) then waiting else source
end

function M.rows(s: Scope): { Row }?
	return ledger.rows(s.kind, M.range(s), M.sessions(s).data)
end

-- "of the last 7 days", "of Tue 22 Dec".
local function said(s: Scope): string
	if s.pick then
		return title_of(s.pick)
	end
	for _, period in M.PERIODS do
		if period.id == s.period then
			return period.said
		end
	end
	return ""
end

-- Bars, each one a button that narrows the page to it.
-- With a day picked inside a month, that month is marked but keeps its figure to itself.
local function columns(points: { Point }, pick: number?, range: store.Range): Node
	local top, best = 0, 0
	for i, p in points do
		if p.cost > top then
			top, best = p.cost, i
		end
	end
	local n = #points
	local bars: { Node } = {}
	for i, p in points do
		local on = i == pick
		local kids: { Node } = {}
		-- Every bar of a week says its cost; in longer runs the highest, the last and the picked.
		local lone = pick == nil or math.abs(i - pick) > 2
		if n <= 7 or (on and p.range.to == range.to) or (i == best and lone) or (i == n and n - best > 2 and lone) then
			table.insert(kids, E("val", money(p.cost, true)))
		end
		table.insert(kids, E("b", nil, { key = "b", min = { h = if top > 0 then p.cost / top * 0.84 else 0 } }))
		-- The picked day's name would run into a neighbour's.
		local named = n <= 13 or ((i == 1 or i % 5 == 0) and (pick == nil or math.abs(i - pick) > 1))
		table.insert(
			bars,
			el.tap(
				"col" .. (if on then " on" elseif pick then " off" elseif i == n then " now" else ""),
				"pick=" .. i,
				{ E("up", kids), E("lb", if n <= 7 and i == n then "Today" elseif named or on then p.label else "") },
				p.title .. ", " .. money(p.cost),
				{ key = "c" .. i, title = p.title .. ": " .. money(p.cost) }
			)
		)
	end
	return E(if n > 13 then "cols many" else "cols", bars, { key = "cols" })
end

local function fact(value: string, label: string): Node
	return E("fact", { E("v", value), E("l", label) })
end

local function summary(s: Scope, days: { store.Day }): Node
	local range = M.range(s)
	local total = el.memo("total", { days, range.from, range.to }, function()
		return insight.total(days, range)
	end)
	local pick = s.pick
	local words, rest, amount = "", "", ""
	if pick and pick.from == pick.to then
		local eve = insight.shift(pick.from, -1)
		local before = insight.total(days, { from = eve, to = eve }).cost
		words, rest, amount = now.compared(total.cost, { before = before, label = "vs the day before" })
	elseif pick then
		rest = insight.count(total.active_days, "active day") .. " that month"
	elseif s.period == "all" then
		rest = insight.count(total.active_days, "active day")
	else
		words, rest, amount = now.compared(total.cost, if store.hours.data then insight.change(store.hours.data, s.period) else nil)
	end
	local sessions = M.sessions(s).data
	return E("summary", {
		E("facts", {
			E("pre", {
				E("t", string.upper(string.sub(said(s), 1, 1)) .. string.sub(said(s), 2)),
				E("t quiet", "at list prices"),
			}),
			E("sum", money(total.cost)),
			E("post", { E("say", words, { tag = "b" }), E("", rest .. amount, { tag = "span" }) }),
		}),
		E("figures", {
			fact(insight.compact(total.tokens), "tokens"),
			fact(el.percent(insight.cache_rate(total)), "read from cache"),
			fact(insight.commas(total.messages), "messages"),
			fact(if sessions then insight.commas(#sessions) else "–", "sessions"),
		}),
	}, { key = "summary" })
end

local function arrow(act: string, label: string, flip: boolean, on: boolean): Node
	local mark = { if flip then E("flip", { icon("chev-r") }) else icon("chev-r") }
	if on then
		return el.tap("arrow", act, mark, label)
	end
	return E("arrow dis", mark, { aria = label, attrs = { role = "button", ["aria-disabled"] = true } })
end

-- Which day or month the page is about, and the way to the ones beside it.
-- Bars get thin on a phone: there the arrows are always out.
local function stepper(s: Scope): Node
	local pick = s.pick
	local points = M.points(s.period)
	if not pick then
		local what = if s.period == "today" then "Running total by the hour" elseif s.period == "all" then "Pick a month" else "Pick a day"
		return E("step idle", {
			arrow("step=-1", "Earlier", true, true),
			E("t quiet", what),
			arrow("step=1", "Later", false, s.period ~= "today"),
			E("hintkeys", { el.cap("←"), if s.period == "today" then E("quiet", "Earlier days") else el.cap("→") }),
		}, { key = "step" })
	end
	local day = pick.from == pick.to
	local title = if day then title_of(pick) else os.date("%b %Y", insight.noon(pick.from))
	local first = points[1] ~= nil and pick.from <= points[1].range.from
	local last = pick.to >= insight.date(0)
	return E("step", {
		arrow("step=-1", "Earlier", true, not first),
		E("t strong", title),
		arrow("step=1", "Later", false, not last),
		el.tap("more", "pick=0", {
			E("", if s.period == "week" then "Whole week" elseif s.period == "month" then "Whole month" else "All time"),
			el.cap("Esc"),
		}, "Clear the selection"),
	}, { key = "step" })
end

local function line(row: Row, i: number, on: boolean, total: number): Node
	local share = if total > 0 then row.cost / total else 0
	local when = if row.last then insight.stamp(row.last) else ""
	local trend: Node = E("trend quiet", when)
	if row.trend then
		local series: { any } = {}
		for d, v in row.trend do
			series[d] = { value = v }
		end
		trend = E("trend", { ui.node("chart", { kind = "spark", series = series, aria = "Cost over the last 14 days" }) })
	end
	return el.tap(if on then "row on" else "row", "row=" .. i, {
		E("rname", {
			icon(row.icon),
			E("rtext", { E("t nm", row.name), E("t quiet small", if row.sub ~= "" then row.sub else insight.count(row.messages, "message")) }),
		}),
		trend,
		E("tok quiet", insight.compact(row.tokens)),
		E("share", {
			E("track", if share > 0 then { E("fill", nil, { key = "f", basis = share }) } else nil),
			E("pct quiet", el.percent(share)),
		}),
		E("amt", money(row.cost)),
		E("go", { icon("chev-r") }),
	}, string.format("%s, %s", row.name, money(row.cost)), { key = "r" .. i })
end

local function table_of(s: Scope, rows: { Row }?, selected: number): Node
	local tabs: { Node } = {}
	for _, kind in ledger.KINDS do
		table.insert(
			tabs,
			el.tap(if kind.id == s.kind then "ptab on" else "ptab", "kind=" .. kind.id, { E("", kind.label) }, nil, {
				key = kind.id,
				attrs = { role = "tab", ["aria-selected"] = kind.id == s.kind },
			})
		)
	end
	table.insert(tabs, el.cap("Tab"))
	local body: { Node } = { E("pivots", tabs, { key = "tabs", attrs = { role = "tablist" } }) }
	local source = M.sessions(s)
	if not rows then
		if source.problem and not source.loading then
			table.insert(body, el.notice("warn", "No sessions right now", "Reading them failed. Refresh to try again."))
		else
			table.insert(body, ui.node("skeleton", { key = "wait", shape = "rows", rows = 6, aria = "Reading sessions" }))
		end
	elseif #rows == 0 then
		table.insert(
			body,
			el.notice(
				"calendar",
				"Nothing here",
				"No sessions recorded "
					.. (if s.pick and s.pick.from == s.pick.to then "on " elseif s.period == "today" and not s.pick then "" else "in ")
					.. said(s)
					.. "."
			)
		)
	else
		local total = 0
		for _, row in rows do
			total += row.cost
		end
		table.insert(
			body,
			E("row names", {
				E("rname", insight.count(#rows, string.sub(s.kind, 1, -2))),
				E("trend", if rows[1].trend then "Last 14 days" else "Last active"),
				E("tok", "Tokens"),
				E("share", "Share"),
				E("amt", "Cost"),
				E("go"),
			}, { key = "names", attrs = { ["aria-hidden"] = true } })
		)
		for i = 1, math.min(#rows, s.limit) do
			table.insert(body, line(rows[i], i, i == selected, total))
		end
		if #rows > s.limit then
			local rest = 0
			for i = s.limit + 1, #rows do
				rest += rows[i].cost
			end
			table.insert(
				body,
				el.tap("more rest", "show", {
					E("", string.format("%s more, %s in all", insight.commas(#rows - s.limit), money(rest))),
					el.cap("M"),
					icon("chev"),
				}, "Show more", { key = "rest" })
			)
		end
	end
	return E("table", body, { key = "table" })
end

-- Detail ---------------------------------------------------------------------

local function pair(label: string, value: string): Node
	return E("kv", { E("quiet", label), E("wrap", value) })
end

local function mix(slice: insight.Slice): Node
	local rows: { Node } = {}
	for _, part in
		{
			{ name = "Read from cache", n = slice.cache_read },
			{ name = "Written to cache", n = slice.cache_write },
			{ name = "New input", n = slice.input },
			{ name = "Output", n = slice.output },
		}
	do
		local share = if slice.tokens > 0 then part.n / slice.tokens else 0
		table.insert(
			rows,
			E("mixrow", {
				E("mrow", { E("quiet", part.name), E("t", insight.compact(part.n) .. " · " .. el.percent(share)) }),
				E("track", if share > 0 then { E("fill", nil, { basis = share }) } else nil),
			})
		)
	end
	return E("mix", { E("gname", "What the tokens were"), E("mixrows", rows) }, { key = "mix" })
end

-- The place of the selected line in `rows`; 0 when there are none.
function M.index(s: Scope, rows: { Row }?): number
	if not rows or #rows == 0 then
		return 0
	end
	for i, row in rows do
		if row.key == s.row then
			return i
		end
	end
	return 1
end

-- Lets go of what new numbers no longer have, rather than show another in its place.
function M.settle(s: Scope)
	local rows = M.rows(s)
	if not rows then
		return
	end
	local row = rows[M.index(s, rows)]
	if s.row and (not row or row.key ~= s.row) then
		s.row, s.open, s.session = nil, false, nil
	elseif row and s.session then
		for _, session in ledger.behind(row, M.sessions(s).data) do
			if session.id == s.session then
				return
			end
		end
		s.session = nil
	end
end

-- What the detail shows: the selected row, or a session opened from it.
function M.subject(s: Scope): Row?
	local rows = M.rows(s)
	local row = rows and rows[M.index(s, rows)]
	if row and s.session then
		for _, session in ledger.behind(row, M.sessions(s).data) do
			if session.id == s.session then
				return ledger.session_row(session)
			end
		end
	end
	return row
end

function M.detail(s: Scope, row: Row): { Node }
	-- Of the ledger it was opened from, so both say the same share.
	local total = 0
	for _, r in M.rows(s) or {} :: { Row } do
		total += r.cost
	end
	local facts: { Node } = {}
	local session = row.session
	if session then
		table.insert(facts, pair("Agent", insight.client_name(session.client)))
		table.insert(facts, pair("Project", session.project or "None"))
		table.insert(facts, pair(if #session.models == 1 then "Model" else "Models", row.models or "Unknown"))
		table.insert(facts, pair("Active", insight.between(session.first, session.last)))
	end
	table.insert(facts, pair("Tokens", insight.commas(row.tokens)))
	table.insert(facts, pair("Messages", insight.commas(row.messages)))
	if row.messages > 0 then
		table.insert(facts, pair("Per message", money(row.cost / row.messages)))
	end
	if row.last and not session then
		table.insert(facts, pair("Last active", insight.stamp(row.last)))
	end
	local path = if session then session.path else row.id
	local out: { Node } = {
		E("dhead", {
			icon(row.icon),
			E("rtext", { E("dname", row.name), if path and path ~= row.name then E("t quiet small wrap", path) else E("none") }),
		}, { key = "dhead" }),
		E("dsum", {
			E("sum", money(row.cost)),
			E("post", el.percent(if total > 0 then row.cost / total else 0) .. " of " .. said(s)),
		}, { key = "dsum" }),
		E("kvs", facts, { key = "kvs" }),
	}
	if row.slice then
		table.insert(out, mix(row.slice))
	end
	if not session then
		local behind = ledger.behind(row, M.sessions(s).data)
		if #behind > 0 then
			local list: { Node } = { E("gname", if #behind > 8 then "Top 8 of " .. #behind .. " sessions" else insight.count(#behind, "session")) }
			-- A session can use several models: its cost is the whole session's.
			if row.kind == "models" then
				table.insert(list, E("t quiet small wrap", "Costs are of whole sessions, other models included."))
			end
			for i = 1, math.min(8, #behind) do
				local r = ledger.session_row(behind[i])
				table.insert(
					list,
					el.tap("mini", "session=" .. i .. ":" .. r.key, {
						icon(r.icon),
						E("rtext", { E("t nm", r.name), E("t quiet small", insight.stamp(r.last :: number) .. " · " .. r.sub) }),
						E("amt", money(r.cost)),
					}, r.name .. ", " .. money(r.cost), { key = "s" .. i })
				)
			end
			table.insert(out, E("behind", list, { key = "behind" }))
		end
	end
	return out
end

-- Page -----------------------------------------------------------------------

function M.view(s: Scope): { Node }
	local tabs = {}
	for i, p in M.PERIODS do
		tabs[i] = { id = p.id, label = p.label }
	end
	local out: { Node } = {
		E("scope", {
			ui.node("tabs", { key = "period", variant = "segmented", items = tabs, active = s.period }),
			E("keys", { el.cap("1"), E("", "–", { tag = "span" }), el.cap("4") }, { attrs = { ["aria-hidden"] = true } }),
		}, { key = "scope" }),
	}
	local graph = store.graph.data
	if graph and s.period == "today" and not s.pick and store.old(store.graph) then
		table.insert(
			out,
			if store.graph.problem and not store.graph.loading
				then el.notice("warn", "No numbers for today yet", "The last scan of your session logs failed. Refresh to try again.")
				else el.notice("", "Adding up the new day", "This takes a few seconds.", true)
		)
		return out
	elseif not graph then
		table.insert(
			out,
			if store.graph.problem and not store.graph.loading
				then el.notice("warn", "No numbers right now", "The scan of your session logs failed. Refresh to try again.")
				else el.notice("", "Reading your session logs", "The first scan takes about half a minute. Later ones take seconds.", true)
		)
		return out
	end
	table.insert(out, summary(s, graph.days))
	local chart: Node? = nil
	if s.period == "today" then
		if store.hours.data then
			chart = race(store.hours.data)
		end
	else
		chart = columns(M.points(s.period), M.bar(s), M.range(s))
	end
	if chart then
		table.insert(out, E("chart", { stepper(s), chart }, { key = "chart-" .. s.period }))
	end
	local rows = M.rows(s)
	local subject = if rows and #rows > 0 then M.subject(s) else nil
	local selected = M.index(s, rows)
	table.insert(
		out,
		E("desk", {
			table_of(s, rows, selected),
			E("rail", if subject then { E("rbody", M.detail(s, subject), { key = "d-" .. subject.kind .. selected }) } else nil, { key = "rail" }),
		}, { key = "desk-" .. s.kind })
	)
	return out
end

return M
