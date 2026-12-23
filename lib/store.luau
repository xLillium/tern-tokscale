--!strict
-- Usage data from the tokscale CLI, shared by every open block.
--
-- Local scans (`graph`, `hourly`, `sessions`) run one at a time: each reads the
-- same session logs, and a first scan can take tens of seconds. Every result is
-- kept on disk, so a block opens on the last known numbers and updates in place.
-- Nothing is ever submitted, and account emails and ids are dropped on arrival.

export type Usage = {
	client: string,
	model: string,
	input: number,
	output: number,
	cache_read: number,
	cache_write: number,
	tokens: number,
	messages: number,
	cost: number,
}

export type Day = { date: string, usage: { Usage }, active_ms: number }

export type Graph = { days: { Day }, longest_ms: number, max_concurrent: number, sessions: number }

export type Hour = { date: string, hour: number, cost: number, tokens: number, messages: number }

export type Session = {
	id: string,
	client: string,
	title: string?,
	project: string?,
	path: string?,
	models: { string },
	cost: number,
	tokens: number,
	messages: number,
	first: number,
	last: number,
}

-- One quota window. `used` is 0-1; `window` its length in seconds when known.
export type Meter = { label: string, used: number, resets: number?, window: number? }

export type Limit = { id: string, provider: string, plan: string?, meters: { Meter } }

export type Problem = { kind: "missing" | "timeout" | "failed" | "format", detail: string? }

export type Source<T> = { data: T?, at: number?, loading: boolean, problem: Problem? }

export type Period = "today" | "week" | "month" | "all"

-- Dates `from` to `to`, both included; "" is open.
export type Range = { from: string, to: string }

local VERSION = 2
local POLL_MS = 5 * 60 * 1000
local TIMEOUT_MS = 3 * 60 * 1000

local M = {}

M.graph = { loading = false } :: Source<Graph>
M.hours = { loading = false } :: Source<{ Hour }>
M.limits = { loading = false } :: Source<{ Limit }>
M.sessions = {
	today = { loading = false },
	week = { loading = false },
	month = { loading = false },
	all = { loading = false },
} :: { [string]: Source<{ Session }> }

-- Parsing --------------------------------------------------------------------

-- Seconds since the epoch of `2026-12-23T14:20:00+00:00` (or `Z`), or of a bare
-- date's midnight UTC, by the days-from-civil algorithm: `os.time` with a table
-- reads local time.
local function epoch(iso: any): number?
	if type(iso) ~= "string" then
		return nil
	end
	if string.match(iso, "^%d+-%d+-%d+$") then
		iso ..= "T00:00:00Z"
	end
	local y, mo, d, h, mi, s, rest = string.match(iso, "^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)(.*)$")
	if not (y and mo and d and h and mi and s) then
		return nil
	end
	local year, month = tonumber(y) :: number, tonumber(mo) :: number
	if month <= 2 then
		year -= 1
	end
	local era = year // 400
	local yoe = year - era * 400
	local doy = (153 * (if month > 2 then month - 3 else month + 9) + 2) // 5 + (tonumber(d) :: number) - 1
	local days = era * 146097 + yoe * 365 + yoe // 4 - yoe // 100 + doy - 719468
	local at = days * 86400 + (tonumber(h) :: number) * 3600 + (tonumber(mi) :: number) * 60 + (tonumber(s) :: number)
	local sign, oh, om = string.match(rest or "", "([+-])(%d%d):?(%d%d)$")
	if sign and oh and om then
		local offset = (tonumber(oh) :: number) * 3600 + (tonumber(om) :: number) * 60
		at += if sign == "+" then -offset else offset
	end
	return at
end

-- tokscale leaves out what it can't price or count: that is none, not an error.
local function num(v: any): number
	return if type(v) == "number" then v else 0
end

local function name(v: any): string
	return if type(v) == "string" and v ~= "" then v else "unknown"
end

local function parse_graph(data: any): Graph
	local days: { Day } = {}
	for _, entry in data.contributions do
		local usage: { Usage } = {}
		for _, c in entry.clients do
			local t = c.tokens or {}
			local input, output = num(t.input), num(t.output) + num(t.reasoning)
			local read, write = num(t.cacheRead), num(t.cacheWrite)
			table.insert(usage, {
				client = name(c.client),
				model = name(c.modelId),
				input = input,
				output = output,
				cache_read = read,
				cache_write = write,
				tokens = input + output + read + write,
				messages = num(c.messages),
				cost = num(c.cost),
			})
		end
		table.insert(days, { date = entry.date, usage = usage, active_ms = num(entry.activeTimeMs) })
	end
	table.sort(days, function(a, b)
		return a.date < b.date
	end)
	local time = data.timeMetrics or {}
	return {
		days = days,
		longest_ms = num(time.longestContinuousMs),
		max_concurrent = num(time.maxConcurrentSessions),
		sessions = num(time.sessionCount),
	}
end

local function parse_hours(data: any): { Hour }
	local out: { Hour } = {}
	for _, e in data.entries do
		local date, hour = string.match(e.hour, "^(%d+-%d+-%d+) (%d+)")
		if date and hour then
			table.insert(out, {
				date = date,
				hour = tonumber(hour) :: number,
				cost = num(e.cost),
				tokens = num(e.input) + num(e.output) + num(e.cacheRead) + num(e.cacheWrite),
				messages = num(e.messageCount),
			})
		end
	end
	return out
end

-- Agents put status glyphs from the private use area in terminal titles.
local function clean(title: any): string?
	if type(title) ~= "string" then
		return nil
	end
	local out: { string } = {}
	if utf8.len(title) then
		for _, code in utf8.codes(title) do
			local private = (code >= 0xE000 and code <= 0xF8FF) or code >= 0xF0000
			table.insert(out, if private or code < 32 then " " else utf8.char(code))
		end
	end
	local text = string.gsub(table.concat(out), "%s+", " ")
	text = string.gsub(string.gsub(text, "^ ", ""), " $", "")
	return if text ~= "" then text else nil
end

local function parse_sessions(data: any): { Session }
	local out: { Session } = {}
	for _, s in data.sessions do
		local client, cost, messages = name(s.client), num(s.cost), num(s.messageCount)
		if messages > 0 or cost > 0 then
			table.insert(out, {
				id = client .. "/" .. tostring(s.sessionId),
				client = client,
				title = clean(s.title),
				project = s.workspace,
				path = s.workspacePath,
				models = s.models or {},
				cost = cost,
				tokens = num(s.input) + num(s.output) + num(s.reasoning) + num(s.cacheRead) + num(s.cacheWrite),
				messages = messages,
				first = num(s.firstActiveMs) / 1000,
				last = num(s.lastActiveMs) / 1000,
			})
		end
	end
	return out
end

local WINDOWS = { session = 5 * 3600, ["5h"] = 5 * 3600, weekly = 7 * 86400 }
local METER_NAMES = { ["5h"] = "Session", weekly = "Weekly" }

local function parse_limits(data: any): { Limit }
	local out: { Limit } = {}
	local seen: { [string]: number } = {}
	for _, entry in data do
		local provider = tostring(entry.provider)
		local n = (seen[provider] or 0) + 1
		seen[provider] = n
		local meters: { Meter } = {}
		for _, m in entry.metrics or {} do
			local used = m.used_percent or (if m.remaining_percent then 100 - m.remaining_percent else nil)
			if type(used) == "number" then
				local label = name(m.label)
				local key = string.lower(label)
				-- A model's own quota ("Fable") renews with the weekly one.
				local resets = epoch(m.resets_at)
				local window = WINDOWS[key]
				if not window and provider == "Claude" and resets then
					window = WINDOWS.weekly
				end
				table.insert(meters, {
					label = METER_NAMES[key] or label,
					used = math.clamp(used / 100, 0, 1),
					resets = resets,
					window = window,
				})
			end
		end
		if #meters > 0 then
			-- Accounts are told apart by number: their emails never leave this function.
			table.insert(out, {
				id = provider .. n,
				provider = if n > 1 then provider .. " " .. n else provider,
				plan = if type(entry.plan) == "string" then entry.plan else nil,
				meters = meters,
			})
		end
	end
	return out
end

-- Disk snapshot --------------------------------------------------------------

local function snapshot(name: string): string
	return tern.plugin.data .. "/" .. name .. ".json"
end

local function restore(name: string, source: Source<any>)
	local path = snapshot(name)
	if not tern.fs.exists(path) then
		return
	end
	-- A torn or older snapshot is worth nothing: the scan that follows replaces it.
	local ok, saved = pcall(function()
		return tern.json.decode(tern.fs.read(path))
	end)
	if ok and type(saved) == "table" and saved.version == VERSION then
		source.data, source.at = saved.data, saved.at
	end
end

local function persist(name: string, source: Source<any>)
	local ok, err = pcall(function()
		tern.fs.mkdir(tern.plugin.data)
		tern.fs.write(snapshot(name), tern.json.encode({ version = VERSION, at = source.at, data = source.data }))
	end)
	if not ok then
		tern.log.warn("tokscale: snapshot not saved:", err)
	end
end

-- Running tokscale -----------------------------------------------------------

-- The program to start, by its full path when this process's PATH has it.
-- Windows needs that: npm installs `tokscale` as a `.cmd` shim, which a bare name
-- doesn't find. Elsewhere Tern looks a bare name up on the login shell's PATH,
-- which has what a desktop launcher's lacks, and misses one set for this launch.
local function program(): string?
	local windows = tern.runtime.os == "windows"
	local names: { string } = if windows then { "tokscale.exe", "tokscale.cmd" } else { "tokscale" }
	for dir in string.gmatch(tern.getenv("PATH") or "", if windows then "[^;]+" else "[^:]+") do
		for _, name in names do
			local path = dir .. (if windows then "\\" else "/") .. name
			if tern.fs.exists(path) then
				return path
			end
		end
	end
	return if windows then nil else "tokscale"
end

local listeners: { [() -> ()]: boolean } = {}

local function notify()
	for listener in table.clone(listeners) do
		listener()
	end
end

type Job = { name: string, args: { string }, source: Source<any>, parse: (any) -> any, volatile: boolean? }

local function run(job: Job, done: () -> ())
	local source = job.source
	local function finish(problem: Problem?)
		source.loading = false
		source.problem = problem
		done()
		notify()
	end
	local exe = program()
	if not exe then
		return finish({ kind = "missing" })
	end
	local argv = { exe }
	table.move(job.args, 1, #job.args, 2, argv)
	local started, err = pcall(function()
		tern.process.run(argv, { timeout_ms = TIMEOUT_MS }, function(result: ProcessResult)
			if result.timed_out then
				return finish({ kind = "timeout" })
			elseif result.status ~= 0 then
				local text = if result.stderr ~= "" then result.stderr else result.stdout
				return finish({ kind = "failed", detail = string.sub(string.gsub(text, "%s+$", ""), -1200) })
			end
			local ok, data = pcall(function()
				return job.parse(tern.json.decode(result.stdout))
			end)
			if not ok then
				tern.log.warn("tokscale:", job.name, data)
				return finish({ kind = "format" })
			end
			source.data, source.at = data, os.time()
			if not job.volatile then
				persist(job.name, source)
			end
			finish(nil)
		end)
	end)
	if not started then
		finish({ kind = "missing", detail = tostring(err) })
	end
end

local queue: { Job } = {}
local scanning = false

local function drain()
	local job = if scanning then nil else table.remove(queue, 1)
	if job then
		scanning = true
		run(job, function()
			scanning = false
			drain()
		end)
	end
end

local function scan(job: Job)
	if not job.source.loading then
		job.source.loading = true
		table.insert(queue, job)
		drain()
	end
end

local FLAGS = { today = "--today", week = "--week", month = "--month" }

local function scan_sessions(period: string)
	local args = { "sessions", "--json" }
	if FLAGS[period] then
		table.insert(args, FLAGS[period])
	end
	scan({ name = "sessions-" .. period, args = args, source = M.sessions[period], parse = parse_sessions })
end

-- Sessions of a day or month someone picked, newest last. The CLI cuts each
-- session's cost to the range, so they add up to the range's own total.
local RANGES = 12
type Picked = { range: Range, source: Source<{ Session }> }
local picked: { Picked } = {}

local function scan_range(entry: Picked)
	scan({
		name = "range",
		args = { "sessions", "--json", "--since", entry.range.from, "--until", entry.range.to },
		source = entry.source,
		parse = parse_sessions,
		volatile = true,
	})
end

local function scan_limits()
	-- Asks the providers over the network, so it never waits behind a local scan.
	if not M.limits.loading then
		M.limits.loading = true
		run({
			name = "limits",
			args = { "usage", "--json", "--no-spinner" },
			source = M.limits,
			parse = parse_limits,
		}, function() end)
	end
end

-- Public ---------------------------------------------------------------------

local wanted: { [string]: boolean } = {}

-- Whether `source` was read before today began: what it says of "today" and the
-- days counted from it is about another day.
function M.old(source: Source<any>): boolean
	return source.at ~= nil and os.date("%Y-%m-%d", source.at :: number) ~= os.date("%Y-%m-%d")
end

-- Loads the sessions of `period` unless they are fresh; they reload with the
-- rest from then on.
function M.want_sessions(period: Period)
	wanted[period] = true
	local source = M.sessions[period]
	if not source.at or M.old(source) or os.time() - source.at > POLL_MS / 1000 then
		scan_sessions(period)
	end
end

-- The sessions between two dates, loading them when they aren't kept.
function M.range_sessions(range: Range): Source<{ Session }>
	for _, entry in picked do
		if entry.range.from == range.from and entry.range.to == range.to then
			return entry.source
		end
	end
	local entry: Picked = { range = range, source = { loading = false } }
	table.insert(picked, entry)
	if #picked > RANGES then
		table.remove(picked, 1)
	end
	scan_range(entry)
	return entry.source
end

function M.refresh()
	scan({ name = "graph", args = { "graph", "--no-spinner" }, source = M.graph, parse = parse_graph })
	scan({ name = "hours", args = { "hourly", "--json", "--no-spinner" }, source = M.hours, parse = parse_hours })
	for period in wanted do
		scan_sessions(period)
	end
	-- Past days don't change.
	local today = os.date("%Y-%m-%d")
	for _, entry in picked do
		if entry.range.to >= today or entry.source.problem then
			scan_range(entry)
		end
	end
	scan_limits()
end

-- Whether anything is loading.
function M.busy(): boolean
	if M.graph.loading or M.hours.loading or M.limits.loading then
		return true
	end
	for _, source in M.sessions do
		if source.loading then
			return true
		end
	end
	return false
end

local timer: TimerHandle? = nil

local function poll()
	timer = tern.timer(POLL_MS, function()
		M.refresh()
		notify()
		poll()
	end)
end

local restored = false

-- Calls `listener` after every change, until the returned function is called.
-- Data loads and refreshes only while someone listens.
function M.subscribe(listener: () -> ()): () -> ()
	if not restored then
		restored = true
		restore("graph", M.graph)
		restore("hours", M.hours)
		restore("limits", M.limits)
		for period, source in M.sessions do
			restore("sessions-" .. period, source)
		end
	end
	listeners[listener] = true
	if not timer then
		M.refresh()
		poll()
	end
	return function()
		listeners[listener] = nil
		if timer and next(listeners) == nil then
			timer:cancel()
			timer = nil
			table.clear(wanted)
		end
	end
end

return M
