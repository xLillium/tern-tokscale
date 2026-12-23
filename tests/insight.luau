--!strict
-- The arithmetic people act on. Run from the repository: `luau tests/insight.luau`

local insight = require("../lib/insight")
local store = require("../lib/store")

local HOUR, DAY = 3600, 86400
local failed = 0

local function test(name: string, body: () -> ())
	local ok, err = pcall(body :: () -> any)
	print((if ok then "ok    " else "FAIL  ") .. name)
	if not ok then
		failed += 1
		print("      " .. tostring(err))
	end
end

local function equal(got: any, want: any)
	if got ~= want then
		error(string.format("expected %s, got %s", tostring(want), tostring(got)), 2)
	end
end

local function near(got: number, want: number, within: number)
	if math.abs(got - want) > within then
		error(string.format("expected %s within %s, got %s", tostring(want), tostring(within), tostring(got)), 2)
	end
end

-- The only quota of one provider: `used` of a window that renews in `left` seconds.
local function quota(used: number, window: number?, left: number?, read: number?): insight.Quota
	local now = os.time()
	local meter = { label = "Session", used = used, window = window, resets = if left then now + left else nil }
	return insight.quotas({ { id = "Claude1", provider = "Claude", meters = { meter } } }, read or now)[1]
end

local function hour(date: string, at: number, cost: number): store.Hour
	return { date = date, hour = at, cost = cost, tokens = 0, messages = 1 }
end

test("a limit used faster than its window passes runs out before it renews", function()
	-- 80% after 3 of 5 hours: the rest lasts 45 minutes of the 2 hours left.
	local q = quota(0.8, 5 * HOUR, 2 * HOUR)
	equal(q.state, "dry")
	near(q.dry_at :: number, os.time() + 45 * 60, 2)
end)

test("a limit used slower than its window passes lasts", function()
	equal(quota(0.4, 5 * HOUR, 2 * HOUR).state, "lasts")
end)

test("a forecast counts from when the limit was read, not from now", function()
	-- The same reading, 10 minutes old: the end hasn't moved, it is only closer.
	local now = os.time()
	local q = quota(0.8, 5 * HOUR, 2 * HOUR - 600, now - 600)
	near(q.dry_at :: number, now + 45 * 60 - 600, 2)
end)

test("a limit runs out only at 100%", function()
	equal(quota(0.996, 5 * HOUR, 2 * HOUR).state, "dry")
	equal(quota(1, 5 * HOUR, 2 * HOUR).state, "out")
end)

test("no forecast without a renewal date, or once it has passed", function()
	equal(quota(0.97, nil, nil).state, "open")
	equal(quota(0.97, 5 * HOUR, -60).state, "renewed")
end)

test("a forecast more than a day away is rounded to the hour", function()
	local q = quota(0.6, 7 * DAY, 4 * DAY)
	equal(q.state, "dry")
	equal((q.dry_at :: number) % HOUR, 0)
end)

test("the most pressing limit comes first", function()
	local now = os.time()
	local function meter(label: string, used: number, window: number, left: number): store.Meter
		return { label = label, used = used, window = window, resets = now + left }
	end
	local quotas = insight.quotas({
		{ id = "a", provider = "Codex", meters = { meter("Weekly", 0.2, 7 * DAY, 2 * DAY) } },
		{ id = "b", provider = "Claude", meters = { meter("Weekly", 0.7, 7 * DAY, 4 * DAY), meter("Session", 0.8, 5 * HOUR, 2 * HOUR) } },
	}, now)
	equal(quotas[1].name, "Claude session")
	equal(quotas[2].name, "Claude weekly")
	equal(quotas[3].name, "Codex weekly")
end)

test("today is compared with yesterday up to this time of day", function()
	local clock = os.date("*t") :: any
	local yesterday = insight.date(-1)
	local hours = { hour(yesterday, 0, 24), hour(insight.date(0), 0, 10) }
	-- Something later yesterday than the clock shows now doesn't count.
	if clock.hour < 23 then
		table.insert(hours, hour(yesterday, 23, 1000))
	end
	local change = insight.change(hours, "today") :: insight.Change
	near(change.before, if clock.hour == 0 then 24 * clock.min / 60 else 24, 0.5)
end)

test("dates step over months and years", function()
	equal(insight.shift("2026-12-31", 1), "2027-01-01")
	equal(insight.shift("2028-03-01", -1), "2028-02-29")
end)

test("small amounts are never shown as nothing", function()
	equal(insight.money(0), "$0.00")
	equal(insight.money(0.004), "<$0.01")
	equal(insight.money(1234.5), "$1,234.50")
	equal(insight.money(899.69, true), "$900")
end)

test("models read like their makers write them", function()
	equal(insight.model_name("claude-opus-5-6"), "Opus 5.6")
	equal(insight.model_name("gpt-6.3-astra"), "GPT-6.3 Astra")
	equal(insight.model_name("deepseek-v4"), "DeepSeek V4")
end)

if failed > 0 then
	error(failed .. " failed", 0)
end
