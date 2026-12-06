local M = {}
local api, uv = vim.api, vim.uv

local function name_ok(name)
	return #name <= 80 and name:match("^[A-Za-z0-9][A-Za-z0-9_-]*$") ~= nil
end

local function tui_available()
	for _, ui in ipairs(api.nvim_list_uis()) do
		local client = api.nvim_get_chan_info(ui.chan).client
		if ui.stdout_tty and client and client.name == "nvim-tui" then
			return true
		end
	end
	return false
end

local function private_directory(dir)
	local stat = uv.fs_lstat(dir)
	return stat and stat.type == "directory" and bit.band(stat.mode, 63) == 0
end

function M.setup()
	local token = vim.env.OSC7577_TOKEN
	-- Child processes, including :terminal, must not inherit the pane's token.
	vim.env.OSC7577_TOKEN = nil
	if not token or token == "" then
		return
	end

	local dir = vim.fs.joinpath(vim.fn.stdpath("state"), "rex-sessions")

	local function report(path)
		-- https://www.superlogical.com/rex/docs/build/program-resume
		-- The terminal owns the parent TUI process, not this Neovim core process.
		local body = ("pid=%d:time=%d:"):format(uv.os_getppid(), os.time())
		if path then
			body = body .. "argv=" .. table.concat(vim.tbl_map(vim.base64.encode, { "nvim", "-S", path }), ",")
		else
			body = body .. "clear=1"
		end
		api.nvim_ui_send("\27]7577;" .. body .. ":mac=" .. vim.fn.sha256(body .. ":" .. token) .. "\27\\")
	end

	api.nvim_create_user_command("RexSessionSave", function(opts)
		local name = opts.args
		if not name_ok(name) then
			error("Use a checkpoint name containing only letters, digits, hyphens and underscores, starting with a letter or digit", 0)
		end
		if not tui_available() then
			error("Rex session saving requires the Neovim TUI", 0)
		end
		if not uv.fs_lstat(dir) then
			vim.fn.mkdir(dir, "p", 448) -- 0700
		end
		if not private_directory(dir) then
			error("Rex checkpoint directory must be private and not a symlink: " .. dir, 0)
		end
		local path = vim.fs.joinpath(dir, name .. ".vim")
		local existing = uv.fs_lstat(path)
		if existing and existing.type ~= "file" then
			error("Not a regular checkpoint file: " .. path, 0)
		end

		-- Save editor layout and file state, never the commands of :terminal
		-- buffers or arbitrary globals/options from the running editor.
		local previous = vim.o.sessionoptions
		vim.o.sessionoptions = "blank,buffers,curdir,folds,help,tabpages,winsize"
		local ok, err = pcall(vim.cmd.mksession, { args = { path }, bang = opts.bang })
		vim.o.sessionoptions = previous
		if not ok then
			error(err, 0)
		end
		report(path)
		vim.notify("Saved Rex checkpoint: " .. name .. " (unsaved edits are not included)")
	end, { nargs = 1, bang = true, desc = "Save and report a named Rex resume checkpoint" })

	api.nvim_create_user_command("RexSessionForget", function()
		if not tui_available() then
			error("Rex session reporting requires the Neovim TUI", 0)
		end
		report(nil)
		vim.notify("Cleared this pane's Neovim resume report; the checkpoint file is unchanged")
	end, { desc = "Stop Rex from resuming this editor without deleting its checkpoint" })

	api.nvim_create_autocmd("VimEnter", {
		once = true,
		callback = function()
			-- Re-report a checkpoint after Rex starts `nvim -S <checkpoint>`.
			-- Ordinary startup, :source, and :mksession don't opt a pane in.
			local loaded = vim.v.this_session
			if loaded == "" or not private_directory(dir) or not tui_available() then
				return
			end
			local basename = vim.fs.basename(loaded)
			local name = basename:match("^(.*)%.vim$")
			local path = vim.fs.joinpath(dir, basename)
			local stat = uv.fs_lstat(path)
			if not name or not name_ok(name) or not stat or stat.type ~= "file" then
				return
			end
			-- Neovim may canonicalize the loaded path (e.g. /tmp on macOS).
			-- Report it under the configured state directory as on initial save.
			local real = uv.fs_realpath(path)
			if not real or uv.fs_realpath(loaded) ~= real then
				return
			end
			for i, arg in ipairs(vim.v.argv) do
				local script = vim.v.argv[i + 1]
				if arg == "-S" and script and uv.fs_realpath(script) == real then
					report(path)
					return
				end
			end
		end,
		desc = "Report the checkpoint when Neovim starts from a Rex session file",
	})
end

return M
