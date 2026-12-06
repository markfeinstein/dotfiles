-- Managed from rex/init.lua and deployed by Home Manager.
-- Rex Beta 0.1.0 configuration: bindings and focused workflow actions,
-- with no remote hosts.

local yabai = "/Applications/Yabai.app/Contents/MacOS/yabai"
-- Helpers run on the server that owns the session, which may be another host
-- with a different home directory. Name them bare so that host's login PATH
-- resolves them; Home Manager installs them in the user profile.
local rex_picker = os.getenv("REX_PICKER_PATH") or "rex-picker"
local rex_gh_dash = "rex-gh-dash"
local rex_capture = "@rex_capture@"
local scrollback_editor = "@scrollback_editor@"
local rex_lazygit = "rex-lazygit"
local git_project = "@git_project@"
-- Home Manager replaces this exact default for profiles that enable the
-- personal password-store picker.
local password_picker_enabled = false
local terminal_creator = "com.superlogical.terminal"
local terminal_shell = "com.superlogical.terminal.shell"
local terminal_command = "@terminal_command@"
local terminal_native_navigation_blocks = {}

-- -S executes a script. Trust only checkpoint files from Neovim's private
-- state directory, and only after the editor explicitly reports one.
if rex.match and rex.match.under then
  rex.set("resume.trust.nvim", {
    command = { "nvim", "-S", rex.match.under("@nvim_sessions_dir@") },
  })
end

local config_source = debug.getinfo(1, "S").source
local config_path = config_source:sub(1, 1) == "@" and config_source:sub(2) or config_source
local config_directory = config_path:match("^(.*)/[^/]+$") or "."

local function load_relative(path)
  local chunk, err = loadfile(config_directory .. "/" .. path)
  if chunk == nil then
    error(err, 0)
  end
  return chunk()
end

local common = load_relative("lib/common.lua")

local function load_module(name)
  return load_relative("modules/" .. name .. ".lua")
end

local function copy_bounds(bounds)
  return { bounds[1], bounds[2], bounds[3], bounds[4] }
end

local function open_terminal_layer(label, command, bounds, cwd)
  -- With shell = "none", PATH comes from the invoking Rex app's environment.
  -- Rex cannot probe a Nushell login shell, so use zsh's login environment,
  -- which nix-darwin and Home Manager populate on the server's host.
  local options = {
    command = command,
    shell = "/bin/zsh",
  }
  if cwd ~= nil then
    options.cwd = cwd
  end

  local result, err = rex.session.new_layer{
    bounds = bounds,
    focus = true,
    layout = rex.layout.block{
      flavor = terminal_shell,
      label = label,
      options = options,
    },
  }
  if result == nil then
    error(err, 0)
  end
  return {
    layer_id = result.layer_id,
    block_ids = result.block_ids or {},
  }
end

local function prefix(key, action, args)
  rex.bind("ctrl+space>" .. key, action, args)
end

-- Match the shared terminal navigation contract. Shells let Rex
-- consume Ctrl-H/J/K/L, while editors and fzf receive the original key.
-- Neovim then crosses a Rex pane only when it reaches an editor split edge.
local editor_processes = {
  fzf = true,
  lvim = true,
  nvi = true,
  nvim = true,
  nvimx = true,
  vi = true,
  view = true,
  vim = true,
  vimx = true,
}
local file_picker_shells = {
  nu = true,
  nushell = true,
  zsh = true,
}

local function normalized_process_name(process)
  if process == nil then
    return nil
  end

  local name = process.script or process.argv0 or process.name
  if name == nil then
    return nil
  end

  name = name:match("([^/]+)$") or name
  name = name:gsub("^-", "")
  name = name:gsub("%-wrapped$", "")
  name = name:gsub("diff$", "")
  if editor_processes[name] then
    return name
  end

  local without_g = name:match("^g%.?(.+)$")
  if without_g ~= nil and editor_processes[without_g] then
    return without_g
  end

  return name
end

local function terminal_owns_navigation(ctx)
  local block_id = ctx and ctx.block_id or nil
  if block_id ~= nil and terminal_native_navigation_blocks[block_id] then
    return true, nil
  end

  local process, err = rex.block.call(terminal_creator, "process")
  if process == nil then
    return nil, err
  end

  local name = normalized_process_name(process.foreground)
  return name ~= nil and editor_processes[name] == true, nil
end

local function active_block_id(view)
  local window = common.active_window(view)
  return window and window.focused_block_id or nil
end

load_module("navigation")({
  yabai = yabai,
  terminal_creator = terminal_creator,
  terminal_owns_navigation = terminal_owns_navigation,
  active_block_id = active_block_id,
  active_window = common.active_window,
  prefix = prefix,
})

load_module("geometry")({
  copy_bounds = copy_bounds,
})

load_module("scratch")({
  terminal_creator = terminal_creator,
  terminal_shell = terminal_shell,
  terminal_command = terminal_command,
  rex_cli = rex_capture,
  process_cwd = common.process_cwd,
})

load_module("pickers")({
  terminal_creator = terminal_creator,
  terminal_shell = terminal_shell,
  editor_processes = editor_processes,
  file_picker_shells = file_picker_shells,
  normalized_process_name = normalized_process_name,
  open_terminal_layer = open_terminal_layer,
  terminal_native_navigation_blocks = terminal_native_navigation_blocks,
  process_cwd = common.process_cwd,
  rex_picker = rex_picker,
  rex_gh_dash = rex_gh_dash,
  rex_capture = rex_capture,
  scrollback_editor = scrollback_editor,
  rex_lazygit = rex_lazygit,
  password_picker_enabled = password_picker_enabled,
})

load_module("url_picker")({
  terminal_creator = terminal_creator,
})

load_module("prompts")({
  terminal_creator = terminal_creator,
  normalized_process_name = normalized_process_name,
  terminal_shell = terminal_shell,
  terminal_command = terminal_command,
  process_cwd = common.process_cwd,
  git_project = git_project,
})

load_module("bindings")({
  prefix = prefix,
  password_picker_enabled = password_picker_enabled,
})
