--!strict
-- Today's running cost against yesterday's, labelled at the points themselves.

local el = require("../lib/el")
local insight = require("../lib/insight")
local store = require("../lib/store")

local E = el.E
local ui = tern.ui

local STEPS = 48
local CLOCK = { "00:00", "06:00", "12:00", "18:00", "24:00" }

local function space(fraction: number): Node
	return E("sp", nil, { basis = math.clamp(fraction, 0, 1) })
end

local function round_money(v: number): string
	return (string.gsub(insight.money(v, true), "%.00$", ""))
end

-- Two or three round values under `top`.
local function rungs(top: number): { number }
	local size = 10 ^ math.floor(math.log10(math.max(top, 0.01)))
	local step = size
	for _, m in { 0.2, 0.5, 1, 2, 5 } do
		if top / (size * m) < 4 then
			step = size * m
			break
		end
	end
	local out = {}
	local v = step
	while v < top * 0.97 do
		table.insert(out, v)
		v += step
	end
	return out
end

-- A label by the point (`x`, `v`) of the plot.
local function pin(x: number, v: number, class: string, value: number, what: string): Node
	return E("pin", {
		space(x),
		E("pc", {
			space(1 - v),
			E("pt", {
				E("tag " .. class, {
					E("", insight.money(value, true), { tag = "b" }),
					E("", " " .. what, { tag = "span" }),
				}),
			}),
		}),
	})
end

-- The running total at `clock` hours, of a total by hour.
local function at_clock(curve: { number }, clock: number): number
	local hour = math.floor(clock)
	local before = if hour > 0 then curve[math.min(hour, #curve)] or 0 else 0
	local after = curve[math.min(hour + 1, #curve)] or before
	return before + (after - before) * (clock - hour)
end

local function race(hours: { store.Hour }): Node
	local today, yesterday = insight.race(hours)
	local t = os.date("*t")
	local clock = t.hour + t.min / 60
	local now, before, last = today[#today], at_clock(yesterday, clock), yesterday[#yesterday]
	local top = math.max(now, last, 1) * 1.16
	-- Today's running hour is spread over the minutes it has had.
	local reached = math.max(1, math.round(clock * STEPS / 24))
	local a: { number }, b: { number }, labels: { string } = {}, {}, {}
	for i = 0, STEPS do
		local h = i * 24 / STEPS
		labels[i + 1] = string.format("%02d:%02d", math.floor(h), (h % 1) * 60)
		b[i + 1] = at_clock(yesterday, h)
		if i <= reached then
			local whole = math.floor(h)
			local start = if whole > 0 then today[math.min(whole, #today)] else 0
			local stop = today[math.min(whole + 1, #today)]
			local part = if whole + 1 >= #today then math.min(1, (h - whole) / math.max(clock - t.hour, 0.02)) else h - whole
			a[i + 1] = if i == reached then now else start + (stop - start) * part
		end
	end
	local x = reached / STEPS
	local lines: { Node } = {}
	for _, v in rungs(top) do
		table.insert(lines, E("rung", { space(1 - v / top), E("ln", { E("", round_money(v), { tag = "span" }) }) }))
	end
	local plot: { Node } = {
		E("rungs", lines, { attrs = { ["aria-hidden"] = true } }),
		ui.node("chart", {
			key = "lines",
			kind = "line",
			min = 0,
			max = top,
			unit = "$",
			labels = labels,
			series = {
				{ label = "Yesterday", token = "muted", values = b },
				{ label = "Today", token = "accent", values = a },
			},
			aria = string.format(
				"Running cost by hour. Today %s so far, yesterday %s by now and %s in all.",
				insight.money(now),
				insight.money(before),
				insight.money(last)
			),
		}),
		pin(x, now / top, if now >= before then "ul now" else "dr now", now, "today"),
	}
	if last > 0 then
		local high, low = math.max(now, before), math.min(now, before)
		table.insert(
			plot,
			3,
			E("pin", {
				space(x),
				E("pc", { space(1 - high / top), E("tie", nil, { basis = (high - low) / top }) }),
			})
		)
		table.insert(plot, pin(x, before / top, if now >= before then "dr" else "ul", before, "by now"))
		-- Late in the day the ends meet: yesterday's total would sit on today's label.
		if x < 0.78 then
			table.insert(plot, pin(1, last / top, "end", last, "yesterday"))
		end
	end
	local axis = {}
	for _, h in CLOCK do
		table.insert(axis, E("", h, { tag = "span" }))
	end
	return E("race", {
		E("plot", plot),
		E("xs", axis, { attrs = { ["aria-hidden"] = true } }),
	}, { key = "race" })
end

return race
