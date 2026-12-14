-- Exercise the real picker launcher, not just the module's injected helper.
local actions, options = {}, nil
local queued, written, input, inspected
local input_result = { bytes_written = 8 }
local cwd = "/home/user/my project"
local foreground = { cwd = cwd }
rex = {
  action = function(action) actions[action.name] = action end,
  bind = function() end,
  mode = function() end,
  block = {
    call = function(_, method, args)
      if method == "write" then
        written = args.data
        return true
      end
      if method == "input" then
        input = args
        return input_result
      end
      assert(method == "process")
      inspected = args
      return { foreground = foreground }
    end,
  },
  client = { queue = function(action) queued = action end },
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
local ctx = { session_id = "session", block_id = "origin" }
for _, name in ipairs({ "nu", "zsh", "fzf", "vim" }) do
  foreground.name, queued = name, nil
  actions.find_in_pane.run(ctx)
  assert(queued == "client.find.open" and input == nil and written == nil)
end
foreground.argv0, queued = "/bin/nvim-wrapped", nil
assert(actions.find_in_pane.run(ctx))
assert(inspected.block_id == ctx.block_id and input.block_id == ctx.block_id)
assert(#input.parts == 1 and input.parts[1].key == "cmd+f")
assert(queued == nil and written == nil)

-- If Rex cannot send the key, fall back to searching the terminal.
input_result = { bytes_written = 0 }
assert(actions.find_in_pane.run(ctx) and queued == "client.find.open")
input_result, queued = nil, nil
assert(actions.find_in_pane.run(ctx) and queued == "client.find.open")

actions.file_picker.run(ctx)
assert(written == "\27[111;9u")
print("PASS: picker inherits server login shell and preserves origin arguments")
