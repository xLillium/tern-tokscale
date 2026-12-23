--!strict
-- What the numbers say: pure functions from store data to what a view shows.

local store = require("./store")

type Usage = store.Usage
type Day = store.Day
type Hour = store.Hour
type Session = store.Session
type Meter = store.Meter
type Limit = store.Limit
type Period = store.Period
type Range = store.Range

local M = {}

-- Dates ----------------------------------------------------------------------

-- The local date `offset` days from today, as `YYYY-MM-DD`. Counted from noon,
-- so a daylight saving change never skips or repeats a day.
function M.date(offset: number): string
	local now = os.date("*t")
	local noon = os.time({ year = now.year, month = now.month, day = now.day, hour = 12 })
	return os.date("%Y-%m-%d", noon + offset * 86400)
end

-- Local noon of a `YYYY-MM-DD` date, for formatting and weekdays.
function M.noon(date: string): number
	return os.time({
		year = tonumber(string.sub(date, 1, 4)) :: number,
		month = tonumber(string.sub(date, 6, 7)) :: number,
		day = tonumber(string.sub(date, 9, 10)) :: number,
		hour = 12,
	})
end

-- The date `offset` days from `date`.
function M.shift(date: string, offset: number): string
	return os.date("%Y-%m-%d", M.noon(date) + offset * 86400)
end

-- The first date of `period`; "" sorts before every date.
function M.first(period: Period): string
	if period == "today" then
		return M.date(0)
	elseif period == "week" then
		return M.date(-6)
	elseif period == "month" then
		return string.sub(M.date(0), 1, 8) .. "01"
	end
	return ""
end

function M.range(period: Period): Range
	return { from = M.first(period), to = M.date(0) }
end

-- Names ----------------------------------------------------------------------

local MAKERS = {
	{ "claude", "anthropic", "Anthropic" },
	{ "gpt", "openai", "OpenAI" },
	{ "codex", "openai", "OpenAI" },
	{ "gemini", "google", "Google" },
	{ "glm", "zai", "Z.ai" },
	{ "deepseek", "deepseek", "DeepSeek" },
	{ "kimi", "moonshot", "Moonshot" },
	{ "qwen", "qwen", "Qwen" },
	{ "grok", "xai", "xAI" },
	{ "minimax", "minimax", "MiniMax" },
	{ "mistral", "mistral", "Mistral" },
}

-- Who made `model`: an id and a name. `gemini-claude-…` and
-- `antigravity-claude-…` are Claude models resold, so Claude is asked first.
function M.maker(model: string): (string, string)
	local lower = string.lower(model)
	for _, m in MAKERS do
		if string.find(lower, m[1], 1, true) then
			return m[2], m[3]
		end
	end
	return "other", "Other"
end

local function capital(word: string): string
	return string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)
end

-- A model id as people say it: `claude-opus-5-6` is "Opus 5.6",
-- `gpt-6.3-astra` "GPT-6.3 Astra". Show the id itself in a tooltip.
local names: { [string]: string } = {}
local BRANDS = { gpt = "GPT", glm = "GLM", deepseek = "DeepSeek", minimax = "MiniMax" }

function M.model_name(model: string): string
	local known = names[model]
	if known then
		return known
	end
	local id = string.gsub(model, "^antigravity%-", "")
	id = string.gsub(id, "^gemini%-claude%-", "claude-")
	id = string.gsub(id, "(%d)%-(%d)", "%1.%2")
	local words = string.split(id, "-")
	if words[1] == "claude" and #words > 1 then
		table.remove(words, 1)
	end
	for i, word in words do
		words[i] = BRANDS[word] or capital(word)
	end
	local name = string.gsub(string.gsub(table.concat(words, " "), "^GPT ", "GPT-"), "^GLM ", "GLM-")
	names[model] = name
	return name
end

local CLIENTS = {
	claude = "Claude Code",
	codex = "Codex",
	omp = "omp",
	opencode = "OpenCode",
	senpi = "Senpi",
	hermes = "Hermes",
	gemini = "Gemini CLI",
	cursor = "Cursor",
	copilot = "Copilot",
	["antigravity-cli"] = "Antigravity CLI",
	["antigravity-extension"] = "Antigravity",
}

function M.client_name(client: string): string
	return CLIENTS[client] or capital((string.gsub(client, "-", " ")))
end

-- Numbers --------------------------------------------------------------------

local function commas(n: number): string
	local grouped = string.gsub(string.reverse(string.format("%d", n)), "(%d%d%d)", "%1,")
	return (string.gsub(string.reverse(grouped), "^,", ""))
end
M.commas = commas

-- `$1,234.56`; without cents when `short`, unless they are most of it.
function M.money(n: number, short: boolean?): string
	if n > 0 and n < 0.005 then
		return "<$0.01"
	elseif short and (n >= 9.995 or n == 0) then
		return "$" .. commas(math.round(n))
	end
	local cents = math.round(n * 100)
	return string.format("$%s.%02d", commas(cents // 100), cents % 100)
end

local UNITS = {
	{ size = 1e12, suffix = "T" },
	{ size = 1e9, suffix = "B" },
	{ size = 1e6, suffix = "M" },
	{ size = 1e3, suffix = "K" },
}

function M.compact(n: number): string
	for _, unit in UNITS do
		if n >= unit.size then
			local v = n / unit.size
			return string.format(if v >= 100 then "%.0f%s" else "%.1f%s", v, unit.suffix)
		end
	end
	return string.format("%d", n)
end

function M.count(n: number, noun: string): string
	return commas(n) .. " " .. noun .. (if n == 1 then "" else "s")
end

-- A length of time in its two largest units: `3d 4h`, `2h 05m`, `12m`.
function M.span(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	if s >= 86400 then
		local hours = s % 86400 // 3600
		return if hours > 0 then string.format("%dd %dh", s // 86400, hours) else string.format("%dd", s // 86400)
	elseif s >= 3600 then
		local minutes = s % 3600 // 60
		return if minutes > 0 then string.format("%dh %02dm", s // 3600, minutes) else string.format("%dh", s // 3600)
	end
	return string.format("%dm", math.max(1, s // 60))
end

function M.ago(at: number): string
	local s = os.time() - at
	return if s < 60 then "just now" else M.span(s) .. " ago"
end

-- Totals ---------------------------------------------------------------------

export type Total = {
	cost: number,
	tokens: number,
	input: number,
	output: number,
	cache_read: number,
	cache_write: number,
	messages: number,
	active_days: number,
}

export type Slice = {
	key: string,
	name: string,
	cost: number,
	tokens: number,
	input: number,
	output: number,
	cache_read: number,
	cache_write: number,
	messages: number,
}

local FIELDS = { "cost", "tokens", "input", "output", "cache_read", "cache_write", "messages" }

local function blank(): any
	return { cost = 0, tokens = 0, input = 0, output = 0, cache_read = 0, cache_write = 0, messages = 0 }
end

local function add(into: any, from: any)
	for _, field in FIELDS do
		into[field] += from[field]
	end
end

function M.total(days: { Day }, range: Range): Total
	local out = blank()
	out.active_days = 0
	for _, day in days do
		if day.date >= range.from and day.date <= range.to then
			out.active_days += 1
			for _, u in day.usage do
				add(out, u)
			end
		end
	end
	return out
end

-- The share of what the models read that came from cache, 0-1.
function M.cache_rate(t: { input: number, cache_read: number, cache_write: number }): number
	local read = t.input + t.cache_read + t.cache_write
	return if read > 0 then t.cache_read / read else 0
end

-- Usage in `range` split by "model" or "client", dearest first.
function M.split(days: { Day }, range: Range, by: "model" | "client"): { Slice }
	local found: { [string]: Slice } = {}
	local out: { Slice } = {}
	for _, day in days do
		if day.date >= range.from and day.date <= range.to then
			for _, u in day.usage do
				local key, name
				if by == "model" then
					-- One model bought through several resellers is one model.
					name = M.model_name(u.model)
					key = name
				else
					key, name = u.client, M.client_name(u.client)
				end
				local known: Slice? = found[key]
				local slice: Slice = known or blank()
				if not known then
					slice.key, slice.name = key, name
					found[key] = slice
					table.insert(out, slice)
				end
				add(slice, u)
			end
		end
	end
	table.sort(out, function(a, b)
		return if a.cost ~= b.cost then a.cost > b.cost else a.tokens > b.tokens
	end)
	return out
end

-- Comparisons ----------------------------------------------------------------

export type Change = { before: number, ratio: number?, label: string }

-- Cost between the start of `from` and hour `hour` (fractional) of `to`.
local function cost_until(hours: { Hour }, from: string, to: string, hour: number): number
	local sum = 0
	for _, h in hours do
		if h.date >= from and (h.date < to or (h.date == to and h.hour < hour)) then
			local whole = h.date < to or h.hour + 1 <= hour
			sum += if whole then h.cost else h.cost * (hour - h.hour)
		end
	end
	return sum
end

-- `period` against the one before it, cut at the same moment: 10 am today is
-- compared with yesterday until 10 am, not with all of yesterday.
function M.change(hours: { Hour }, period: Period): Change?
	local now = os.date("*t")
	local clock = now.hour + now.min / 60
	local today = M.date(0)
	local from, to, label
	if period == "today" then
		from, to, label = M.date(-1), M.date(-1), "vs yesterday by now"
	elseif period == "week" then
		from, to, label = M.date(-13), M.date(-7), "vs the 7 days before"
	elseif period == "month" then
		local last = os.date("%Y-%m-%d", M.noon(string.sub(today, 1, 8) .. "01") - 86400)
		from = string.sub(last, 1, 8) .. "01"
		to = string.sub(last, 1, 8) .. string.sub(today, 9, 10)
		if to > last then
			to, clock = last, 24
		end
		label = "vs last month by now"
	else
		return nil
	end
	local current = cost_until(hours, M.first(period), today, 24)
	local before = cost_until(hours, from, to, clock)
	return { before = before, ratio = if before > 0 then current / before - 1 else nil, label = label }
end

-- Time -----------------------------------------------------------------------

-- One bar: a day, or a month of all time.
export type Point = { label: string, title: string, cost: number, range: Range }

-- Cost over `period`, gaps included: its days, or the months of all time.
function M.series(days: { Day }, period: Period): { Point }
	local out: { Point } = {}
	local at: { [string]: Point } = {}
	local today = M.date(0)
	local width = if period == "all" then 7 else 10
	if period == "all" then
		local first = if days[1] then days[1].date else today
		local year, month = tonumber(string.sub(first, 1, 4)) :: number, tonumber(string.sub(first, 6, 7)) :: number
		while string.format("%04d-%02d", year, month) <= string.sub(today, 1, 7) do
			local key = string.format("%04d-%02d", year, month)
			local when = M.noon(key .. "-01")
			month += 1
			if month > 12 then
				year, month = year + 1, 1
			end
			local last = M.shift(string.format("%04d-%02d-01", year, month), -1)
			at[key] = {
				label = os.date("%b", when),
				title = os.date("%B %Y", when),
				cost = 0,
				range = { from = key .. "-01", to = last },
			}
			table.insert(out, at[key])
		end
	else
		local date = M.first(period)
		while date <= today do
			local when = M.noon(date)
			at[date] = {
				label = if period == "month" then tostring(tonumber(string.sub(date, 9, 10))) else os.date("%a", when),
				title = os.date("%a", when) .. " " .. tostring(tonumber(string.sub(date, 9, 10))) .. " " .. os.date("%b", when),
				cost = 0,
				range = { from = date, to = date },
			}
			table.insert(out, at[date])
			date = M.shift(date, 1)
		end
	end
	for _, day in days do
		local p = at[string.sub(day.date, 1, width)]
		if p then
			for _, u in day.usage do
				p.cost += u.cost
			end
		end
	end
	return out
end

-- Running cost of today and yesterday by hour; today stops at the current hour.
function M.race(hours: { Hour }): ({ number }, { number })
	local function curve(date: string, last: number): { number }
		local by: { [number]: number } = {}
		for _, h in hours do
			if h.date == date then
				by[h.hour] = (by[h.hour] or 0) + h.cost
			end
		end
		local out, sum = {}, 0
		for hour = 0, last do
			sum += by[hour] or 0
			table.insert(out, sum)
		end
		return out
	end
	return curve(M.date(0), os.date("*t").hour), curve(M.date(-1), 23)
end

-- Cost by weekday (1 = Monday) and hour (1 = midnight) over the last `n` days.
function M.rhythm(hours: { Hour }, n: number): { { number } }
	local grid: { { number } } = {}
	for d = 1, 7 do
		grid[d] = table.create(24, 0)
	end
	local from = M.date(1 - n)
	local weekday: { [string]: number } = {}
	for _, h in hours do
		if h.date >= from then
			local d = weekday[h.date]
			if not d then
				d = (os.date("*t", M.noon(h.date)).wday + 5) % 7 + 1
				weekday[h.date] = d
			end
			grid[d][h.hour + 1] += h.cost
		end
	end
	return grid
end

-- Cost per date.
function M.by_date(days: { Day }): { [string]: number }
	local out: { [string]: number } = {}
	for _, day in days do
		local sum = 0
		for _, u in day.usage do
			sum += u.cost
		end
		out[day.date] = sum
	end
	return out
end

export type Facts = {
	streak: number,
	best_date: string?,
	best_cost: number,
	peak_hour: number?,
}

-- `streak` counts days in a row up to today, or to yesterday before today's
-- first message.
function M.facts(days: { Day }, hours: { Hour }): Facts
	local costs = M.by_date(days)
	local best_date: string?, best_cost = nil, 0
	for date, cost in costs do
		if cost > best_cost then
			best_date, best_cost = date, cost
		end
	end
	local offset = if costs[M.date(0)] then 0 else -1
	local streak = 0
	while costs[M.date(offset)] do
		streak += 1
		offset -= 1
	end
	local by_hour = table.create(24, 0)
	for _, h in hours do
		by_hour[h.hour + 1] += h.cost
	end
	local peak: number?, most = nil, 0
	for i, cost in by_hour do
		if cost > most then
			peak, most = i - 1, cost
		end
	end
	return { streak = streak, best_date = best_date, best_cost = best_cost, peak_hour = peak }
end

-- Projects and sessions ------------------------------------------------------

export type Project = {
	key: string,
	name: string,
	path: string?,
	cost: number,
	tokens: number,
	messages: number,
	last: number,
	sessions: { Session },
}

-- Sessions grouped by folder, dearest first; each project's sessions are too.
function M.projects(sessions: { Session }): { Project }
	local found: { [string]: Project } = {}
	local out: { Project } = {}
	for _, s in sessions do
		local key = s.path or s.project or ""
		-- A nested folder's name comes with its parents'; the last part names it.
		local name = if s.project then string.match(s.project, "[^/\\]+$") or s.project else "No project"
		local known: Project? = found[key]
		local p: Project = known or { key = key, name = name, path = s.path, cost = 0, tokens = 0, messages = 0, last = 0, sessions = {} }
		if not known then
			found[key] = p
			table.insert(out, p)
		end
		p.cost += s.cost
		p.tokens += s.tokens
		p.messages += s.messages
		p.last = math.max(p.last, s.last)
		table.insert(p.sessions, s)
	end
	table.sort(out, function(a, b)
		return a.cost > b.cost
	end)
	for _, p in out do
		table.sort(p.sessions, function(a, b)
			return a.cost > b.cost
		end)
	end
	return out
end

-- Limits ---------------------------------------------------------------------

export type Pace = {
	-- How far through its window the quota is, 0-1.
	elapsed: number,
	-- What it would reach by the reset at the average rate so far.
	projected: number,
	-- Seconds until it runs out at that rate, when that is before the reset.
	empty_in: number?,
	resets_in: number,
}

-- How a quota is being spent. Nil without a known window, or once it has reset
-- since the numbers came in. Under 5% of a window says nothing about a rate.
-- `at` is when `m` was read: its share used belongs to that moment, not to now.
function M.pace(m: Meter, at: number): Pace?
	if not (m.resets and m.window) then
		return nil
	end
	local resets_in = m.resets - os.time()
	if resets_in <= 0 then
		return nil
	end
	local elapsed = math.clamp(1 - (m.resets - at) / m.window, 0, 1)
	local projected, empty_in = m.used, nil :: number?
	if elapsed >= 0.05 and m.used > 0 then
		projected = m.used / elapsed
		-- Never in the past: the numbers say it wasn't out yet.
		local left = math.max(60, at + (1 - m.used) / (m.used / (elapsed * m.window)) - os.time())
		if left < resets_in then
			empty_in = left
		end
	end
	return { elapsed = elapsed, projected = projected, empty_in = empty_in, resets_in = resets_in }
end

-- What a quota means for you:
-- `out` used up; `dry` runs out before it renews at this pace; `lasts`;
-- `early` too soon in its window to tell; `idle` hardly touched;
-- `renewed` its reset has passed since the numbers came in; `open` no known window.
export type State = "out" | "dry" | "lasts" | "early" | "idle" | "renewed" | "open"

export type Quota = {
	key: string,
	provider: string,
	label: string,
	name: string,
	plan: string?,
	meter: Meter,
	pace: Pace?,
	state: State,
	-- When it runs out, to the hour when that is over a day away.
	dry_at: number?,
}

local ORDER = { out = 1, dry = 2, lasts = 3, early = 4, open = 5, renewed = 6, idle = 7 }
local LABELS = { ["Premium reqs"] = "premium requests" }

-- Every quota with its state, the most pressing first.
function M.quotas(limits: { Limit }, at: number): { Quota }
	local out: { Quota } = {}
	local now = os.time()
	for _, limit in limits do
		for _, m in limit.meters do
			local pace = M.pace(m, at)
			local state: State = "lasts"
			local dry_at: number? = nil
			if m.resets and m.resets <= now then
				state = "renewed"
			elseif m.used >= 1 then
				state = "out"
			elseif m.used < 0.03 then
				state = "idle"
			elseif not pace then
				state = "open"
			elseif pace.empty_in then
				state = "dry"
				local at = now + pace.empty_in
				dry_at = if pace.empty_in >= 86400 then math.round(at / 3600) * 3600 else at
			elseif pace.elapsed < 0.05 then
				state = "early"
			end
			local label = LABELS[m.label] or (string.lower(string.sub(m.label, 1, 1)) .. string.sub(m.label, 2))
			-- A quota named after a model keeps its capital.
			if m.label ~= "Session" and m.label ~= "Weekly" and limit.provider == "Claude" then
				label = m.label
			end
			table.insert(out, {
				key = limit.id .. "-" .. m.label,
				provider = limit.provider,
				label = label,
				name = limit.provider .. " " .. label,
				plan = limit.plan,
				meter = m,
				pace = pace,
				state = state,
				dry_at = dry_at,
			})
		end
	end
	local place: { [string]: number } = {}
	for n, q in out do
		place[q.key] = n
	end
	table.sort(out, function(a, b)
		if ORDER[a.state] ~= ORDER[b.state] then
			return ORDER[a.state] < ORDER[b.state]
		elseif a.dry_at and b.dry_at and a.dry_at ~= b.dry_at then
			return a.dry_at < b.dry_at
		elseif a.meter.used ~= b.meter.used then
			return a.meter.used > b.meter.used
		end
		return place[a.key] < place[b.key]
	end)
	return out
end

-- `15:20` today, `Fri 12:00` within six days of now, else `1 Jan`.
function M.stamp(at: number): string
	if os.date("%Y-%m-%d", at) == M.date(0) then
		return os.date("%H:%M", at)
	elseif math.abs(at - os.time()) < 6 * 86400 then
		return os.date("%a %H:%M", at)
	end
	return M.day(at)
end

-- `13:38 to 14:20`, or both ends with their day when they differ.
function M.between(from: number, to: number): string
	if os.date("%Y-%m-%d", from) == os.date("%Y-%m-%d", to) then
		return M.stamp(from) .. " to " .. os.date("%H:%M", to)
	end
	local near = os.time() - from < 6 * 86400
	local function said(at: number): string
		return if near then os.date("%a %H:%M", at) else M.day(at) .. " " .. os.date("%H:%M", at)
	end
	return said(from) .. " to " .. said(to)
end

-- `22 Dec`, unbroken.
function M.day(at: number): string
	return tostring(tonumber(os.date("%d", at))) .. "\u{A0}" .. os.date("%b", at)
end

return M
