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
        written = args
        return true
      end
      if method == "input" then
        input = args
        if not input_result then return nil, "input failed" end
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

-- Cmd-O targets the invoking Neovim pane and must not also send raw bytes.
for _, argv0 in ipairs({ "/bin/nvim-wrapped", "nvimx" }) do
  foreground.argv0, queued, input, inspected = argv0, nil, nil, nil
  input_result = { bytes_written = 8 }
  assert(actions.file_picker.run(ctx))
  assert(inspected.block_id == ctx.block_id and input.block_id == ctx.block_id)
  assert(#input.parts == 1 and input.parts[1].key == "cmd+o")
  assert(queued == nil and written == nil)
end

-- Do not resend after an error: only zero bytes confirms nothing was queued.
input_result = nil
local ok, err = pcall(actions.file_picker.run, ctx)
assert(not ok and err == "input failed" and written == nil)
input_result, input = { bytes_written = 0 }, nil
assert(actions.file_picker.run(ctx) and input.parts[1].key == "cmd+o")
assert(written.block_id == ctx.block_id and written.data == "\27[111;9u")

foreground.argv0, input, written = "vim", nil, nil
assert(actions.file_picker.run(ctx) and input == nil)
assert(written.block_id == ctx.block_id and written.data == "\27[111;9u")
print("PASS: picker preserves shell arguments and forwards Cmd-O with a zero-byte fallback")
