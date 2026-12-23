-- The launch film. Every frame is the plugin itself in a headless Tern, on the
-- demo data; film/README.md says how to render it.
--
-- Time is in beats: at 120 BPM a beat is half a second. `look` is a point of the
-- window in CSS pixels, `zoom` the output pixels one of them takes.
local BEATS = {
	reveal = 8,
	race = 12,
	lanes = 16,
	sheet = 20,
	spend = 24,
	ledger = 36,
	habits = 44,
	year = 51,
	themes = 56,
	phone = 60,
	card = 76,
	stop = 96,
}
local SWING, WHIP = 0.5, 640

-- Windows hands out `\\?\C:\…`, where `..` means nothing: cut the path instead.
local package = string.gsub(string.gsub(film.root, "^\\\\%?\\", ""), "\\", "/")
package = assert(string.match(package, "^(.+)/film$"), "film.lua belongs in the package's film folder")

local movie = film({ bpm = 120, fps = 60, width = 1920, height = 1080, fadeIn = 1.5, fadeOut = 2, tail = 2.5 })

-- Takes ----------------------------------------------------------------------

-- Opens the block and waits for the numbers.
local function take(name, options)
	local source = { width = 1180, height = 760, scale = 4, radius = 11, dark = true }
	for key, value in pairs(options or {}) do
		source[key] = value
	end
	local shot = movie:take(name, source)
	shot:before(
		'theme dark "anthracite"',
		string.format("plugins load %q", package),
		"new-blocks ask",
		"tab new",
		"new-blocks shell",
		"wait 300",
		"type Tokscale",
		"wait 200",
		"key Enter",
		'plugins expect "Updated "',
		"expect-node .k-cause",
		"wait 900"
	)
	return shot
end

local ROWS = { "wait 150", "expect-node .k-row", "wait 300" }

local function press(shot, ...)
	for _, key in ipairs({ ... }) do
		shot:before("key " .. key, unpack(ROWS))
	end
	return shot
end

local function desk(name)
	return take(name):before("decorations lights")
end

-- The page that opens first, then every limit in its drawer.
local now = desk("now"):track("bar", ".k-window .k-bar"):track("sheet", ".sf-drawer, .k-sheet", "first")
now:at(BEATS.sheet):key("l"):finish(BEATS.spend + 1)

-- A month, walked back a day a beat. The days are read beforehand: the film is
-- about the picture changing, not about a disk.
local spend = press(desk("spend"), "s", "3", "ArrowLeft", "ArrowLeft", "ArrowLeft", "ArrowLeft", "ArrowLeft", "ArrowLeft", "ArrowLeft", "Escape")
for i = 0, 6 do
	spend:at(3 + i):key("ArrowLeft"):cue("tick", { gain = i / 2 })
end
spend:finish(BEATS.ledger - BEATS.spend + 1)

-- The same month by project, model, agent and session.
local ledger = press(desk("ledger"), "s", "3", "Tab", "Tab", "Tab", "Tab", "PageDown")
ledger:before("wait 500")
for i = 1, 2 do
	ledger:at(i):key("Tab"):cue("pop")
end
for i = 0, 3 do
	ledger:at(4 + i / 2):key("ArrowDown"):cue("tap")
end
ledger:finish(BEATS.habits - BEATS.ledger + 1)

local habits = desk("habits"):before("key h", "wait 1200", "move 1100 60")
habits:finish(BEATS.year - BEATS.habits + 1)

local year = desk("year"):before("key h", "wait 600", "key End", "wait 900", "move 1100 60")
year:finish(BEATS.themes - BEATS.year + 1)

-- One look a beat: the block has no colors of its own.
local LOOKS = { 'light "light-paper"', 'dark "dark-nord"', 'light "light-lavender"', 'dark "dark-gruvbox"' }
local themes = desk("themes")
for i, look in ipairs(LOOKS) do
	local appearance = string.match(look, "^%a+")
	themes:before("theme " .. look)
	themes:at(i - 1):sync("theme " .. look):sync("appearance " .. appearance):sync("wait 250"):cue("tick", { pan = i / 4 - 0.6 })
end
themes:before('theme dark "anthracite"', "appearance dark", "wait 300")
themes:finish(BEATS.phone - BEATS.themes + 1)

-- The same block under a thumb.
local phone = take("phone", { width = 390, height = 844, scale = 5, radius = 47 })
phone:before("phone on", "home-indicator 34", "wait 900")
phone:before('click ".k-thumb .k-tab:nth-child(2)"', unpack(ROWS))
phone:before('click ".k-scope .sf-tab:nth-child(3)"', unpack(ROWS))
phone:before('expect-node ".k-many"', "wait 600", 'click ".k-step .k-arrow"', 'expect-node ".k-step .k-more"', unpack(ROWS))
phone:before('click ".k-step .k-more"', unpack(ROWS))
phone:before('click ".k-thumb .k-tab:nth-child(1)"', 'plugins expect "Updated "', "wait 900")
phone:at(3):click(".k-thumb .k-tab:nth-child(2)"):cue("pop")
phone:at(5):click(".k-step .k-arrow"):cue("pop")
phone:at(7):click(".k-row.k-tap"):cue("send")
phone:at(9.5):click(".k-shut .k-arrow:last-child"):cue("tap")
phone:at(10.5):click(".k-thumb .k-tab:nth-child(3)"):cue("pop")
phone:at(11.25):run("move 195 500")
for i = 0, 23 do
	phone:at(11.5 + i / 24):run("wheel 0 32")
end
phone:finish(BEATS.card - BEATS.phone + 1)

-- Camera ---------------------------------------------------------------------

-- Leaves on a beat, arrives `over` beats later, and creeps in while it rests.
local function path(first, ...)
	local keys, zoom, since = { first }, first.zoom, first.beat
	if first.from then
		-- In sideways at full speed; the shot before left the same way.
		local x, y = first.look[1], first.look[2]
		table.insert(keys, { beat = since + SWING, look = { x, y }, ease = "out" })
		first.look, first.from, since = { x - WHIP, y }, nil, since + SWING
	end
	for _, move in ipairs({ ... }) do
		if move.on > since then
			zoom = zoom * (1 + 0.014 * math.min(move.on - since, 6))
			table.insert(keys, { beat = move.on, zoom = zoom, ease = "linear" })
		end
		move.beat, move.ease = move.on + (move.over or 0.7), move.ease or "out"
		move.on, move.over = nil, nil
		table.insert(keys, move)
		zoom, since = move.zoom or zoom, move.beat
	end
	return keys
end

local function arrive(at, x, y, key)
	key.beat, key.look, key.aperture, key.from = at, { x, y }, key.aperture or 12, "side"
	return key
end

local function leave(at, x, y)
	return { on = at - SWING, over = SWING, look = { x + WHIP, y }, ease = "in" }
end

local function whip(at)
	return { beat = at - 0.25, kind = "whip" }
end

local B = BEATS
local clock = {}
for i = 0, 7 do
	table.insert(clock, { beat = i, kind = "tick", gain = 4 + i / 2, pan = if i % 2 == 0 then -0.35 else 0.35 })
end
for _, beat in ipairs({ 6.5, 7.25, 7.5, 7.75 }) do
	table.insert(clock, { beat = beat, kind = "tick", gain = 5 })
end

-- The number, then the time it stands for: solid while it lasts, hatched after.
movie:shot("now", 0, B.reveal, {
	camera = path(
		{ beat = 0, look = { 186, 212 }, zoom = 5.4, pitch = 0, yaw = 0, aperture = 14 },
		{ on = 3, over = 1.4, look = { 150, 292, 0 }, zoom = 4.6, pitch = 34, yaw = -16, ease = "inout" },
		{ on = 4.5, over = 3.2, look = { 380, 306, 12 }, zoom = 4.4, ease = "inout" }
	),
	lifts = { { track = "bar", radius = 4, height = { { 4.6, 0 }, { 5.6, 16 }, { 8, 22 } } } },
	cues = clock,
})
movie:shot("now", B.reveal, B.race, {
	start = B.reveal,
	camera = path(
		{ beat = B.reveal, look = { 420, 330 }, zoom = 2.3, pitch = 34, yaw = -18, aperture = 8 },
		{ on = B.reveal, over = 3, look = { 590, 384 }, zoom = 1.36, pitch = 26, yaw = -9 }
	),
	cues = { { beat = B.reveal, kind = "hit" } },
})
-- Along today's line to where it stands, far over yesterday's.
movie:shot("now", B.race, B.lanes, {
	start = B.race,
	camera = path(
		{ beat = B.race, look = { 850, 285 }, zoom = 4.4, pitch = 36, yaw = 15, aperture = 13 },
		{ on = B.race, over = 2.4, look = { 1000, 180 }, zoom = 4.6, ease = "inout" },
		{ on = B.lanes - 0.9, over = 0.9, look = { 640, 192 }, zoom = 3.7, ease = "inout" }
	),
	cues = { { beat = B.race, kind = "land" } },
})
movie:shot("now", B.lanes, B.sheet, {
	start = B.lanes,
	camera = path(
		{ beat = B.lanes, look = { 230, 470 }, zoom = 3.9, pitch = 40, yaw = -15, aperture = 13 },
		{ on = B.lanes + 0.6, over = 3.2, look = { 860, 560 }, zoom = 3.2, ease = "inout" }
	),
	cues = { { beat = B.lanes, kind = "fail", gain = -4 } },
})
movie:shot("now", B.sheet, B.spend, {
	start = B.sheet,
	camera = path(
		{ beat = B.sheet, look = { 800, 330 }, zoom = 1.9, pitch = 30, yaw = 15, aperture = 10 },
		{ on = B.sheet, over = 1, look = { 1010, 240 }, zoom = 3.1 },
		{ on = B.sheet + 1.4, over = 1.8, look = { 1010, 520 }, zoom = 3.4, ease = "inout" },
		leave(B.spend, 1010, 520)
	),
	cues = { { beat = B.sheet, kind = "send" }, whip(B.spend) },
})

-- Where it went. The camera walks back with the days, then reads one.
movie:shot("spend", B.spend, B.ledger, {
	camera = path(
		arrive(B.spend, 330, 220, { zoom = 2.7, pitch = 36, yaw = -14 }),
		{ on = B.spend + 1.2, over = 1.4, look = { 820, 400 }, zoom = 2.5, ease = "inout" },
		{ on = B.spend + 3, over = 0.6, look = { 960, 420 }, zoom = 3.3 },
		{ on = B.spend + 4.6, over = 2.4, look = { 790, 420 }, zoom = 3.4, ease = "inout" },
		{ on = B.spend + 8, over = 0.9, look = { 220, 180 }, zoom = 3.9, ease = "inout" },
		leave(B.ledger, 232, 180)
	),
	cues = { whip(B.ledger) },
})
movie:shot("ledger", B.ledger, B.habits, {
	camera = path(
		arrive(B.ledger, 330, 250, { zoom = 2.7, pitch = 38, yaw = 14 }),
		{ on = B.ledger + 3, over = 1.1, look = { 800, 300 }, zoom = 2.6, ease = "inout" },
		{ on = B.ledger + 5.8, over = 0.9, look = { 960, 330 }, zoom = 3.1, yaw = 10 },
		leave(B.habits, 960, 330)
	),
	cues = { whip(B.habits) },
})

-- The habit in one sentence, then the week it came from, hour by hour.
movie:shot("habits", B.habits, B.year, {
	camera = path(
		arrive(B.habits, 400, 150, { zoom = 2.35, pitch = 24, yaw = -12 }),
		{ on = B.habits + 2.4, over = 1.2, look = { 260, 450 }, zoom = 3.4, pitch = 52, yaw = -20, ease = "inout" },
		{ on = B.habits + 3.6, over = 3.2, look = { 830, 440 }, zoom = 3.2, pitch = 48, yaw = 12, ease = "inout" }
	),
})
movie:shot("year", B.year, B.themes, {
	start = 0,
	camera = path(
		{ beat = B.year, look = { 170, 590 }, zoom = 3.5, pitch = 50, yaw = 18, aperture = 14 },
		{ on = B.year, over = 4.4, look = { 900, 560 }, zoom = 2.5, pitch = 40, yaw = 8, ease = "inout" }
	),
	cues = { { beat = B.year, kind = "land" } },
})
movie:shot("themes", B.themes, B.phone, {
	camera = path(
		{ beat = B.themes, look = { 590, 376 }, zoom = 1.42, pitch = 22, yaw = 10, aperture = 6 },
		{ on = B.themes, over = 3.5, look = { 590, 376 }, zoom = 1.3, pitch = 16, yaw = -8, ease = "linear" },
		leave(B.phone, 590, 376)
	),
	cues = { whip(B.phone) },
})
movie:shot("phone", B.phone, B.card, {
	camera = path(
		arrive(B.phone, 195, 422, { zoom = 1.22, pitch = 20, yaw = -22, aperture = 8 }),
		{ on = B.phone + 1.4, over = 1.2, look = { 195, 700 }, zoom = 2.7, pitch = 28, yaw = -16, ease = "inout" },
		{ on = B.phone + 3.2, over = 1, look = { 195, 330 }, zoom = 2.4, ease = "inout" },
		{ on = B.phone + 5.4, over = 0.8, look = { 195, 640 }, zoom = 2.6, ease = "inout" },
		{ on = B.phone + 7.2, over = 1, look = { 195, 420 }, zoom = 2.1, pitch = 24, yaw = 14 },
		{ on = B.phone + 10, over = 1, look = { 195, 420 }, zoom = 1.9, pitch = 26, yaw = 10, ease = "inout" },
		{ on = B.phone + 12.6, over = 3, look = { 195, 422 }, zoom = 1.24, pitch = 12, yaw = -8, ease = "inout" }
	),
})

movie.card = {
	from = B.card,
	to = B.stop,
	title = "Tokscale for Tern",
	icon = package .. "/assets/logo.svg",
	hinge = "shouldn't",
	claims = {
		{ beat = B.card + 1.5, who = "Limits", what = "catch you out." },
		{ beat = B.card + 4.5, who = "Spending", what = "be a mystery." },
		{ beat = B.card + 7.5, who = "Dashboards", what = "need a browser." },
	},
	install = { beat = B.card + 9.5, text = "tern plugin install github.com/xLillium/tern-tokscale" },
}
movie:cue(B.card, "hit")

movie.sections = {
	{ name = "clock", bars = 2, kind = "intro" },
	{ name = "now", bars = 4, kind = "groove", level = 1, enter = "drop", exit = "fill" },
	{ name = "spend", bars = 5, kind = "groove", level = 2, enter = "drop", exit = "fill" },
	{ name = "habits", bars = 3, kind = "groove", level = 3, enter = "drop" },
	{ name = "themes", bars = 1, kind = "build" },
	{ name = "phone", bars = 3, kind = "groove", level = 3, enter = "drop" },
	{ name = "breath", bars = 1, kind = "groove", level = 1, thin = true, exit = "stop" },
	{ name = "card", bars = 5, kind = "outro" },
}

-- film/render.lua fills this in once it has scored the cut.
if film.data then
	movie.music, movie.silent = film.data.music, true
end
return movie
