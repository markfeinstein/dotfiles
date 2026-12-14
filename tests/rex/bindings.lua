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
assert(bindings["cmd+s"].action == "session.switch")
assert(bindings["cmd+k"].action == "session.switch")
assert(bindings["cmd+l"].action == "session.previous")
assert(bindings["cmd+f"].action == "find_in_pane")
assert(bindings["ctrl+space>f"].action == "client.find.open")
for index = 1, 9 do
  local digit = "[Digit" .. index .. "]"
  assert(bindings["cmd+" .. digit] == nil, "Leave Cmd+" .. digit .. " to Rex for tab hints")
  local binding = bindings["ctrl+space>" .. digit]
  assert(binding.action == "client.tab.goto" and binding.args.index == index)
end
assert(bindings["cmd+u"].action == "open_url_picker" and bindings["cmd+u"].args == nil)
assert(bindings["cmd+shift+u"].action == "open_url_picker" and bindings["cmd+shift+u"].args.scope == "screen")
assert(bindings["ctrl+space>y"].args.mode == "copy")
assert(bindings["ctrl+space>n"].action == "client.tab.next")
assert(bindings["ctrl+space>p"].action == "client.tab.previous")
assert(bindings["ctrl+space>h"].action == "client.key_hints.show")
assert(bindings["ctrl+space>shift+/"].action == "rex_docs_picker")
assert(bindings["ctrl+space>`"] == nil)
print("bindings ok")
