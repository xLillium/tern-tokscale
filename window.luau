--!strict

tern.command({
	id = "tui",
	title = "Open Tokscale TUI",
	icon = "terminal",
	keys = { "ctrl+alt+shift+z" },
	run = function(cx)
		cx.layout:new_tab({ command = "tokscale tui" })
	end,
})
