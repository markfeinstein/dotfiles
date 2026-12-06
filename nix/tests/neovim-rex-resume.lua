-- Run with the pinned Nvim and isolated XDG state directory.
local root = assert(arg[1], "expected Neovim config root")
local resume = dofile(vim.fs.joinpath(root, "lua/mark/rex_resume.lua"))
local api, uv = vim.api, vim.uv

vim.env.OSC7577_TOKEN = nil
resume.setup()
assert(vim.fn.exists(":RexSessionSave") == 0, "must opt in only on a supporting terminal")

-- Stub the terminal endpoint, but use real Neovim commands and files.
local tty, reports = false, {}
api.nvim_list_uis = function()
	return { { chan = 1, stdout_tty = tty } }
end
api.nvim_get_chan_info = function()
	return { client = { name = "nvim-tui" } }
end
api.nvim_ui_send = function(sequence)
	reports[#reports + 1] = sequence
end
vim.env.OSC7577_TOKEN = "EXAMPLE_TOKEN"
resume.setup()
assert(vim.env.OSC7577_TOKEN == nil, "a child process must not inherit the token")
assert(#reports == 0, "startup without a checkpoint must not report")

local dir = vim.fs.joinpath(vim.fn.stdpath("state"), "rex-sessions")
local path = vim.fs.joinpath(dir, "work.vim")
local function check_rejected(cmd, message)
	local ok, err = pcall(vim.cmd, cmd)
	assert(not ok and tostring(err):find(message, 1, true), tostring(err))
end
check_rejected("RexSessionSave work", "requires the Neovim TUI")
assert(not uv.fs_stat(dir))
tty = true
check_rejected("RexSessionSave ../escape", "Use a checkpoint name")
assert(not uv.fs_stat(dir))

local old = vim.o.sessionoptions
vim.cmd("RexSessionSave work")
assert(vim.o.sessionoptions == old)
assert(uv.fs_stat(path).type == "file" and bit.band(uv.fs_stat(dir).mode, 511) == 448)
local body = assert(reports[1]:match("^\27%]7577;(.*)\27\\$"), "missing OSC 7577 report")
local payload, hash = body:match("^(.*):mac=(%x+)$")
assert(hash == vim.fn.sha256(payload .. ":EXAMPLE_TOKEN"))
local argv = vim.split(assert(payload:match(":argv=(.*)$")), ",", { plain = true })
assert(vim.deep_equal(vim.tbl_map(vim.base64.decode, argv), { "nvim", "-S", path }))

check_rejected("RexSessionSave work", "E189")
assert(#reports == 1 and vim.o.sessionoptions == old)
assert(uv.fs_symlink(path, vim.fs.joinpath(dir, "linked.vim")))
check_rejected("RexSessionSave! linked", "Not a regular checkpoint file")
assert(#reports == 1)

vim.cmd("RexSessionSave! work")
vim.cmd("RexSessionForget")
assert(#reports == 3 and reports[3]:find(":clear=1:mac=", 1, true) and uv.fs_stat(path))
print("PASS: Rex checkpoint opt-in, private path, authenticated save and clear")
