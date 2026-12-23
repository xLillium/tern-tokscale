-- Renders the film with its score:
--    tern film --run film/render.lua OUT.mp4 [--draft]
-- The edit is resolved first, so every sound lands where the picture does.
local h = film.host

-- `\\?\C:\…` paths from Windows take no forward slashes.
local function plain(path)
	return (string.gsub(string.gsub(path, "^\\\\%?\\", ""), "\\", "/"))
end

local function run(...)
	h.run({ h.bin, "film", ... }, { inherit = true })
end

local function main(args)
	local out, draft = nil, false
	for _, arg in ipairs(args) do
		if arg == "--draft" then
			draft = true
		else
			out = arg
		end
	end
	assert(out, "usage: tern film --run film/render.lua OUT.mp4 [--draft]")

	local work = plain(h.temp("tokscale-film"))
	local function at(name)
		return plain(film.root) .. "/" .. name
	end
	run(at("film.lua"), "--plan", work .. "/plan.json")
	local plan = h.decode(h.read(work .. "/plan.json"))
	for _, cue in ipairs(plan.cues) do
		if cue.dur == 0 then
			cue.dur = nil
		end
	end
	h.write(work .. "/cues.json", h.json({ bpm = plan.bpm, tail = plan.tail, sections = plan.sections, cues = plan.cues }))
	run("--run", at("score.lua"), work .. "/cues.json", work .. "/score.wav")
	h.write(work .. "/data.json", h.json({ music = work .. "/score.wav" }))
	local render = { at("film.lua"), "--data", work .. "/data.json", "--out", out }
	if draft then
		table.insert(render, "--draft")
	end
	run(unpack(render))
end

return { main = main }
