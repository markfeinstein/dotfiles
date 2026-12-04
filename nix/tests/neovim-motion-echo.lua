-- Exercise real user input: :normal does not emit CmdAtom.
local api = vim.api
local child = vim.fn.jobstart(
	{ vim.v.progpath, "--embed", "--headless", "--clean", "-i", "NONE", "-n" },
	{ rpc = true }
)
assert(child > 0)
local function lua(code, ...)
	return vim.rpcrequest(child, { timeout = 2000 }, "nvim_exec_lua", code, { ... })
end
local function expect(keys, expected)
	local before = lua("return vim.g.atom_count")
	vim.rpcrequest(child, { timeout = 2000 }, "nvim_input", keys)
	local actual
	assert(
		vim.wait(1500, function()
			actual = lua("return _G._motion_echo.get()")
			return actual == expected and lua("return vim.g.atom_count") > before
		end, 10),
		("%s: expected %q, got %q"):format(keys, expected, actual)
	)
end
local ok, err = pcall(function()
	lua(
		[[
		local root = ...
		vim.opt.rtp:prepend(root)
		dofile(root .. '/plugin/ui/motion_echo.lua')
		vim.g.atom_count = 0
		vim.api.nvim_create_autocmd('CmdAtom', {callback = function()
			vim.g.atom_count = vim.g.atom_count + 1
		end})
		vim.api.nvim_buf_set_lines(0, 0, -1, false, {'some words', 'more words', 'last line'})
		vim.keymap.set('n', '<F6>', 'gg')
		vim.keymap.set('o', '<F7>', function()
			vim.g.pending_echo = _G._motion_echo.get()
			return 'iw'
		end, { expr = true })
	]],
		arg[1]
	)
	expect("2j", "2j")
	expect("<F6>", "<F6>") -- show the lhs, not the resolved gg
	expect("diw", "diw")
	expect("d<F7>", "d<F7>")
	local got = lua("return vim.g.pending_echo")
	assert(got == "d", "operator-pending echo: " .. vim.inspect(got))
	expect("jjj", "2jj")
	expect("iinsert payload<Esc>", "")
	expect("gg", "gg")
	expect("/words<CR>", "")
end)
vim.fn.jobstop(child)
assert(ok, err)
print("PASS: pending keys, completed motions, repeats and private input")
