local timer = require("mark.timer")
local redraw = {}
local pending, completed = "", ""
local last_motion, repeats = nil, 0
local limit = 40

local function redraw_status()
	if not redraw.handle then
		timer.replace(redraw, "handle", 50, function()
			vim.cmd.redrawstatus()
		end)
	end
end

-- showcmdloc=statusline without %S keeps mapping expansions out of the UI.
_G._motion_echo = {
	get = function()
		return pending ~= "" and pending or completed
	end,
}

local function clear()
	pending, completed, last_motion, repeats = "", "", nil, 0
end

-- CmdAtom is deferred until the action finishes. Show typed keys while the
-- user is still entering a count, an operator or a motion; ignore replay keys.
vim.on_key(function(_, typed)
	if typed == "" then
		return
	end
	local mode = vim.api.nvim_get_mode().mode
	if mode == "n" or mode:match("^no") or mode:match("^[vV\22]") then
		local key = vim.fn.keytrans(typed)
		if key == "<Space>" then
			key = " "
		end
		if key == "<Esc>" then
			clear()
		elseif #key == 1 and key:match("[%g ]") then
			-- In Normal mode a new command replaces the old preview, except
			-- for its leading count. CmdAtom supplies the final full sequence.
			if mode == "n" and not pending:match("^%d*$") then
				pending = ""
			end
			pending = (pending .. key):sub(-limit)
		else
			return
		end
	elseif pending ~= "" or completed ~= "" then
		clear()
	else
		return
	end
	redraw_status()
end, vim.api.nvim_create_namespace("statusline_key_echo"))

vim.api.nvim_create_autocmd("CmdAtom", {
	group = vim.api.nvim_create_augroup("statusline_cmdatom", { clear = true }),
	callback = function(ev)
		local a = ev.data
		local raw = a.lhs
		-- Composite, insert and cmdline atoms can include the text just typed.
		-- Never use their payload or the resolved RHS to render the statusline.
		local show = ev.match == "motion" or ev.match == "jump" or ev.match == "operator" or ev.match == "normal"
		if not show or a.cmd == "/" or a.cmd == "?" or type(raw) ~= "string" or #raw > limit or raw:find("[%c]") then
			clear()
		else
			local key = vim.fn.keytrans(raw)
			if key == "<Space>" then
				key = " "
			end
			pending, completed = "", key
			if ev.match == "motion" and key:match("^[hjkl {}]$") then
				repeats = key == last_motion and repeats + 1 or 1
				last_motion = key
				if repeats >= 2 then
					completed = (repeats == 2 and "" or tostring(repeats - 1)) .. key .. key
				end
			else
				last_motion, repeats = nil, 0
			end
		end
		redraw_status()
	end,
})
