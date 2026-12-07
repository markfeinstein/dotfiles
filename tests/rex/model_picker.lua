-- Run from the repository root with lua tests/rex/model_picker.lua.
local actions, writes = {}, {}
local foreground = "pi"

rex = {
  action = function(action) actions[action.name] = action.run end,
  block = { call = function(_, method, args)
    if method == "process" then
      assert(args.block_id == "block:abc")
      return { foreground = { name = foreground } }
    end
    assert(method == "write" and args.block_id == "block:abc")
    table.insert(writes, args.data)
    return { bytes_written = #args.data }
  end },
}

dofile("rex/modules/prompts.lua")({
  terminal_creator = "t", terminal_shell = "s", process_cwd = function() end, git_project = "g",
  normalized_process_name = function(process) return process and process.name end,
})
local run = assert(actions.model_picker)

-- Send only the picker shortcut, never text or Return to the draft editor.
assert(run({ block_id = "block:abc" }) == true)
assert(#writes == 1 and writes[1] == "\27[109;9u")

-- Outside a Pi pane it does nothing.
foreground = "nu"
local before = #writes
assert(run({ block_id = "block:abc" }) == false and #writes == before)

-- A failed terminal write is surfaced to the action caller.
foreground = "pi"
rex.block.call = function(_, method, args)
  if method == "process" then return { foreground = { name = "pi" } } end
  assert(method == "write" and args.data == "\27[109;9u")
  return nil, "terminal unavailable"
end
local ok, err = pcall(run, { block_id = "block:abc" })
assert(not ok and err:find("terminal unavailable", 1, true))
print("model picker ok")
