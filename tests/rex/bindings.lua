-- Run from the repository root with lua tests/rex/bindings.lua.
local bindings = {}

rex = {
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
  "s", "v", "shift+[BracketLeft]", "shift+[BracketRight]", "z", "=", "[BracketLeft]",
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
assert(bindings["ctrl+space>m"].action == "pane.move_to_tab")
assert(bindings["ctrl+space>shift+m"].action == "pane.move_to_new_tab")
assert(bindings["ctrl+space>o"].action == "transpose_split")
assert(bindings["resize/="].action == "pane.balance")
assert(bindings["ctrl+space>ctrl+space"].action == "pane.send_key")
assert(bindings["ctrl+space>ctrl+space"].args.key == "ctrl+space")
assert(bindings["ctrl+space>h"].action == "client.key_hints.show")
assert(bindings["ctrl+space>shift+/"].action == "rex_docs_picker")
assert(bindings["ctrl+space>`"] == nil)
print("bindings ok")
