-- Exercise the two entry points with the same overlapping tiled/floating layout.
local actions, calls, bindings = {}, {}, {}
local current, native_target, floating_state, owns_key, fail_after
local view_count

local function reset(focus, state, target)
  current, floating_state, native_target = focus, state, target
  calls, view_count, owns_key, fail_after = {}, 0, false, false
end

rex = {
  action = function(spec) actions[spec.name] = spec.run end,
  bind = function(key, action) bindings[key] = action end,
  log = function() end,
  block = { call = function(_, method, args)
    assert(method == "write" and args.data == string.char(12))
    calls[#calls + 1] = "forwarded"
    return true
  end },
  session = {
    view = function()
      view_count = view_count + 1
      if fail_after and view_count > 1 then return nil, "lost connection" end
      return {
        focused_block_id = current,
        layers = {
          { layout = { block_id = "tile", rect = { 0, 0, 1, 1 } }, blocks = { { block_id = "tile" } } },
          { layout = { block_id = "float", rect = { 0.75, 0.25, 0.22, 0.5 } },
            blocks = { { block_id = "float" } }, state = floating_state },
        },
      }
    end,
    focus_direction = function(args)
      assert(args.session_id == "session:test" and args.direction == "right" and not args.wrap)
      calls[#calls + 1] = "native Rex focus"
      current = native_target or current
      return true
    end,
    focus_block = function(args)
      assert(args.session_id == "session:test" and args.block_id == "float")
      calls[#calls + 1] = "geometry fallback"
      current = args.block_id
      return true
    end,
  },
  exec = function(argv)
    -- Registered actions run without the interactive shell's PATH.
    local expected = arg[1] or "@yabai@"
    assert(argv[1] == expected, "unexpected yabai executable: " .. tostring(argv[1]))
    assert(table.concat(argv, " ", 2) == "-m window --focus-robust east")
    calls[#calls + 1] = "window manager"
  end,
}

dofile(arg[2] or "rex/modules/navigation.lua")({
  terminal_creator = "com.superlogical.terminal",
  terminal_owns_navigation = function() return owns_key end,
  active_block_id = function(view) return view.focused_block_id end,
  active_window = function(view) return view end,
})

local ctx = { session_id = "session:test", block_id = "tile" }
local bound_action = assert(actions[bindings["ctrl+[KeyL]"]])
local function pane_action()
  return actions.navigate_from_pane(ctx, { direction = "right" })
end

reset("tile")
assert(bound_action(ctx) and current == "float")
assert(table.concat(calls, ",") == "native Rex focus,geometry fallback")

reset("tile")
owns_key = true
assert(bound_action(ctx) and current == "tile" and table.concat(calls, ",") == "forwarded")
calls = {}
assert(pane_action() and current == "float")
assert(table.concat(calls, ",") == "native Rex focus,geometry fallback")

reset("tile", nil, "float")
assert(pane_action() and table.concat(calls, ",") == "native Rex focus")

reset("tile", "minimized")
assert(bound_action(ctx) and table.concat(calls, ",") == "native Rex focus,window manager")

reset("tile", "minimized")
assert(pane_action() and table.concat(calls, ",") == "native Rex focus,window manager")

reset("float")
assert(not pane_action() and #calls == 0, "ignore requests from an unfocused pane")

reset("tile")
fail_after = true
assert(pane_action() and table.concat(calls, ",") == "native Rex focus")
assert(not pcall(actions.navigate_from_pane, ctx, { direction = "invalid" }))
print("navigation ok: shared fallback, editor passthrough, stale requests, and native edges")
