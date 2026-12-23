--!strict
-- When the work happens: the hours of the week, and every day of the year.

local el = require("../lib/el")
local insight = require("../lib/insight")
local store = require("../lib/store")

local E = el.E
local money = insight.money

local M = {}

local SHORT = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
local LONG = { "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays", "Sundays" }
local WEEKS = 53

-- Four steps of ink. Costs spread over orders of magnitude, so steps are of
-- the square root: a quiet hour still shows beside a wild one.
local function step(v: number, top: number): number
	return if v <= 0 or top <= 0 then 0 else math.clamp(math.ceil(math.sqrt(v / top) * 4), 1, 4)
end

local function sums(grid: { { number } }): ({ number }, { number }, number)
	local days, hours, top = table.create(7, 0), table.create(24, 0), 0
	for d, row in grid do
		for h, v in row do
			days[d] += v
			hours[h] += v
			top = math.max(top, v)
		end
	end
	return days, hours, top
end

local function best(list: { number }): number
	local at = 1
	for i, v in list do
		if v > list[at] then
			at = i
		end
	end
	return at
end

local function scale(): Node
	local out: { Node } = { E("", "Less", { tag = "span" }) }
	for i = 0, 4 do
		table.insert(out, E("cell l" .. i))
	end
	table.insert(out, E("", "More", { tag = "span" }))
	return E("scale", out, { attrs = { ["aria-hidden"] = true } })
end

local function week(grid: { { number } }): Node
	local days, _, top = sums(grid)
	local now = os.date("*t")
	local today = (now.wday + 5) % 7 + 1
	local rows: { Node } = {}
	local head: { Node } = {}
	for h = 0, 23 do
		head[h + 1] = E("hx", if h % 3 == 0 then string.format("%02d", h) else "")
	end
	table.insert(rows, E("wrow heads", { E("wd"), E("wcells", head), E("wsum") }, { attrs = { ["aria-hidden"] = true } }))
	for d, row in grid do
		local cells: { Node } = {}
		for h, v in row do
			local here = d == today and h == now.hour + 1
			cells[h] = E("cell l" .. step(v, top) .. (if here then " here" else ""), nil, {
				title = string.format("%s %02d:00 · %s", SHORT[d], h - 1, money(v)),
			})
		end
		table.insert(
			rows,
			el.tap(if d == today then "wrow wnow" else "wrow", "hours=" .. d, {
				E("wd", SHORT[d]),
				E("wcells", cells),
				E("wsum", money(days[d], true)),
			}, LONG[d] .. ", " .. money(days[d]) .. ". Show each hour", { key = "d" .. d })
		)
	end
	return E("week", rows, { key = "week", attrs = { role = "group" }, aria = "Cost by weekday and hour" })
end

local function rhythm(): { { number } }
	local hours = store.hours.data or {}
	return el.memo("grid", { hours, insight.date(0) }, function()
		return insight.rhythm(hours, 90)
	end)
end

function M.weekday(d: number): string
	return LONG[d]
end

-- Each hour of a weekday, for its sheet.
function M.hours(d: number): { Node }
	local row = rhythm()[d]
	local sum, top = 0, 0
	for _, v in row do
		sum += v
		top = math.max(top, v)
	end
	local rows: { Node } = {}
	for h, v in row do
		rows[h] = E("hour", {
			E("quiet", string.format("%02d:00", h - 1)),
			E("track", if v > 0 then { E("fill", nil, { basis = v / top }) } else nil),
			E("amt", if v > 0 then money(v) else "–"),
		}, { key = "h" .. h })
	end
	return {
		E("dsum", { E("sum", money(sum)), E("post", "on " .. LONG[d] .. " of the last 90 days") }, { key = "sum" }),
		E("hourly", rows, { key = "hours" }),
	}
end

local function year(days: { store.Day }): Node
	local costs = insight.by_date(days)
	local top = 0
	for _, v in costs do
		top = math.max(top, v)
	end
	local now = os.date("*t")
	local monday = -((now.wday + 5) % 7)
	local cols: { Node } = {}
	for w = 1, WEEKS do
		local cells: { Node } = {}
		local label = ""
		for d = 0, 6 do
			local offset = monday - (WEEKS - w) * 7 + d
			if offset > 0 then
				cells[d + 1] = E("cell void")
				continue
			end
			local date = insight.date(offset)
			local cost = costs[date] or 0
			-- A month is named by the week its first day is in.
			if string.sub(date, 9, 10) == "01" then
				label = os.date("%b", insight.noon(date))
			end
			local title = os.date("%a", insight.noon(date)) .. " " .. insight.day(insight.noon(date)) .. " · " .. money(cost)
			-- The day's number shows where the cells are big enough to press.
			local here = if offset == 0 then " here" else ""
			local number = { E("dn", tostring(tonumber(string.sub(date, 9, 10)))) }
			if cost > 0 then
				cells[d + 1] = el.tap("cell l" .. step(cost, top) .. here, "day=" .. date, number, title, { title = title })
			else
				cells[d + 1] = E("cell l0" .. here, number, { title = title })
			end
		end
		-- Narrow panes keep the latest weeks.
		local age = WEEKS - w
		local class = if age >= 26 then "wk old" elseif age >= 18 then "wk mid" elseif age >= 8 then "wk past" else "wk"
		cols[w] = E(class, { E("mo", label), E("wkc", cells) })
	end
	local heads: { Node } = { E("mo") }
	for d, name in SHORT do
		heads[d + 1] = E("dh", name)
	end
	table.insert(cols, E("dhs", heads, { key = "heads", attrs = { ["aria-hidden"] = true } }))
	return E("year", cols, { key = "year", attrs = { role = "group" }, aria = "Cost by day over the last year" })
end

local function fact(value: string, label: string, act: string?): Node
	if act then
		return el.tap("fact", act, { E("v", value), E("l", { E("", label), el.icon("chev-r") }) }, value .. " " .. label)
	end
	return E("fact", { E("v", value), E("l", label) })
end

function M.view(): { Node }
	local graph, hours = store.graph.data, store.hours.data
	if not graph or not hours then
		local failed = (store.graph.problem or store.hours.problem) and not store.busy()
		return {
			if failed
				then el.notice("warn", "No numbers right now", "The scan of your session logs failed. Refresh to try again.")
				else el.notice("", "Reading your session logs", "The first scan takes about half a minute. Later ones take seconds.", true),
		}
	end
	if #graph.days == 0 then
		return { el.notice("activity", "No habits yet", "Work with an agent for a few days and your rhythm shows up here.") }
	end
	local date = insight.date(0)
	local grid = rhythm()
	local days, by_hour, top = sums(grid)
	local facts = el.memo("facts", { graph, hours, date }, function()
		return insight.facts(graph.days, hours)
	end)
	local list: { Node } = {
		fact(insight.count(facts.streak, "day"), "in a row"),
		fact(insight.commas(#graph.days), "active days"),
	}
	if facts.best_date then
		table.insert(list, 1, fact(money(facts.best_cost, true), "biggest day, " .. insight.day(insight.noon(facts.best_date)), "day=" .. facts.best_date))
	end
	if graph.longest_ms > 0 then
		table.insert(list, fact(insight.span(graph.longest_ms / 1000), "longest stretch"))
	end
	return {
		E(
			"claim",
			if top > 0
				then string.format("You spend most around %02d:00, and on %s.", best(by_hour) - 1, LONG[best(days)])
				else "Nothing spent in the last 90 days.",
			{ key = "claim", tag = "h2" }
		),
		E("figures wide", list, { key = "facts" }),
		E("part", {
			E("head", { E("h2", "Your week, hour by hour", { tag = "h2" }), E("t quiet", "Last 90 days") }),
			el.memo("week", { grid, date, os.date("%H") }, function()
				return week(grid)
			end),
			scale(),
		}, { key = "hours", tag = "section" }),
		E("part", {
			E("head", { E("h2", "Every day", { tag = "h2" }), E("t quiet", "Pick one to see where it went") }),
			el.memo("year", { graph, date }, function()
				return year(graph.days)
			end),
		}, { key = "days", tag = "section" }),
	}
end

return M
