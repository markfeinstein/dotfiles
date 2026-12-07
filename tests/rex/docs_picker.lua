-- Run from the repository root with lua tests/rex/docs_picker.lua.
local actions, picked, why, opened = {}, nil, nil, nil
local prompt_count = 0
rex = {
  action = function(action) actions[action.name] = action end,
  ui = { pick = function(prompt)
    prompt_count = prompt_count + 1
    assert(#prompt.items == 3 and not prompt.multiple)
    return picked, why
  end },
  client = { queue = function(action, args)
    assert(action == "client.url.open")
    opened = args.url
  end },
}
dofile("rex/modules/pickers.lua")({})
local run = assert(actions.rex_docs_picker.run)
why = "cancelled"
assert(run() == false and not opened)
why = "no_client"
assert(not pcall(run) and not opened)
picked = "unlisted"
assert(not pcall(run) and not opened)
picked = "reference/api"
assert(run() and opened == "https://www.superlogical.com/rex/docs/reference/api")

for name, path in pairs({
  rex_docs_custom_ui = "customize/custom-ui",
  rex_docs_server_api = "reference/api",
  rex_docs_cli = "reference/cli",
}) do
  local action = assert(actions[name])
  opened = nil
  assert(action.category == "Help" and action.title:match("^Rex Docs: "))
  assert(action.run() and opened == "https://www.superlogical.com/rex/docs/" .. path)
end
assert(prompt_count == 4)
print("docs picker ok")
