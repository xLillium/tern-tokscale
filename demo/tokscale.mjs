#!/usr/bin/env node
// A stand-in for the tokscale CLI that answers with a made-up year of agent use.
//
// Put `demo/bin` first on PATH and the block runs on it: no agents, no
// sign-ins, and nothing private in a screenshot. Everything is derived from the
// same list of turns, so sessions, hours and days always add up, and a seed per
// day keeps yesterday the same however often it is asked. Prices are invented.

const NOW = new Date();
const DAY = 86_400_000;

const MODELS = {
	"claude-opus-5-6": { input: 5, output: 25, read: 0.5, write: 6.25 },
	"claude-sonnet-5-6": { input: 3, output: 15, read: 0.3, write: 3.75 },
	"claude-haiku-5-5": { input: 1, output: 5, read: 0.1, write: 1.25 },
	"gpt-6.3-astra": { input: 2.5, output: 15, read: 0.25, write: 2.5 },
	"gemini-4-neon": { input: 1.5, output: 9, read: 0.15, write: 1.5 },
	"deepseek-v4": { input: 0.6, output: 2.4, read: 0.06, write: 0.6 },
	"glm-5.2": { input: 0.8, output: 3, read: 0.1, write: 0.8 },
};

// [weight, client, main model, model its subagents use]
const AGENTS = [
	[30, "claude", "claude-opus-5-6", "claude-haiku-5-5"],
	[12, "claude", "claude-sonnet-5-6", null],
	[22, "codex", "gpt-6.3-astra", null],
	[16, "omp", "claude-opus-5-6", "claude-sonnet-5-6"],
	[7, "gemini", "gemini-4-neon", null],
	[5, "opencode", "deepseek-v4", null],
	[4, "opencode", "glm-5.2", null],
	[4, "amp", "claude-opus-5-6", null],
];

// [weight, project, session titles]
const PROJECTS = [
	[30, "harbor", [
		"Roll back a deploy when its health check fails",
		"Stream build logs over one connection",
		"Fix the race between two deploys of one service",
		"Show what a deploy will change before it runs",
		"Move secrets out of the build cache",
		"Keep the last good build when a new one fails",
		"Retry a push the registry dropped",
		"Say why a deploy is waiting",
		"Split the scheduler from the API",
		"Warn before a deploy drops a column",
		"Cancel builds of a branch that moved on",
	]],
	[20, "atlas-api", [
		"Page through /places by cursor",
		"Find out why the tile query got slow",
		"Reject requests with overlapping bounds",
		"Cache route shapes at the edge",
		"Stop counting retries as traffic",
		"Return distances in the caller's units",
		"Load test the new geocoder",
		"Document every error the API returns",
	]],
	[15, "lumen", [
		"Decode AVIF on the GPU",
		"Keep the color profile when resizing",
		"Cut memory use on 100-megapixel photos",
		"Batch thumbnails by size",
		"Read the orientation tag before cropping",
		"Compare output with the old encoder",
	]],
	[11, "fieldnotes", [
		"Merge notes edited on two devices",
		"Search notes as you type",
		"Import a folder of Markdown",
		"Undo across a sync",
		"Keep the cursor still while a note syncs",
		"Attach a photo to a note",
	]],
	[8, "tidepool", ["Draw the tide chart offline", "Pick the nearest station", "Warn before a spring tide"]],
	[6, "kestrel", ["Replay a flight from its log", "Plot altitude against battery", "Land when the link drops"]],
	[4, "papertrail", ["Match receipts to payments", "Export the year for taxes"]],
	[3, "design-system", ["Give every control a focus ring", "Check contrast in both themes"]],
	[2, "website", ["Rewrite the pricing page", "Make the landing page load in one second"]],
	[1, "dotfiles", ["Speed up the shell prompt", "Tidy the git aliases"]],
];

// Hours an agent gets started in, by weight: mornings, afternoons, late evenings.
const STARTS = [1, 0, 0, 0, 0, 0, 0, 1, 4, 9, 11, 8, 3, 6, 11, 12, 9, 6, 3, 2, 5, 9, 8, 4];

function random(seed) {
	let a = (seed * 2_654_435_761) >>> 0;
	return () => {
		a = (a + 0x6d2b79f5) >>> 0;
		let t = Math.imul(a ^ (a >>> 15), a | 1);
		t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
		return ((t ^ (t >>> 14)) >>> 0) / 4_294_967_296;
	};
}

function pick(rand, rows, weight) {
	let left = rand() * rows.reduce((sum, row, i) => sum + weight(row, i), 0);
	return rows.findIndex((row, i) => (left -= weight(row, i)) < 0);
}

const pad = (n) => String(n).padStart(2, "0");
const dateOf = (at) => `${at.getFullYear()}-${pad(at.getMonth() + 1)}-${pad(at.getDate())}`;
const midnight = (ago) => new Date(NOW.getFullYear(), NOW.getMonth(), NOW.getDate() - ago);

// Sessions started on a day: never none, fewer at weekends, more every month.
function pace(ago, rand) {
	if (ago < 2) return [22, 15][ago];
	const weekday = midnight(ago).getDay();
	const weekend = weekday === 0 || weekday === 6;
	const grown = Math.max(0.25, 1 - ago / 480);
	return 1 + Math.round((weekend ? 5 : 11) * grown * (0.55 + 0.9 * rand()));
}

function sessionsOf(ago) {
	const rand = random(ago + 51);
	const start = midnight(ago);
	const out = [];
	for (let n = pace(ago, rand); n > 0; n--) {
		const [, client, main, helper] = AGENTS[pick(rand, AGENTS, (a) => a[0])];
		const [, project, titles] = PROJECTS[pick(rand, PROJECTS, (p) => p[0])];
		const hour = pick(rand, STARTS, (w) => w);
		let at = start.getTime() + (hour + rand()) * 3_600_000;
		const session = {
			client,
			sessionId: `demo-${dateOf(start)}-${n}`,
			title: titles[Math.floor(rand() * titles.length)],
			workspace: project,
			workspacePath: `~/code/${project}`,
			turns: [],
		};
		let context = 60_000 + rand() * 120_000;
		for (let turns = 25 + Math.floor(rand() ** 2 * 260); turns > 0; turns--) {
			at += (12 + rand() * 90) * 1000;
			if (at > NOW.getTime()) break;
			const model = helper && rand() < 0.22 ? helper : main;
			const price = MODELS[model];
			const tokens = {
				input: Math.round(40 + rand() * 700),
				output: Math.round(400 + rand() ** 2 * 9000),
				cacheRead: Math.round(context),
				cacheWrite: Math.round(1500 + rand() ** 2 * 26_000),
				reasoning: 0,
			};
			context = Math.min(800_000, context + tokens.cacheWrite);
			const cost =
				(tokens.input * price.input +
					tokens.output * price.output +
					tokens.cacheRead * price.read +
					tokens.cacheWrite * price.write) /
				1e6;
			session.turns.push({ at: new Date(at), model, tokens, cost });
		}
		if (session.turns.length > 0) out.push(session);
	}
	return out;
}

const KINDS = ["input", "output", "cacheRead", "cacheWrite", "reasoning"];
const none = () => ({ tokens: Object.fromEntries(KINDS.map((k) => [k, 0])), cost: 0, messages: 0 });

function add(sum, turn) {
	for (const kind of KINDS) sum.tokens[kind] += turn.tokens[kind];
	sum.cost += turn.cost;
	sum.messages += 1;
}

// Sums turns by `key`, in the order the keys first appear.
function group(turns, key) {
	const groups = new Map();
	for (const turn of turns) {
		const id = key(turn);
		if (!groups.has(id)) groups.set(id, none());
		add(groups.get(id), turn);
	}
	return groups;
}

// Today always runs ahead of yesterday, whatever the hour it is looked at.
const LEAD = 1.7;

function year() {
	const days = Array.from({ length: 365 }, (_, i) => sessionsOf(364 - i));
	const spent = (sessions, until) =>
		sessions.flatMap((s) => s.turns).reduce((sum, t) => sum + (t.at <= until ? t.cost : 0), 0);
	const today = spent(days[364], NOW);
	const before = spent(days[363], new Date(NOW - DAY));
	if (today > 0 && before > 0) {
		const scale = (LEAD * before) / today;
		for (const turn of days[364].flatMap((s) => s.turns)) {
			for (const kind of KINDS) turn.tokens[kind] = Math.round(turn.tokens[kind] * scale);
			turn.cost *= scale;
		}
	}
	return days.flat();
}

const turnsOf = (sessions) =>
	sessions.flatMap((s) => s.turns.map((t) => ({ ...t, client: s.client }))).sort((a, b) => a.at - b.at);
const span = (s) => s.turns.at(-1).at - s.turns[0].at;

function graph() {
	const sessions = year();
	const days = new Map();
	for (const turn of turnsOf(sessions)) {
		const date = dateOf(turn.at);
		if (!days.has(date)) days.set(date, []);
		days.get(date).push(turn);
	}
	return {
		contributions: [...days].map(([date, turns]) => ({
			date,
			clients: [...group(turns, (t) => `${t.client} ${t.model}`)].map(([id, sum]) => {
				const [client, modelId] = id.split(" ");
				return { client, modelId, ...sum };
			}),
		})),
		timeMetrics: {
			longestContinuousMs: Math.max(...sessions.map(span)),
			maxConcurrentSessions: 4,
			sessionCount: sessions.length,
		},
	};
}

function hourly() {
	const hours = group(turnsOf(year()), (t) => `${dateOf(t.at)} ${pad(t.at.getHours())}:00`);
	return {
		entries: [...hours].map(([hour, sum]) => ({ hour, ...sum.tokens, cost: sum.cost, messageCount: sum.messages })),
	};
}

// Like tokscale, counts only the part of a session inside the range.
function sessions(from, to) {
	const out = [];
	for (const { turns, ...session } of year()) {
		const inside = turns.filter((t) => dateOf(t.at) >= from && dateOf(t.at) <= to);
		if (inside.length === 0) continue;
		const sum = none();
		for (const turn of inside) add(sum, turn);
		out.push({
			...session,
			models: [...new Set(inside.map((t) => t.model))],
			...sum.tokens,
			cost: sum.cost,
			messageCount: sum.messages,
			firstActiveMs: inside[0].at.getTime(),
			lastActiveMs: inside.at(-1).at.getTime(),
		});
	}
	return { sessions: out.sort((a, b) => b.cost - a.cost) };
}

// One of each: about to run out, short of its week, lasting, used up, untouched.
function usage() {
	const meter = (label, used_percent, hours) => ({
		label,
		used_percent,
		resets_at: hours === null ? null : new Date(NOW.getTime() + hours * 3_600_000).toISOString(),
	});
	const nextMonth = new Date(NOW.getFullYear(), NOW.getMonth() + 1, 1);
	const month = (nextMonth - NOW) / 3_600_000;
	return [
		{
			provider: "Claude",
			plan: "Max 20x",
			metrics: [meter("Session", 79.7, 100 / 60), meter("Weekly", 66, 2.9 * 24), meter("Fable", 1, 2.9 * 24)],
		},
		{ provider: "Codex", plan: "Pro", metrics: [meter("Session", 31, 3), meter("Weekly", 58, 3.8 * 24)] },
		{ provider: "Antigravity", plan: "Ultra", metrics: [meter("weekly", 22, 4.1 * 24), meter("5h", 2, 4.4)] },
		{
			provider: "Copilot",
			plan: "Pro",
			metrics: [meter("Premium reqs", 100, month), meter("Chat", 2, month), meter("Completions", 0, month)],
		},
	];
}

function answer([command, ...flags]) {
	const value = (flag) => (flags.includes(flag) ? flags[flags.indexOf(flag) + 1] : undefined);
	const today = dateOf(NOW);
	switch (command) {
		case "graph":
			return graph();
		case "hourly":
			return hourly();
		case "usage":
			return usage();
		case "sessions":
			if (flags.includes("--today")) return sessions(today, today);
			if (flags.includes("--week")) return sessions(dateOf(midnight(6)), today);
			if (flags.includes("--month")) return sessions(`${today.slice(0, 7)}-01`, today);
			return sessions(value("--since") ?? "", value("--until") ?? "9999");
	}
	console.error(`demo tokscale has no \`${command ?? ""}\`: it knows graph, hourly, sessions and usage`);
	process.exit(1);
}

process.stdout.write(JSON.stringify(answer(process.argv.slice(2))));
