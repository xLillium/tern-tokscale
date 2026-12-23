--!strict
-- The front page: what runs out, whether today is normal, and what caused it.

local el = require("../lib/el")
local insight = require("../lib/insight")
local ledger = require("../lib/ledger")
local limits = require("./limits")
local race = require("./race")
local store = require("../lib/store")

local E, icon = el.E, el.icon
local money, stamp = insight.money, insight.stamp

type Quota = insight.Quota

local M = {}

-- `1d 20h` with quiet units.
local function reading(seconds: number): Node
	local parts: { Node } = {}
	for n, unit in string.gmatch(insight.span(seconds), "(%d+)([dhm])") do
		table.insert(parts, E("num", n, { tag = "span" }))
		table.insert(parts, E("unit", unit :: string, { tag = "span" }))
	end
	return E("reading", parts, { aria = insight.span(seconds) })
end

-- The limit the page opens with: one you are locked out of now, else the next
-- to run out.
function M.leading(quotas: { Quota }): Quota?
	local dry: Quota? = nil
	for _, q in quotas do
		if q.state == "out" and q.pace then
			return q
		elseif q.state == "dry" and not dry then
			dry = q
		end
	end
	return dry
end

local function lead(quotas: { Quota }): Node
	local source = store.limits
	local first = M.leading(quotas)
	if first and first.state == "out" and first.pace then
		return E("lead", {
			E("pre", { icon(el.logo(first.provider)), E("t", first.name .. " is back in") }),
			reading(first.pace.resets_in),
			E("post", {
				E("say", "Used up", { tag = "b", tone = "error" }),
				E("", " until " .. stamp(first.meter.resets :: number), { tag = "span" }),
			}),
			limits.window(first),
		}, { key = "lead" })
	elseif first and first.pace and first.dry_at then
		-- From the times shown, so the three numbers add up.
		local renews = first.meter.resets :: number
		return E("lead", {
			E("pre", { icon(el.logo(first.provider)), E("t", first.name .. " runs out in") }),
			reading(first.dry_at - os.time()),
			E("post", {
				E("say", stamp(first.dry_at), { tag = "b", tone = "warning" }),
				E("", " at this pace, " .. insight.span(renews - first.dry_at) .. " before it renews", { tag = "span" }),
			}),
			limits.window(first),
		}, { key = "lead" })
	elseif #quotas > 0 then
		local tight: Quota? = nil
		local out = false
		for _, q in quotas do
			out = out or q.state == "out"
			local counts = q.state ~= "idle" and q.state ~= "out" and q.state ~= "renewed"
			if counts and (not tight or q.meter.used > tight.meter.used) then
				tight = q
			end
		end
		-- Close to its end, and no telling when: not an all-clear.
		if tight and tight.state == "open" and tight.meter.used >= 0.7 then
			return E("lead", {
				E("pre", { icon(el.logo(tight.provider)), E("t", tight.name .. " is at") }),
				E("verdict", el.percent(tight.meter.used)),
				E("post", "Its provider gives no renewal date, so there is no forecast."),
			}, { key = "lead" })
		end
		local at = if tight then tight.meter.resets else nil
		return E("lead", {
			E("pre", { icon(if out then "gauge" else "check"), E("t", "Limits") }),
			E("verdict", if out then "Nothing else runs out" else "Nothing runs out"),
			E(
				"post",
				if tight
					then string.format("Closest is %s, %s used.%s", tight.name, el.percent(tight.meter.used), if at then " Renews " .. stamp(at) .. "." else "")
					else "None of the rest is close."
			),
		}, { key = "lead" })
	elseif source.loading then
		return E("lead", {
			E("pre", { E("t", "Asking your providers") }),
			E("reading ghost", { E("soft big") }),
			E("post", { E("soft") }),
		}, { key = "lead", attrs = { role = "status" } })
	end
	return E("lead", {
		E("pre", { icon("gauge"), E("t", "Limits") }),
		E("verdict", if source.problem then "No limits right now" else "No limits found"),
		E(
			"post",
			if source.problem
				then "Your providers didn't answer. Refresh to ask again."
				else "Sign in to Claude Code, Codex or another agent with a plan to see them here."
		),
	}, { key = "lead" })
end

-- `cost` against the same stretch before it, in words, and what that cost.
function M.compared(cost: number, change: insight.Change?): (string, string, string)
	if not change then
		return "", "Estimated at list prices", ""
	end
	local before = change.before
	local than = string.gsub(change.label, "^vs ", "")
	if cost <= 0 then
		return "Nothing yet", if before > 0 then ", " .. money(before, true) .. " " .. than else "", ""
	elseif before <= 0 then
		return "Nothing", " spent " .. than, ""
	end
	local amount = " (" .. money(before, true) .. ")"
	local ratio = cost / before
	if ratio >= 1.9 and ratio < 2.1 then
		return "About twice", " " .. than, amount
	elseif ratio >= 2.1 then
		return string.format(if ratio >= 10 then "%.0f times" else "%.1f times", ratio), " " .. than, amount
	elseif math.abs(ratio - 1) < 0.05 then
		return "About the same", " as " .. than, amount
	end
	return string.format("%.0f%% %s", math.abs(ratio - 1) * 100, if ratio > 1 then "more" else "less"), " than " .. than, amount
end

local function today(): Node
	local graph, hours = store.graph, store.hours
	local pre = E("pre", { E("t", "Today"), E("t quiet", "at list prices") })
	if not graph.data or store.old(graph) then
		if graph.problem and not graph.loading then
			return E(
				"today lone",
				{ E("facts", { pre, E("verdict", "No numbers"), E("post", "The scan of your session logs failed. Refresh to try again.") }) },
				{ key = "today" }
			)
		end
		return E("today lone", {
			E("facts", {
				pre,
				E("sum ghost", { E("soft big") }),
				E("post", if graph.data then "Adding up the new day." else "Reading your session logs. The first scan takes about half a minute."),
			}),
		}, { key = "today", attrs = { role = "status" } })
	end
	local cost = insight.total(graph.data.days, insight.range("today")).cost
	local loaded = hours.data ~= nil and not store.old(hours)
	local change = if hours.data and loaded then insight.change(hours.data, "today") else nil
	local lead_words, rest = M.compared(cost, change)
	local body: { Node } = {
		E("facts", {
			pre,
			E("sum", money(cost)),
			E("post", { E("say", lead_words, { tag = "b" }), E("", rest, { tag = "span" }) }),
		}),
	}
	if hours.data and loaded and (cost > 0 or (change and change.before > 0)) then
		table.insert(body, race(hours.data))
	end
	return E("today", body, { key = "today" })
end

local COLUMNS = { ledger.KINDS[1], ledger.KINDS[2], ledger.KINDS[3] }

local function causes(source: store.Source<{ store.Session }>): Node
	local sessions = if store.old(source) then nil else source.data
	local range = insight.range("today")
	local groups: { Node } = {}
	local any = false
	for _, kind in COLUMNS do
		local rows = ledger.rows(kind.id, range, sessions)
		local list: { Node } = { E("gname", kind.label) }
		if rows then
			local total, shown = 0, 0
			for _, row in rows do
				total += row.cost
			end
			any = any or total > 0
			for i, row in rows do
				if i > 3 or row.cost <= 0 then
					break
				end
				shown += row.cost
				table.insert(
					list,
					el.tap("cause", "open=" .. kind.id .. ":" .. i, {
						E("cline", {
							icon(row.icon),
							E("t nm", row.name, { title = row.id }),
							E("t quiet pct", el.percent(row.cost / total)),
							E("amt", money(row.cost)),
						}),
						E("track", { E("fill", nil, { basis = row.cost / total }) }),
					}, string.format("%s, %s, %s of today", row.name, money(row.cost), el.percent(row.cost / total)), { key = "r" .. i })
				)
			end
			if total - shown >= 0.005 then
				table.insert(list, E("t quiet small", insight.commas(#rows - 3) .. " more share " .. money(total - shown), { key = "rest" }))
			end
		elseif source.problem and not source.loading then
			table.insert(list, E("t quiet wrap", "Reading sessions failed. Refresh to try again.", { key = "failed" }))
			any = true
		else
			for i = 1, 3 do
				table.insert(list, E("cause ghost", { E("soft"), E("track") }, { key = "g" .. i }))
			end
			any = true
		end
		table.insert(groups, E("group", list, { key = kind.id }))
	end
	if not any then
		return E("none", nil, { key = "causes" })
	end
	return E("part", {
		E("head", {
			E("h2", "Where today went", { tag = "h2" }),
			el.tap("more", "today", { E("", "All of today"), icon("chev-r") }, "All of today"),
		}),
		E("groups", groups),
	}, { key = "causes", tag = "section" })
end

function M.view(quotas: { Quota }): { Node }
	local out: { Node } = { E("hero", { lead(quotas), today() }, { key = "hero" }) }
	if #quotas > 0 then
		table.insert(out, limits.forecast(quotas, M.leading(quotas)))
	elseif store.limits.loading then
		table.insert(out, limits.waiting())
	end
	if store.graph.data and not store.old(store.graph) then
		table.insert(out, causes(store.sessions.today))
	end
	return out
end

return M
