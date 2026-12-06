-- Keep the current nightly's confirm event ordering covered without a terminal.
local api = vim.api
vim.opt.runtimepath:prepend(assert(arg[1], "expected Neovim config root"))
vim.o.cmdheight = 0

local buf = api.nvim_create_buf(false, true)
local win = api.nvim_open_win(buf, false, { relative = "editor", row = 1, col = 1, width = 40, height = 1 })
local native_calls, sequences = 0, {}
local ui2 = {
	wins = { cmd = win },
	bufs = { cmd = buf },
	cmd = {
		cmdline_show = function()
			native_calls = native_calls + 1
			assert(vim.o.cmdheight == 0)
		end,
		cmdline_pos = function() end,
	},
	msg = { show_msg = function() end },
}
api.nvim_ui_send = function(sequence)
	sequences[#sequences + 1] = sequence
end
require("mark.ui2.cmdline").setup({
	api = api,
	augroup = api.nvim_create_augroup("ui2_confirm_test", {}),
	get_valid_ui2_buf = function(ref)
		return api.nvim_buf_is_valid(ref) and ref
	end,
	get_valid_ui2_win = function(ref)
		return api.nvim_win_is_valid(ref) and ref
	end,
	search_count = require("mark.search_count"),
	ui2 = ui2,
})

-- The question can reach show_msg before CmdlineEnter when entering the
-- confirm prompt from a completed Ex command (e.g. :quit or confirm()).
local question = "Keep the checkpoint?"
local buttons = "(Y)es, [N]o: "
ui2.msg.show_msg("msg", "confirm", { { 0, question } }, false, false, 0)
api.nvim_exec_autocmds("CmdlineEnter", { pattern = "-" })
ui2.cmd.cmdline_show({ { 0, "" } }, 0, "", buttons, 0, 1, 0)
local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
assert(vim.trim(lines[1]) == question and vim.trim(lines[2]) == vim.trim(buttons))
assert(native_calls == 1 and sequences[1] == "\27[?25l", "cursor should be hidden for confirm")
api.nvim_exec_autocmds("CmdlineLeave", { pattern = "-" })
assert(sequences[2] == "\27[?25h", "cursor should return after confirm")
print("PASS: UI2 preserves the question through confirm entry and restores the cursor")
