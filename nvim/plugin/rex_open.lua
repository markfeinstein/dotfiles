-- Keep gx's native URL detection (including LSP document links) and :Open.
-- Only change the opener for web URLs inside a Rex pane; files stay local.
if (vim.env.REX_BLOCK or "") == "" and (vim.env.REX_SESSION or "") == "" then
	return
end

local open = vim.ui.open
vim.ui.open = function(path, opts)
	if type(path) == "string" and path:sub(1, 8):lower():match("^https?://") and not (opts and opts.cmd) then
		if vim.fn.executable("rex") == 0 then
			return nil, "Cannot open this URL on the Rex client: rex is not on PATH"
		end
		opts = vim.tbl_extend("force", opts or {}, { cmd = { "rex", "--autostart=false", "open", "--" } })
	end
	return open(path, opts)
end
