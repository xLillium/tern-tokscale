--!strict
-- Rows for "where it went": projects, models, agents and sessions of a range.

local el = require("./el")
local insight = require("./insight")
local store = require("./store")

type Range = store.Range
type Session = store.Session

export type Kind = "projects" | "models" | "agents" | "sessions"

export type Row = {
	kind: Kind,
	key: string,
	name: string,
	-- The exact id, folder or project behind the name.
	id: string?,
	sub: string,
	-- The names of a session's models.
	models: string?,
	icon: string,
	cost: number,
	tokens: number,
	messages: number,
	last: number?,
	slice: insight.Slice?,
	session: Session?,
	sessions: { Session }?,
	-- Cost of each of the last 14 days.
	trend: { number }?,
}

local M = {}

M.KINDS = {
	{ id = "projects", label = "Projects", one = "project" },
	{ id = "models", label = "Models", one = "model" },
	{ id = "agents", label = "Agents", one = "agent" },
	{ id = "sessions", label = "Sessions", one = "session" },
} :: { { id: Kind, label: string, one: string } }

local function session_row(s: Session): Row
	local models = {}
	for _, id in s.models do
		table.insert(models, insight.model_name(id))
	end
	local agent = insight.client_name(s.client)
	local project = if s.project then string.match(s.project, "[^/\\]+$") or s.project else nil
	return {
		kind = "sessions",
		key = s.id,
		name = s.title or (if project then agent .. " in " .. project else agent .. " session"),
		sub = (if s.title and project then project .. " · " else "") .. table.concat(models, ", "),
		models = table.concat(models, ", "),
		icon = el.logo(s.client),
		cost = s.cost,
		tokens = s.tokens,
		messages = s.messages,
		last = s.last,
		session = s,
	}
end
M.session_row = session_row

-- The parts every row of `days` needs beyond its totals: ids, makers, trends.
local function slices(days: { store.Day }, range: Range, models: boolean): { Row }
	local rows: { Row } = {}
	local by: { [string]: Row } = {}
	for _, s in insight.split(days, range, if models then "model" else "client") do
		local row: Row = {
			kind = if models then "models" else "agents",
			key = s.key,
			name = s.name,
			id = if models then nil else s.key,
			sub = "",
			icon = if models then "sparkle" else el.logo(s.key),
			cost = s.cost,
			tokens = s.tokens,
			messages = s.messages,
			slice = s,
			trend = table.create(14, 0),
		}
		by[s.key] = row
		table.insert(rows, row)
	end
	local slot: { [string]: number } = {}
	for i = 1, 14 do
		slot[insight.date(i - 14)] = i
	end
	for _, day in days do
		local i = slot[day.date]
		for _, u in day.usage do
			local row: Row? = by[if models then insight.model_name(u.model) else u.client]
			if row then
				if models and not row.id then
					local maker, name = insight.maker(u.model)
					row.id, row.sub = u.model, name
					row.icon = if maker == "other" then "sparkle" else el.logo(maker)
				end
				if i and row.trend then
					row.trend[i] += u.cost
				end
			end
		end
	end
	return rows
end

-- Rows of `kind`, dearest first; nil while their source has nothing.
function M.rows(kind: Kind, range: Range, sessions: { Session }?): { Row }?
	if kind == "models" or kind == "agents" then
		local graph = store.graph.data
		if not graph then
			return nil
		end
		return el.memo("rows-" .. kind, { graph, range.from, range.to }, function()
			return slices(graph.days, range, kind == "models")
		end)
	end
	if not sessions then
		return nil
	end
	return el.memo("rows-" .. kind, { sessions }, function()
		local rows: { Row } = {}
		if kind == "sessions" then
			for _, s in sessions do
				table.insert(rows, session_row(s))
			end
			table.sort(rows, function(a, b)
				return a.cost > b.cost
			end)
			return rows
		end
		for _, p in insight.projects(sessions) do
			table.insert(rows, {
				kind = "projects",
				key = p.key,
				name = p.name,
				id = p.path,
				sub = insight.count(#p.sessions, "session"),
				icon = "folder",
				cost = p.cost,
				tokens = p.tokens,
				messages = p.messages,
				last = p.last,
				sessions = p.sessions,
			})
		end
		return rows
	end)
end

local function matching(row: Row, sessions: { Session }): { Session }
	local out: { Session } = {}
	for _, s in sessions do
		local match = row.kind == "agents" and s.client == row.key
		if row.kind == "models" then
			for _, id in s.models do
				match = match or insight.model_name(id) == row.key
			end
		end
		if match then
			table.insert(out, s)
		end
	end
	table.sort(out, function(a, b)
		return a.cost > b.cost
	end)
	return out
end

-- The sessions behind a model or agent row, dearest first.
function M.behind(row: Row, sessions: { Session }?): { Session }
	if row.sessions then
		return row.sessions
	end
	return el.memo("behind", { sessions, row.kind, row.key }, function()
		return matching(row, sessions or {})
	end)
end

return M
