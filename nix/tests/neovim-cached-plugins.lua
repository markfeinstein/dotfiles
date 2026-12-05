-- Run through the configured nightly entry point with an isolated HOME.
local ok, err = pcall(function()
	assert(vim.version().prerelease, "the editor must remain on Neovim nightly")
	assert(vim.v.errmsg == "", "startup error: " .. vim.v.errmsg)
	assert(vim.fn.maparg("<C-h>", "t"):find("NavigateLeft", 1, true), "missing block-only Rex navigation")
	assert(vim.g.dotfiles_override_loaded == true, "profile's extra Lua did not run")
	local log = vim.lsp.log
	log.set_level("info")
	log.info("before-clear")
	vim.cmd("LspLogClear!")
	local path = log.get_filename()
	assert(vim.uv.fs_stat(path).size == 0, "log not truncated")
	log.info("after-clear")
	assert(table.concat(vim.fn.readfile(path), "\n"):find("after-clear", 1, true), "log handle lost after clear")
	assert(require("mark.treesitter").ensure_runtime())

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

	local yaml_dir = vim.fn.tempname()
	vim.fn.mkdir(yaml_dir)
	for name, filetype in pairs({ ["compose.yaml"] = "yaml.docker-compose", ["buf.yaml"] = "buf-config" }) do
		local path = vim.fs.joinpath(yaml_dir, name)
		vim.fn.writefile({ "items: [one,two]" }, path)
		vim.cmd.edit(vim.fn.fnameescape(path))
		assert(vim.bo.filetype == filetype, "unexpected filetype for " .. name .. ": " .. vim.bo.filetype)
		vim.cmd.write()
		assert(vim.deep_equal(vim.fn.readfile(path), { "items: [one, two]" }), name .. " did not format on save")
	end
	print("PASS: Compose and Buf YAML format on save")
end)

if not ok then
	io.stderr:write(tostring(err) .. "\n")
	vim.cmd("cquit 1")
else
	vim.cmd("qa!")
end
