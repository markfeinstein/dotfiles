-- Manage selected SSH keys without ever displaying private-key contents.
return function(context)
  local ssh_key_manager = context.ssh_key_manager

  local function trim(text)
    return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
  end

  local function run(argv, timeout)
    local result, err = rex.exec.session(argv, { timeout = timeout or 30 })
    if result == nil then
      error("Unable to run ssh-key-manager: " .. tostring(err), 0)
    end
    if result.timed_out then
      error("ssh-key-manager timed out; check the session host", 0)
    end
    if not result.ok then
      local output = trim(result.output)
      error("ssh-key-manager failed" .. (output ~= "" and (": " .. output) or ""), 0)
    end
    return result.output
  end

  local function json(argv, timeout)
    local output = run(argv, timeout)
    local value, err = rex.json.decode(output)
    if value == nil then
      error("ssh-key-manager returned invalid JSON: " .. tostring(err), 0)
    end
    return value
  end

  local function prompt_failure(why, detail)
    if why == "cancelled" then return false end
    error("Unable to show SSH key prompt: " .. tostring(why) .. " " .. tostring(detail or ""), 0)
  end

  local function pick_action()
    local action, why, detail = rex.ui.pick{
      title = "Manage SSH Keys",
      placeholder = "Choose an action",
      items = {
        { id = "export", title = "Export 1Password key to local" },
        { id = "update", title = "Update 1Password key from local" },
        { id = "compare", title = "Compare local and 1Password fingerprints" },
      },
    }
    if action == nil then return prompt_failure(why, detail) end
    return action
  end

  local function pick_item(action)
    local items = json({ ssh_key_manager, "list" }, 30)
    local choices = {}
    for _, item in ipairs(items) do
      table.insert(choices, {
        id = item.id .. "\t" .. item.vault_id,
        title = item.title .. " · " .. item.vault,
      })
    end
    if #choices == 0 then
      error("No SSH Key items are available in 1Password", 0)
    end

    local selected, why, detail = rex.ui.pick{
      title = action .. " · 1Password key",
      placeholder = "Filter SSH keys",
      items = choices,
    }
    if selected == nil then return prompt_failure(why, detail) end

    local item_id, vault_id = selected:match("^([^\t]+)\t(.+)$")
    if item_id == nil or vault_id == nil then
      error("SSH key picker returned an invalid item", 0)
    end
    for _, item in ipairs(items) do
      if item.id == item_id and item.vault_id == vault_id then
        return item
      end
    end
    error("SSH key picker returned an unknown item", 0)
  end

  local function input_path(title, placeholder)
    local path, why, detail = rex.ui.input{
      title = title,
      placeholder = placeholder,
      confirm = "Continue",
    }
    if path == nil then return prompt_failure(why, detail) end
    path = trim(path)
    if path == "" then
      error("A local key path is required", 0)
    end
    return path
  end

  local function confirm(title, description, label)
    local selected, why, detail = rex.ui.pick{
      title = title,
      placeholder = description,
      items = {
        { id = "confirm", title = label or "Confirm" },
        { id = "cancel", title = "Cancel" },
      },
    }
    if selected == nil then return prompt_failure(why, detail) end
    return selected == "confirm"
  end

  local function show_result(title, result)
    local detail = result.path or result.fingerprint or result.local_fingerprint or "Completed"
    local selected, why, prompt_detail = rex.ui.pick{
      title = title,
      placeholder = detail,
      items = { { id = "done", title = "Done" } },
    }
    if selected == nil then return prompt_failure(why, prompt_detail) end
    return result
  end

  rex.action{
    name = "ssh_key_manager",
    title = "Manage SSH Keys…",
    description = "Export, compare, or update selected 1Password SSH keys",
    category = "Security",
    keywords = "ssh key 1password op export import update compare fingerprint",
    run = function()
      if not rex.ui or not rex.ui.pick or not rex.ui.input then
        error("This action requires a Rex server and native prompt support", 0)
      end

      local action = pick_action()
      if action == false then return false end
      local item = pick_item(action)
      if item == false then return false end

      if action == "export" then
        local path = input_path("Export " .. item.title .. " to local path", "~/.ssh/key-name")
        if path == false then return false end
        local info = json({ ssh_key_manager, "path-info", path }, 10)
        local fingerprint = json({ ssh_key_manager, "fingerprint", item.id, item.vault_id }, 30).fingerprint
        local message = (info.exists and "Replace existing local key with " or "Create local key from ")
          .. item.vault .. " / " .. item.title
          .. " (" .. fingerprint .. ")"
        if not confirm("Export SSH key?", message, info.exists and "Replace local key" or "Export key") then
          return false
        end
        local result = json({ ssh_key_manager, "export", item.id, item.vault_id, path, "--force" }, 60)
        return show_result("SSH key exported", result)
      end

      local path = input_path("Local key for " .. item.title, "~/.ssh/key-name")
      if path == false then return false end
      local comparison = json({ ssh_key_manager, "compare", item.id, item.vault_id, path }, 60)
      local message = "Local: " .. comparison.local_fingerprint
        .. " · 1Password: " .. comparison.remote_fingerprint
      if action == "compare" then
        return show_result(comparison.matches and "SSH fingerprints match" or "SSH fingerprints differ", {
          local_fingerprint = message,
        })
      end

      if not confirm("Update 1Password SSH key?", message, "Replace 1Password key") then
        return false
      end
      local result = json({ ssh_key_manager, "update", item.id, item.vault_id, path }, 60)
      return show_result("1Password SSH key updated", result)
    end,
  }
end
