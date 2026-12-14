-- Exercise the real picker launcher, not just the module's injected helper.
local actions, options = {}, nil
local cwd = "/home/user/my project"
local foreground = { cwd = cwd }
rex = {
  action = function(action) actions[action.name] = action end,
  bind = function() end,
  mode = function() end,
  block = {
    call = function(_, method)
      assert(method == "process")
      return { foreground = foreground }
    end,
  },
  layout = { block = function(block) return block end },
  session = {
    new_layer = function(layer)
      options = layer.layout.options
      return { layer_id = "layer", block_ids = { "picker" } }
    end,
  },
}

dofile("rex/init.lua")
for _, shell in ipairs({ "nu", "zsh" }) do
  foreground.name = shell
  options = nil
  actions.file_picker.run({ session_id = "session", block_id = "origin" })
  assert(options.shell == nil, "let the server select its login shell")
  assert(options.cwd == cwd)
  -- The invoking shell still determines how the picker quotes its result.
  local command = options.command
  assert(command[1] == (os.getenv("REX_PICKER_PATH") or "rex-picker"))
  assert(command[2] == "file" and command[3] == "session" and command[4] == "origin")
  assert(command[5] == cwd and command[6] == shell and #command == 6)
end
print("PASS: picker inherits server login shell and preserves origin arguments")
