--!strict
-- Small helpers every view uses.

local ui = tern.ui

local M = {}

type Props = { [string]: any }

local names: { [string]: string } = {}

-- One element: `content` is its text or its children. A plain table, not
-- `ui.el`: checking arguments at every level doubles the time a view takes.
-- Every class gets `k-` in front: Tern's own kinds use short ones inside.
function M.E(class: string, content: (string | { Node })?, props: Props?): Node
	local p: Props = props or {}
	local name = names[class]
	if not name then
		name = string.gsub(class, "[^ ]+", "k-%0")
		names[class] = name
	end
	p.tag = p.tag or "div"
	p.class = name
	if type(content) == "string" then
		p.text = content
		return { k = "el", p = p }
	end
	return { k = "el", p = p, c = content :: { Node }? }
end
local E = M.E

function M.icon(name: string): Node
	return ui.node("icon", { name = name })
end

-- Something to press. `act` comes back as the event's action; `label` is its
-- accessible name when its text doesn't say enough.
function M.tap(class: string, act: string, content: { Node }, label: string?, props: Props?): Node
	local p: Props = props or {}
	p.actions = { click = act }
	p.aria = label
	p.attrs = p.attrs or { role = "button" }
	return E("tap " .. class, content, p)
end

-- A keycap, shown where there is a keyboard.
function M.cap(key: string): Node
	return E("cap", key, { attrs = { ["aria-hidden"] = true } })
end

local LOGOS = {
	claude = "app-claude",
	codex = "app-codex",
	omp = "app-omp",
	hermes = "app-hermes",
	gemini = "provider-google",
	antigravity = "provider-google",
	copilot = "provider-github-copilot",
	anthropic = "app-claude",
	openai = "provider-openai",
	google = "provider-google",
	zai = "provider-zai",
	deepseek = "provider-deepseek",
	xai = "provider-xai",
	mistral = "provider-mistral",
	moonshot = "provider-moonshot",
	qwen = "provider-qwen-portal",
	minimax = "provider-minimax",
	opencode = "provider-opencode",
	cursor = "provider-cursor",
	droid = "provider-factory-droid",
	kilo = "provider-kilo",
	kimi = "provider-kimi-code",
}

-- The mark of an agent, provider or model maker.
function M.logo(id: string): string
	return LOGOS[string.lower(string.match(id, "^[%w]+") or id)] or "terminal"
end

-- `0.4%` of something is "<1%", and 99.7% isn't all of it.
function M.percent(n: number): string
	if n > 0 and n < 0.01 then
		return "<1%"
	elseif n < 1 and n > 0.99 then
		return "99%"
	end
	return tostring(math.round(n * 100)) .. "%"
end

local kept: { [string]: { deps: { any }, value: any } } = {}

-- The last result of `make`, until something in `deps` is another value.
-- `view` runs after every key, its numbers change with a scan.
function M.memo<T>(name: string, deps: { any }, make: () -> T): T
	local last = kept[name]
	if last and #last.deps == #deps then
		local same = true
		for i, dep in deps do
			same = same and last.deps[i] == dep
		end
		if same then
			return last.value
		end
	end
	local value = make()
	kept[name] = { deps = deps, value = value }
	return value
end

-- An empty, failed or first-loading view: what is going on, and what to do.
function M.notice(name: string, title: string, detail: string, busy: boolean?): Node
	return E("notice", {
		if busy then ui.node("spinner", { style = "dots" }) else M.icon(name),
		E("", { E("t strong", title), E("t quiet", detail) }),
	}, { attrs = { role = "status" } })
end

return M
