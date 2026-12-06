local M = {}

local injected_format_filetypes = {
	angular = true,
	astro = true,
	codecompanion = true,
	gotmpl = true,
	heex = true,
	html = true,
	htmlangular = true,
	markdown = true,
	octo = true,
	svelte = true,
	templ = true,
	vue = true,
}

function M.cleanup_formatters(bufnr)
	local formatters = { "trim_newlines", "trim_whitespace" }
	if injected_format_filetypes[vim.bo[bufnr or 0].filetype] then
		formatters[#formatters + 1] = "injected"
	end
	return formatters
end

local tooling = vim.g.dotfiles_neovim_tooling or {}
local formatters_by_ft = {
	["_"] = { lsp_format = "fallback" },
	["*"] = M.cleanup_formatters,
	lua = { "stylua" },
	nix = { "nixfmt" },
	nu = { "nufmt" },
	sh = { "shfmt" },
	terraform = { "tofu_fmt" },
	["terraform-vars"] = { "tofu_fmt" },
}

if tooling.go then
	formatters_by_ft.go = { "goimports-reviser", "gofumpt" }
end
if tooling.rust then
	formatters_by_ft.rust = { "rustfmt" }
end
if tooling.web then
	for _, filetype in ipairs({
		"css",
		"html",
		"javascript",
		"javascriptreact",
		"json",
		"jsonc",
		"typescript",
		"typescriptreact",
		"yaml",
		-- filetypes.lua assigns these YAML files distinct LSP filetypes.
		"buf-config",
		"yaml.docker-compose",
	}) do
		formatters_by_ft[filetype] = { "prettier" }
	end
end

M.opts = {
	default_format_opts = { lsp_format = "fallback" },
	format_after_save = function(bufnr)
		if not vim.g.format_on_save or vim.b[bufnr].disable_autoformat then
			return
		end

		local conform = require("conform")
		local formatters, use_lsp = conform.list_formatters_to_run(bufnr)
		if #formatters == 0 and not use_lsp then
			return
		end

		return { timeout_ms = 500 }
	end,
	notify_no_formatters = false,
	formatters = {
		tofu_fmt = {
			command = "tofu",
			args = { "fmt", "-no-color", "-" },
		},
		gofumpt = {
			env = { GOFUMPT_SPLIT_LONG_LINES = "on" },
		},
		["goimports-reviser"] = {
			args = { "-separate-named", "-set-alias", "-use-cache", "$FILENAME" },
		},
	},
	formatters_by_ft = formatters_by_ft,
}

return M
