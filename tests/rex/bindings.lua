-- Run from the repository root with lua tests/rex/bindings.lua.
local bindings, actions = {}, {}
local key, target
local terminal = "com.superlogical.terminal"

rex = {
  action = function(spec) actions[spec.name] = spec.run end,
  block = {
    call = function(creator, method, args)
      assert(creator == terminal and method == "input" and #args.parts == 1)
      key, target = args.parts[1].key, args.block_id
      return { bytes_written = 1 }
    end,
  },
  bind = function(key, action, args)
    bindings[key] = { action = action, args = args }
  end,
  mode = function() end,
}

dofile("rex/modules/bindings.lua")({
  prefix = function(key, action, args)
    rex.bind("ctrl+space>" .. key, action, args)
  end,
  password_picker_enabled = false,
  terminal_creator = terminal,
})

assert(bindings["cmd+`"].action == "toggle_scratch_terminal")
for _, key in ipairs({
  "cmd+n", "cmd+k", "cmd+s", "cmd+b", "cmd+[Minus]", "cmd+shift+[Backslash]",
  "cmd+r", "cmd+g", "cmd+shift+u", "ctrl+space>alt+h",
}) do
  assert(bindings[key] == nil, "Do not override or alias " .. key)
end
assert(bindings["ctrl+alt+cmd+[KeyH]"].action == "client.sidebar.toggle")
assert(bindings["ctrl+space>b"].action == "client.sidebar.toggle")
assert(bindings["ctrl+space>r"].args.name == "resize")
assert(bindings["ctrl+space>g"].action == "open_github_dashboard")
assert(bindings["ctrl+space>shift+g"].action == "open_lazygit")
assert(bindings["ctrl+space>alt+n"].action == "client.find.next")
assert(bindings["ctrl+space>alt+p"].action == "client.find.previous")
assert(bindings["cmd+l"].action == "session.previous")
assert(bindings["cmd+f"].action == "find_in_pane")
assert(bindings["ctrl+space>f"].action == "client.find.open")
for index = 1, 9 do
  local digit = "[Digit" .. index .. "]"
  assert(bindings["cmd+" .. digit] == nil, "Leave Cmd+" .. digit .. " to Rex for tab hints")
  assert(bindings["ctrl+space>" .. digit] == nil, "Use Rex's native tab shortcuts")
end
for _, key in ipairs({
  "c", "x", "shift+x", "n", "p", "shift+left", "shift+right", "shift+n", "shift+s",
  "s", "v", "shift+[BracketLeft]", "shift+[BracketRight]", "m", "shift+m", "z", "=", "[BracketLeft]",
}) do
  assert(bindings["ctrl+space>" .. key] == nil, "Dropped prefix alias " .. key)
end
assert(bindings["cmd+u"].action == "open_url_picker" and bindings["cmd+u"].args == nil)
local screen_open = bindings["ctrl+space>u"]
assert(screen_open.action == "open_url_picker" and screen_open.args.scope == "screen"
  and screen_open.args.mode == nil)
local scrollback_copy = bindings["ctrl+space>y"]
assert(scrollback_copy.action == "open_url_picker" and scrollback_copy.args.mode == "copy"
  and scrollback_copy.args.scope == nil)
local screen_copy = bindings["ctrl+space>shift+y"]
assert(screen_copy.action == "open_url_picker" and screen_copy.args.mode == "copy"
  and screen_copy.args.scope == "screen")
assert(bindings["ctrl+space>o"].action == "transpose_split")
local function check_geometry(key, direction, amount, operation)
  local binding = assert(bindings["resize/" .. key])
  assert(binding.action == "adjust_pane_geometry" and binding.args.direction == direction
    and binding.args.amount == amount and binding.args.operation == operation)
end
for _, direction in ipairs({ "left", "down", "up", "right" }) do
  check_geometry(direction, direction, 5, "resize")
  check_geometry("shift+" .. direction, direction, 15, "resize")
  check_geometry("alt+" .. direction, direction, 5, "move")
end
assert(bindings["resize/="].action == "pane.balance")
assert(bindings["resize/enter"].action == "client.mode.exit")
assert(bindings["resize/escape"] == nil, "Let Rex handle Escape")
assert(not actions.send_ctrl_space({}) and target == nil)
for _, suffix in ipairs({ "ctrl+space", "space" }) do
  key, target = nil, nil
  local action = bindings["ctrl+space>" .. suffix].action
  assert(action == "send_ctrl_space")
  assert(actions[action]({ block_id = "block:origin" }))
  assert(key == "ctrl+space" and target == "block:origin")
end
assert(bindings["ctrl+space>h"].action == "client.key_hints.show")
assert(bindings["ctrl+space>shift+/"].action == "rex_docs_picker")
assert(bindings["ctrl+space>`"] == nil)
print("bindings ok")
