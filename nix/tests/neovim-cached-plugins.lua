-- Run through the configured nightly entry point with an isolated HOME.
local function check_progress_exit()
	local api = vim.api
	local buf = api.nvim_create_buf(false, true)
	local extra = api.nvim_create_buf(false, true)
	local function start(name)
		local id = assert(vim.lsp.start({ name = name, cmd = { "tofu-ls", "serve" } }, { bufnr = buf }))
		local client = assert(vim.lsp.get_client_by_id(id))
		assert(vim.wait(5000, function() return client.initialized end), name .. " failed to initialize")
		return client
	end
	local survivor, first = start("survivor"), start("first")
	assert(vim.lsp.buf_attach_client(extra, survivor.id))
	local send, last = api.nvim_ui_send, nil
	api.nvim_ui_send = function(sequence)
		if sequence:find("id=nvim/lsp", 1, true) then last = sequence end
	end
	local function begin(client)
		api.nvim_exec_autocmds("LspProgress", { data = {
			client_id = client.id,
			params = { token = "index", value = { kind = "begin", title = "Indexing" } },
		} })
	end
	begin(survivor)
	begin(first)
	vim.lsp.buf_detach_client(extra, survivor.id)
	first:stop(true) -- no matching workDoneProgress/end
	local remaining = vim.base64.encode("survivor: Indexing")
	assert(vim.wait(5000, function() return last and last:find("msg=" .. remaining, 1, true) end),
		"exiting one client should leave the detached-but-live client's progress visible")
	survivor:stop(true)
	assert(vim.wait(5000, function() return last and last:find("state=clear:id=nvim/lsp", 1, true) end),
		"exiting the last client should clear the Rex record")
	api.nvim_ui_send = send
	api.nvim_buf_delete(extra, { force = true })
	api.nvim_buf_delete(buf, { force = true })
	print("PASS: LSP exits clear only their own progress and clear Rex after the last exit")
end

local ok, err = pcall(function()
	assert(vim.version().prerelease, "the editor must remain on Neovim nightly")
	assert(vim.v.errmsg == "", "startup error: " .. vim.v.errmsg)
	assert(vim.fn.maparg("<C-h>", "t"):find("NavigateLeft", 1, true), "missing block-only Rex navigation")
	assert(vim.o.scrolloffpad == 1 and vim.o.shortmess:find("u", 1, true), "missing scroll or undo options")
	assert(vim.o.updatetime == 300, "unexpected CursorHold delay")
	assert(vim.g.clipboard ~= "osc52", "remote clipboard must be opt-in")
	for mode, shape in pairs({
		Normal = "n-sm:block", Insert = "i:ver25", Visual = "v:block", Command = "c:block", Replace = "r:hor20",
	}) do
		local cursor = vim.api.nvim_get_hl(0, { name = "Cursor" .. mode })
		local status = vim.api.nvim_get_hl(0, { name = "StatusLine" .. mode })
		assert(cursor.bg and cursor.bg == status.fg, mode .. " cursor does not match statusline")
		assert(vim.o.guicursor:find(shape .. "-Cursor" .. mode, 1, true), mode .. " cursor not configured")
	end
	assert(vim.o.guicursor:find("t:block-blinkon500-blinkoff500-TermCursor", 1, true))
	print("PASS: mode cursors match the statusline and preserve the terminal cursor")
	assert(vim.g.dotfiles_override_loaded == true, "profile's extra Lua did not run")
	-- Exercise the real :Open and gx entry points, stopping at process launch.
	local bin = vim.fn.tempname()
	vim.fn.mkdir(bin)
	assert(vim.uv.fs_symlink(vim.v.progpath, bin .. "/rex"))
	local old_path, system, argv = vim.env.PATH, vim.system, nil
	vim.env.PATH = bin .. ":" .. old_path
	vim.system = function(cmd)
		argv = cmd
		return { wait = function() return { code = 0 } end }
	end
	local url = "http://localhost:8080/a?q=one&b=two"
	vim.cmd.Open(url)
	assert(vim.deep_equal(argv, { "rex", "--autostart=false", "open", "--", url }), ":Open didn't use Rex")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { url })
	argv = nil
	vim.cmd.normal("gx")
	assert(argv and argv[1] == "rex" and argv[#argv] == url, "gx didn't preserve the URL")
	vim.cmd("enew!")
	vim.ui.open(url, { cmd = { "custom-open" } })
	assert(vim.deep_equal(argv, { "custom-open", url }), "explicit opener overridden")
	argv = nil
	vim.ui.open("local.txt")
	assert(not argv or argv[1] ~= "rex", "local file sent to Rex")
	vim.env.PATH, vim.system = old_path, system
	print("PASS: gx and :Open route web URLs to Rex without overriding file or custom openers")

	check_progress_exit()

	local grep_file = vim.fn.tempname()
	vim.fn.writefile({ "quickfix fixture" }, grep_file)
	local function grep(pattern)
		vim.cmd("silent grep! " .. pattern .. " " .. vim.fn.fnameescape(grep_file))
		return vim.v.shell_error, vim.fn.getqflist()
	end
	assert(vim.fs.basename(vim.o.shell) == "nu")
	local code, matches = grep("fixture")
	assert(code == 0 and #matches == 1 and matches[1].valid == 1 and matches[1].lnum == 1)
	code, matches = grep("no_match")
	assert(code == 1 and #matches == 0)
	print("PASS: Nushell grep populates quickfix and preserves no-match exit status")

	local log = vim.lsp.log
	log.set_level("info")
	log.info("before-clear")
	vim.cmd("LspLogClear!")
	local path = log.get_filename()
	assert(vim.uv.fs_stat(path).size == 0, "log not truncated")
	log.info("after-clear")
	assert(table.concat(vim.fn.readfile(path), "\n"):find("after-clear", 1, true), "log handle lost after clear")
	assert(require("mark.treesitter").ensure_runtime())

	assert(vim.wait(1000, function() return _G.MiniAi ~= nil end), "mini.ai not loaded")
	assert(vim.fn.maparg("an", "x", false, true).desc == "Around next textobject")
	assert(vim.fn.maparg("in", "x", false, true).desc == "Inside next textobject")
	vim.cmd.enew()
	vim.bo.buftype = "nofile"
	vim.bo.filetype = "lua"
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "local y = foo(a + b)" })
	vim.api.nvim_win_set_cursor(0, { 1, 14 })
	vim.treesitter.get_parser():parse()
	local function selected(keys)
		vim.cmd.normal({ args = { keys } })
		return vim.fn.getregion(vim.fn.getpos("v"), vim.fn.getpos("."))[1]
	end
	assert(selected("v2 va") == "(a + b)", "counted parent selection")
	assert(selected(" vi") == "a + b", "child selection")
	vim.cmd("normal! \27")
	print("PASS: native Visual node selection coexists with mini.ai")

	vim.api.nvim_buf_set_lines(0, 0, -1, false, { "first", "  middle  ", "last" })
	for mode, keys in pairs({ x = 'v %s"zy', o = '"zy %s' }) do
		assert(vim.fn.maparg("al", mode, false, true).desc == "Around last textobject")
		assert(vim.fn.maparg("il", mode, false, true).desc == "Inside last textobject")
		for alias, expected in pairs({ vl = "middle", vL = "first\n  middle  \nlast\n" }) do
			vim.api.nvim_win_set_cursor(0, { 2, 4 })
			vim.fn.setreg("z", "")
			vim.cmd.normal({ args = { keys:format(alias) } })
			assert(vim.fn.getreg("z") == expected, mode .. ": " .. alias)
		end
	end
	vim.cmd("bwipeout!")
	print("PASS: native line and buffer text objects coexist with mini.ai in Visual and operator-pending modes")

	local grammars = vim.json.decode(table.concat(vim.fn.readfile(vim.env.DOTFILES_TEST_GRAMMARS), "\n"))
	for _, language in ipairs(grammars) do
		local paths = vim.fn.globpath(
			vim.o.packpath,
			"pack/*/start/nvim-treesitter-grammars/parser/" .. language .. ".so",
			false,
			true
		)
		assert(#paths > 0, "cached parser package is missing: " .. language)
		-- Use a fresh alias so a bundled nightly parser cannot mask the cached one.
		local alias = "cached_" .. language
		assert(vim.treesitter.language.add(alias, { path = paths[1], symbol_name = language }))
		local parser = vim.treesitter.get_string_parser("", alias)
		assert(#parser:parse() > 0, "cannot parse with cached grammar: " .. language)
		assert(vim.treesitter.language.add(language), "cannot load runtime parser: " .. language)
		for _, group in ipairs({ "highlights", "injections", "folds", "textobjects", "indents" }) do
			-- Missing query groups are fine; incompatible queries raise an error.
			vim.treesitter.query.get(language, group)
		end
	end

	local optional = vim.fn.globpath(vim.o.packpath, "pack/*/opt/*", false, true)
	-- Several optional plugins source modules from plenary during :packadd.
	-- Load the shared dependency before iterating the package directory, whose
	-- lexical order places consumers such as CodeCompanion first.
	vim.cmd.packadd("plenary.nvim")
	for _, path in ipairs(optional) do
		local name = vim.fs.basename(path)
		if name ~= "plenary.nvim" then
			vim.cmd.packadd(name)
		end
	end
	for _, module in ipairs({ "flash", "snacks", "oil", "blink.cmp", "codediff", "nvim-treesitter" }) do
		assert(require(module), "cannot load cached plugin: " .. module)
	end
	assert(vim.v.errmsg == "", "plugin error: " .. vim.v.errmsg)
	print(
		string.format("PASS: nightly loaded %d cached grammars and %d optional plugin packages", #grammars, #optional)
	)

	local recovery_dir = vim.fn.tempname()
	vim.fn.mkdir(recovery_dir)
	for _, name in ipairs({ "ordinary.txt", ".env", "new.key" }) do
		local path = vim.fs.joinpath(recovery_dir, name)
		if name ~= "new.key" then
			vim.fn.writefile({ "original" }, path)
		end
		vim.cmd.edit(vim.fn.fnameescape(path))
		vim.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved edit" })
		if name == "ordinary.txt" then
			vim.cmd.preserve()
			assert(vim.fn.filereadable(vim.fn.swapname("%")) == 1, "missing recovery swap")
		else
			assert(not vim.bo.swapfile and not vim.bo.undofile and vim.fn.swapname("%") == "", name)
		end
		vim.cmd("bwipeout!")
	end
	print("PASS: ordinary edits have recovery swap; credential edits have no swap or persistent undo")

	vim.cmd.edit(vim.fn.fnameescape(vim.fn.tempname() .. ".tf"))
	assert(vim.bo.filetype == "terraform", "new *.tf detected as " .. vim.bo.filetype)
	assert(vim.wait(2000, function()
		return vim.lsp.is_enabled("tofu_ls")
	end), "Terraform filetype did not enable tofu_ls")
	print("PASS: new Terraform buffers enable tofu_ls")

	local ns = vim.api.nvim_create_namespace("test.diagnostic.wrap")
	vim.diagnostic.set(ns, 0, { { lnum = 0, col = 0, message = string.rep("word ", vim.o.columns) } })
	vim.api.nvim_exec_autocmds("CursorHold", { buf = 0 })
	assert(not vim.wo.wrap and vim.api.nvim_win_text_height(0, {}).fill > 1, "long diagnostics must wrap without wrapping code")
	vim.diagnostic.reset(ns, 0)
	print("PASS: long diagnostic wraps independently of code")

	local tofu_dir = vim.fn.tempname()
	vim.fn.mkdir(vim.fs.joinpath(tofu_dir, ".terraform"), "p")
	local tofu_path = vim.fs.joinpath(tofu_dir, "main.tf")
	vim.fn.writefile({ 'resource "example" "thing" {', 'name="value"', "}" }, tofu_path)
	vim.cmd.edit(vim.fn.fnameescape(tofu_path))
	assert(vim.bo.filetype == "terraform", "unexpected OpenTofu filetype: " .. vim.bo.filetype)
	assert(vim.wait(5000, function()
		return #vim.lsp.get_clients({ bufnr = 0, name = "tofu_ls" }) > 0
	end), "Terraform file did not start tofu_ls")
	assert(not vim.lsp.is_enabled("terraformls"), "Terraform file enabled the retired terraformls")
	vim.cmd.write()
	assert(
		vim.wait(2000, function()
			return vim.deep_equal(vim.fn.readfile(tofu_path), {
				'resource "example" "thing" {',
				'  name = "value"',
				"}",
			})
		end),
		"OpenTofu did not format on save"
	)
	print("PASS: Terraform files use tofu_ls and tofu fmt")

	local yaml_dir = vim.fn.tempname()
	vim.fn.mkdir(yaml_dir)
	for name, filetype in pairs({ ["compose.yaml"] = "yaml.docker-compose", ["buf.yaml"] = "buf-config" }) do
		local path = vim.fs.joinpath(yaml_dir, name)
		vim.fn.writefile({ "items: [one,two]" }, path)
		vim.cmd.edit(vim.fn.fnameescape(path))
		assert(vim.bo.filetype == filetype, "unexpected filetype for " .. name .. ": " .. vim.bo.filetype)
		vim.cmd.write()
		assert(
			vim.wait(2000, function()
				return vim.deep_equal(vim.fn.readfile(path), { "items: [one, two]" })
			end),
			name .. " did not format on save"
		)
	end
	print("PASS: Compose and Buf YAML format on save")
end)

if not ok then
	io.stderr:write(tostring(err) .. "\n")
	vim.cmd("cquit 1")
else
	vim.cmd("qa!")
end
