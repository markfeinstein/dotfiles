--- Unified navigation for Rex and the native window manager. At the edge of
--- Vim splits, one keybind (ctrl+h/j/k/l) moves between editor splits, terminal
--- panes, and native windows.

local rex_block = vim.env.REX_BLOCK or ""
local rex_session = rex_block ~= "" and rex_block or (vim.env.REX_SESSION or "")
local is_rex = rex_session ~= ""

local direction_name = { h = "left", j = "down", k = "up", l = "right" }
local wm_dir = { h = "west", j = "south", k = "north", l = "east" }

local function vim_navigate(direction)
	local ok, err = pcall(vim.cmd.wincmd, direction)
	if not ok then
		vim.api.nvim_echo({ { tostring(err), "ErrorMsg" } }, false)
	end
end

local function focus_native_window(direction)
	if vim.fn.executable("yabai") == 1 then
		local args = { "yabai", "-m", "window", "--focus-robust", wm_dir[direction] }
		pcall(vim.system, args, { timeout = 1000 }, function() end)
	end
end

local function focus_from_rex_pane(direction)
	local args = { "rex", "--autostart=false", "--timeout", "3s", "do", "-s", rex_session }
	if rex_block ~= "" then
		vim.list_extend(args, { "-b", rex_block })
	end
	vim.list_extend(args, { "navigate_from_pane", "direction=" .. direction_name[direction] })

	local function warn(detail)
		vim.schedule(function()
			vim.notify_once("Rex pane navigation failed: " .. detail, vim.log.levels.WARN)
		end)
	end
	local ok, err = pcall(vim.system, args, { text = true, timeout = 4000 }, function(result)
		if result.code ~= 0 then
			local detail = vim.trim(result.stderr or "")
			warn(detail ~= "" and detail or ("rex exited with status " .. result.code))
		end
	end)
	if not ok then
		warn(tostring(err))
	end
end

local function navigate(direction)
	local win_before = vim.api.nvim_get_current_win()
	vim_navigate(direction)

	if win_before ~= vim.api.nvim_get_current_win() then
		return
	end

	if is_rex and vim.fn.executable("rex") == 1 then
		focus_from_rex_pane(direction)
	else
		focus_native_window(direction)
	end
end

-- Preserve Neovim's public CTRL-L default before CTRL-L becomes pane
-- navigation, then expose it on terminals with enhanced CTRL+SHIFT input.
local ctrl_l_default = vim.fn.maparg("<C-L>", "n", false, true)
if ctrl_l_default.rhs then
	vim.keymap.set("n", "<C-S-l>", ctrl_l_default.rhs, { desc = ctrl_l_default.desc })
end

local navigation_modes = is_rex and { "n", "i", "t" } or { "n", "i" }
for key, name in pairs({ h = "Left", j = "Down", k = "Up", l = "Right" }) do
	vim.api.nvim_create_user_command("Navigate" .. name, function()
		navigate(key)
	end)
	vim.keymap.set(
		navigation_modes,
		"<C-" .. key .. ">",
		"<cmd>Navigate" .. name .. "<cr>",
		{ desc = "Navigate " .. name }
	)
end
