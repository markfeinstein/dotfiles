local M = {}

function M.grep_options()
	local actions = require("fzf-lua.actions")
	return {
		-- Keep the original `path:line:column: content` entry intact. The
		-- built-in previewer receives the raw fzf entry, not `--with-nth`, so
		-- adding metadata fields here makes it treat the metadata as part of the
		-- filename.
		line_field_index = "{2}",
		actions = {
			enter = actions.file_edit_or_qf,
			["ctrl-s"] = actions.file_split,
			["ctrl-v"] = actions.file_vsplit,
			["ctrl-t"] = actions.file_tabedit,
			["alt-q"] = actions.file_sel_to_qf,
			["alt-Q"] = actions.file_sel_to_ll,
		},
		fzf_opts = {
			["--delimiter"] = "[:]",
			["--with-nth"] = "1..",
			["--nth"] = "1",
		},
		keymap = {
			fzf = {
				["alt-r"] = "change-with-nth(1..)+change-nth(1..)+change-prompt(All> )",
				["alt-p"] = "change-with-nth(1)+change-nth(1)+change-prompt(Path> )",
				["alt-c"] = "change-with-nth(4..)+change-nth(4..)+change-prompt(Content> )",
			},
		},
		header = "CTRL-G Regex/Fuzzy | ALT-R All | ALT-P Path | ALT-C Content",
	}
end

return M
