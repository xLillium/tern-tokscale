--!strict
-- How long each limit lasts: a bar from now to when it runs dry, hatched until
-- it renews. Weekly limits share an axis of days, session windows one of hours.

local el = require("../lib/el")
local insight = require("../lib/insight")
local store = require("../lib/store")

local E, icon, percent = el.E, el.icon, el.percent
local stamp = insight.stamp

type Quota = insight.Quota
type Pace = insight.Pace

local M = {}

type Tick = { at: number, label: string }

-- Clock or day ticks of the next `span` seconds, as fractions of it.
local function ticks(span: number): { Tick }
	local now = os.time()
	local t = os.date("*t", now)
	local step = if span <= 2 * 3600 then 0.5 elseif span <= 9 * 3600 then 1 elseif span <= 40 * 3600 then 6 else 24
	local midnight = os.time({ year = t.year, month = t.month, day = t.day, hour = 0 })
	local n = math.floor((now - midnight) / (step * 3600)) + 1
	local out: { Tick } = {}
	while true do
		local at = midnight + n * step * 3600
		if at - now >= span then
			return out
		end
		table.insert(out, { at = (at - now) / span, label = os.date(if step == 24 then "%a" else "%H:%M", at) })
		n += 1
	end
end

local function cells(marks: { Tick }, named: boolean): Node
	local out: { Node } = {}
	local from = 0
	for i = 0, #marks do
		local to = if marks[i + 1] then marks[i + 1].at else 1
		-- A tick beside "Now", or cut off by the end, keeps its line and gives up its name.
		local label = if i == 0 then "Now" elseif from >= 0.12 and to - from >= 0.07 then marks[i].label else ""
		local class = if i == 0 then "tick first" elseif named and from < 0.12 then "tick bare" else "tick"
		table.insert(out, E(class, if named then label else nil, { basis = to - from }))
		from = to
	end
	return E(if named then "ticks named" else "ticks", out, { attrs = { ["aria-hidden"] = true } })
end

-- What to call a quota's state, when it renews, and its tone.
function M.verdict(q: Quota): (string, string, string?)
	local at = q.meter.resets
	local renews = if at and at > os.time() then "Renews " .. stamp(at) else "No renewal date"
	if q.state == "out" then
		return "Used up", renews, "error"
	elseif q.state == "dry" and q.dry_at then
		return "Out " .. stamp(q.dry_at), renews, "warning"
	elseif q.state == "renewed" then
		return "Renewed", "Waiting for new numbers", nil
	elseif q.state == "early" then
		return "Too early to tell", renews, nil
	elseif q.state == "open" then
		return "No forecast", renews, nil
	end
	return "Lasts", renews, nil
end

-- Time to `q`'s renewal within `span` seconds: with the limit, then without it.
local function bar_of(q: Quota, span: number): Node
	local pace = q.pace :: Pace
	local _, _, tone = M.verdict(q)
	local live = if q.state == "out" then 0 elseif q.dry_at then (q.dry_at - os.time()) / span else pace.resets_in / span
	local gone = pace.resets_in / span - live
	local bar: { Node } = {}
	if live > 0 then
		table.insert(bar, E("live", nil, { key = "live", basis = live }))
	end
	if gone > 0.0005 then
		table.insert(bar, E("gone", nil, { key = "gone", basis = gone, tone = tone }))
	end
	table.insert(bar, E("next", nil, { key = "next" }))
	return E("bar", bar)
end

-- The window of the limit that leads the page.
function M.window(q: Quota): Node
	return E("window", {
		bar_of(q, (q.pace :: Pace).resets_in),
		E("ends", {
			E("", "Now, " .. percent(q.meter.used) .. " used", { tag = "span" }),
			E("", "Renews " .. stamp(q.meter.resets :: number), { tag = "span" }),
		}),
	}, { key = "window", attrs = { ["aria-hidden"] = true } })
end

local function lane(q: Quota, span: number, marks: { Tick }): Node
	local head, tail, tone = M.verdict(q)
	return el.tap("lane", "limits", {
		E("who", { icon(el.logo(q.provider)), E("t nm", { E("", q.provider, { tag = "b" }), E("", " " .. q.label, { tag = "span" }) }) }),
		E("used", { E("", percent(q.meter.used), { tag = "b" }), E("", " used", { tag = "span" }) }),
		E("way", { cells(marks, false), bar_of(q, span) }),
		E("when", head, { tone = tone }),
		E("back", tail),
	}, string.format("%s: %s used. %s. %s.", q.name, percent(q.meter.used), head, tail), { key = q.key })
end

local function group(title: string, quotas: { Quota }, key: string): Node
	local span = 0
	for _, q in quotas do
		span = math.max(span, (q.pace :: Pace).resets_in)
	end
	span *= 1.05
	local marks = ticks(span)
	local rows: { Node } = { E("lane axis", { E("who t", title), E("used"), E("way", { cells(marks, true) }), E("when"), E("back") }, { key = "axis" }) }
	for _, q in quotas do
		table.insert(rows, lane(q, span, marks))
	end
	return E("lanes", rows, { key = key })
end

-- The section on the front page, without the limit that leads it. Limits hardly
-- touched, or without a window, are left to the full list.
function M.forecast(quotas: { Quota }, lead: Quota?): Node
	local days: { Quota }, hours: { Quota } = {}, {}
	local shown, idle = 0, 0
	local out: { string } = {}
	for _, q in quotas do
		if q == lead then
			shown += 1
			continue
		end
		local state: string = q.state
		if state == "idle" then
			idle += 1
		end
		local laned = q.pace ~= nil and state ~= "idle"
		if laned then
			table.insert(if (q.meter.window or 0) > 86400 then days else hours, q)
			shown += 1
		elseif state == "out" then
			local at = q.meter.resets
			table.insert(out, q.name .. (if at then " until " .. stamp(at) else ""))
			shown += 1
		end
	end
	local body: { Node } = {}
	if #out > 0 then
		table.insert(
			body,
			E("spent", {
				icon("warn"),
				E("t", { E("", "Used up: ", { tag = "b" }), E("", table.concat(out, ", "), { tag = "span" }) }),
			}, { key = "spent", tone = "error" })
		)
	end
	if #days > 0 then
		table.insert(body, group("Next days", days, "days"))
	end
	if #hours > 0 then
		table.insert(body, group("Next hours", hours, "hours"))
	end
	local rest = #quotas - shown
	return E("part", {
		E("head", {
			E("h2", if lead then "Your other limits" else "How long your limits last", { tag = "h2" }),
			if #days + #hours > 0
				then E("legend", {
					E("sw live"),
					E("", "Lasts", { tag = "span" }),
					E("sw gone", nil, { tone = "warning" }),
					E("", "Out", { tag = "span" }),
					E("sw next"),
					E("", "Renewed", { tag = "span" }),
				}, { attrs = { ["aria-hidden"] = true } })
				else E("none"),
		}, { key = "head" }),
		E("forecast", body, { key = "body" }),
		E("foot", {
			E(
				"t quiet",
				if rest > 0
					then insight.count(rest, "other limit") .. (if rest == idle then " hardly touched" else "")
					else "At your average pace since each limit began"
			),
			el.tap("more", "limits", { E("", "All limits"), el.cap("L"), icon("chev-r") }, "All limits"),
		}, { key = "foot" }),
	}, { key = "limits", tag = "section" })
end

-- Lanes with nothing on them yet.
function M.waiting(): Node
	local rows: { Node } = {}
	for i = 1, 3 do
		rows[i] = E("lane ghost", { E("who", { E("soft") }), E("used"), E("way", { E("bar", { E("next") }) }), E("when", { E("soft") }), E("back") })
	end
	return E("part", {
		E("head", { E("h2", "How long your limits last", { tag = "h2" }) }, { key = "head" }),
		E("forecast", { E("lanes", rows) }, { key = "body", attrs = { role = "status" }, aria = "Asking your providers" }),
	}, { key = "limits", tag = "section" })
end

-- Every limit, by provider account.
function M.all(quotas: { Quota }): { Node }
	if #quotas == 0 then
		local source = store.limits
		return {
			if source.loading
				then el.notice("", "Asking your providers", "This takes a few seconds.", true)
				elseif source.problem then el.notice("warn", "No limits right now", "Your providers didn't answer. Refresh to ask again.")
				else el.notice("gauge", "No limits found", "Sign in to an agent with a plan to see its limits here."),
		}
	end
	local order: { string } = {}
	local by: { [string]: { Quota } } = {}
	for _, q in quotas do
		if not by[q.provider] then
			by[q.provider] = {}
			table.insert(order, q.provider)
		end
		table.insert(by[q.provider], q)
	end
	local out: { Node } = {}
	for _, provider in order do
		local rows: { Node } = {
			E("acct", { icon(el.logo(provider)), E("t strong", provider), E("t quiet", by[provider][1].plan or "") }),
		}
		for _, q in by[provider] do
			local head, tail, tone = M.verdict(q)
			local used = if q.state == "renewed" then 0 else q.meter.used
			local first = string.upper(string.sub(q.label, 1, 1)) .. string.sub(q.label, 2)
			local pace = q.pace
			local note = if pace and (q.state == "dry" or q.state == "lasts") then string.format("%s of the time gone", percent(pace.elapsed)) else nil
			table.insert(
				rows,
				E("meter", {
					E("mrow", { E("t", first), E("t strong", if q.state == "renewed" then "–" else percent(used) .. " used") }),
					E("track", {
						if used > 0 then E("fill", nil, { basis = used, tone = tone }) else E("none"),
						-- Where an even pace would stand now.
						if pace and note then E("even", { E("tickmark") }, { min = { w = pace.elapsed } }) else E("even"),
					}, { attrs = { ["aria-hidden"] = true } }),
					E("mrow quiet", { E("t", if q.state == "idle" then "Hardly touched" else head, { tone = tone }), E("t", tail) }),
					if note then E("t quiet small", note) else E("none"),
				}, { key = q.key })
			)
		end
		table.insert(out, E("account", rows, { key = provider }))
	end
	return out
end

return M
