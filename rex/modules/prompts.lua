-- Actions built on Rex's native prompts (rex.ui.input and rex.ui.pick).
-- Prompts appear on every connected Rex app, including phones, so never put
-- scrollback, history, passwords, or other private text in them.
return function(context)
  local terminal_creator = context.terminal_creator
  local terminal_shell = context.terminal_shell
  local process_cwd = context.process_cwd
  local normalized_process_name = context.normalized_process_name
  local home = os.getenv("HOME") or ""

  local function prompt_failure(why, detail)
    return { status = why, detail = detail }
  end

  local function trim(text)
    return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
  end

  local function abbreviate(path)
    if home ~= "" and path:sub(1, #home) == home then
      return "~" .. path:sub(#home + 1)
    end
    return path
  end

  local function inside(path, root)
    return path == root or path:sub(1, #root + 1) == root .. "/"
  end

  local function block_cwd(block_id)
    if block_id == nil then return nil end
    local process = rex.block.call(terminal_creator, "process", { block_id = block_id })
    return process and process_cwd(process) or nil
  end

  local function session_output(argv, timeout)
    local result, err = rex.exec.session(argv, { timeout = timeout })
    if not result then error("Unable to run git-project on the session host: " .. tostring(err), 0) end
    if result.timed_out then error("git-project timed out; check the session host before retrying", 0) end
    if result.truncated then error("Incomplete git-project output; check the session host", 0) end
    if not result.ok then error("git-project failed: " .. trim(result.output), 0) end
    return result.output
  end

  -- git-project lists every project under ~/dev as tab-separated rows:
  -- kind, path, project, space (the branch for a worktree), common Git dir.
  local function list_projects()
    -- Session execution captures rendered terminal text. Protect TSV tabs
    -- from expansion to spaces before the output reaches the terminal.
    local output = session_output({ "bash", "-o", "pipefail", "-c", "git-project list | jq -Rs ." }, 15)
    local rows, err = rex.json.decode(output)
    if type(rows) ~= "string" then error("Invalid git-project list output: " .. tostring(err), 0) end
    local worktrees, roots = {}, {}
    for line in rows:gmatch("[^\n]+") do
      local kind, path, project, space, git_dir =
        line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
      if kind == "worktree" then
        table.insert(worktrees, { path = path, project = project, branch = space })
      elseif kind == "repo-root" then
        table.insert(roots, { path = path, project = project, git_dir = git_dir })
      end
    end
    return worktrees, roots
  end

  -- Prefer a plain tab whose pane already sits in the worktree; fall back to
  -- an agent tab there. Floating layers don't count.
  local function find_window(session_id, path)
    local view = rex.session.view{ session_id = session_id }
    if view == nil then return nil end
    local fallback
    for index, window in ipairs(view.windows or {}) do
      local label = window.label or ""
      local agent = label:find("^Agent · ") ~= nil or label:find("^subagent%-") ~= nil
      for _, layer in ipairs(window.layers or {}) do
        if layer.kind ~= "floating" then
          for _, block in ipairs(layer.blocks or {}) do
            local cwd = block.creator_name == terminal_creator and block_cwd(block.block_id) or nil
            if cwd ~= nil and inside(cwd, path) then
              local match = { index = index, block_id = block.block_id }
              if not agent then return match end
              fallback = fallback or match
            end
          end
        end
      end
    end
    return fallback
  end

  local function open_worktree(ctx, path, label)
    local match = find_window(ctx.session_id, path)
    if match ~= nil then
      local focused, err = rex.session.focus_block{ session_id = ctx.session_id, block_id = match.block_id }
      if focused == nil then error("Unable to focus the worktree pane: " .. tostring(err), 0) end
      rex.client.queue("client.tab.goto", { index = match.index })
      return { path = path, opened = false, index = match.index, block_id = match.block_id }
    end
    local created, err = rex.session.new_window{
      session_id = ctx.session_id,
      window_label = label,
      layout = rex.layout.block{
        flavor = terminal_shell,
        options = {
          -- Resolve Nushell on that host, not via this config's Nix store.
          command = { "nu" },
          cwd = path,
        },
      },
    }
    if created == nil then error("Unable to open a tab for " .. path .. ": " .. tostring(err), 0) end
    return { path = path, opened = true, window_id = created.window_id }
  end

  local function project_of(path, roots)
    for _, root in ipairs(roots) do
      if inside(path, root.path) then return root.project end
    end
    return nil
  end

  -- Pi owns the model catalog and renders the floating picker. Rex only
  -- forwards the shortcut into the focused Pi terminal, which keeps this path
  -- independent of the remote host's filesystem, shell, and netcat binary.
  rex.action{
    name = "model_picker",
    title = "Select Pi Model",
    description = "Open Pi's floating model picker for the focused session.",
    category = "Pane",
    keywords = "pi model picker floating ai",
    run = function(ctx)
      if ctx.block_id == nil then error("the model picker needs a focused Pi pane", 0) end
      local process = rex.block.call(terminal_creator, "process", { block_id = ctx.block_id })
      if process == nil or normalized_process_name(process.foreground) ~= "pi" then
        return false
      end
      -- Kitty CSI-u for super+m, handled by rex-model-picker.ts without
      -- typing into the Pi editor or sending Enter.
      local written, err = rex.block.call(terminal_creator, "write", {
        block_id = ctx.block_id,
        data = "\27[109;9u",
      })
      if written == nil then error("Unable to open Pi's model picker: " .. tostring(err), 0) end
      return true
    end,
  }

  -- Worktree paths and branch names appear on every connected app.
  rex.action{
    name = "worktree_switch",
    title = "Switch to Worktree…",
    description = "Pick a worktree under ~/dev and go to its tab, or open a new tab there.",
    category = "Tab",
    keywords = "worktree branch project repo switch git",
    run = function(ctx)
      local worktrees, roots = list_projects()
      if #worktrees == 0 then error("git-project found no worktrees", 0) end
      local here = block_cwd(ctx.block_id)
      local current_project = here and project_of(here, roots) or nil
      local items, by_path = {}, {}
      local function add(worktree)
        local current = here ~= nil and inside(here, worktree.path)
        table.insert(items, {
          id = worktree.path,
          title = worktree.project .. " · " .. worktree.branch,
          subtitle = abbreviate(worktree.path),
          icon = "branch",
          detail = current and "here" or nil,
        })
        by_path[worktree.path] = worktree
      end
      for _, worktree in ipairs(worktrees) do
        if worktree.project == current_project then add(worktree) end
      end
      for _, worktree in ipairs(worktrees) do
        if worktree.project ~= current_project then add(worktree) end
      end

      local path, why, detail = rex.ui.pick{
        title = "Switch to worktree",
        placeholder = "Filter by project or branch",
        items = items,
      }
      if path == nil then
        if why == "cancelled" then return false end
        error("Unable to show the worktree picker: " .. tostring(why) .. " " .. tostring(detail or ""), 0)
      end
      local worktree = by_path[path]
      return open_worktree(ctx, path, worktree.project .. " · " .. worktree.branch)
    end,
  }

  rex.action{
    name = "worktree_create",
    title = "New Worktree…",
    description = "Pick a project under ~/dev, name a branch, create its worktree with git-project, and open a tab there.",
    category = "Tab",
    keywords = "worktree branch project repo new create git",
    run = function(ctx)
      local _, roots = list_projects()
      if #roots == 0 then error("git-project found no projects", 0) end
      local here = block_cwd(ctx.block_id)
      local items, by_path = {}, {}
      local function add(root)
        local current = here ~= nil and inside(here, root.path)
        table.insert(items, {
          id = root.path,
          title = root.project,
          subtitle = abbreviate(root.path),
          icon = "folder",
          detail = current and "here" or nil,
        })
        by_path[root.path] = root
      end
      for _, root in ipairs(roots) do
        if here ~= nil and inside(here, root.path) then add(root) end
      end
      for _, root in ipairs(roots) do
        if not (here ~= nil and inside(here, root.path)) then add(root) end
      end

      local root_path, why, detail = rex.ui.pick{
        title = "New worktree in…",
        placeholder = "Filter projects",
        items = items,
      }
      if root_path == nil then
        if why == "cancelled" then return false end
        error("Unable to show the project picker: " .. tostring(why) .. " " .. tostring(detail or ""), 0)
      end
      local root = by_path[root_path]

      local branch
      branch, why, detail = rex.ui.input{
        title = "Branch for the new " .. root.project .. " worktree",
        placeholder = "feat/short-name",
        confirm = "Create worktree",
      }
      if branch == nil then
        if why == "cancelled" then return false end
        error("Unable to ask for a branch: " .. tostring(why) .. " " .. tostring(detail or ""), 0)
      end
      branch = trim(branch)
      if not branch:match("^[A-Za-z0-9][A-Za-z0-9._/-]*$") or branch:find("..", 1, true) then
        error("Not a usable branch name: " .. branch, 0)
      end

      -- An existing branch gets a worktree as is; a new one starts from the
      -- default branch, as git-project and Worktrunk decide.
      local output = session_output({ "git-project", "worktree", "--branch", branch, "--git-dir", root.git_dir }, 180)
      local path
      for line in output:gmatch("[^\n]+") do path = trim(line) end
      if path == nil or path:sub(1, 1) ~= "/" then
        error("git-project did not report the new worktree's path", 0)
      end
      return open_worktree(ctx, path, root.project .. " · " .. branch)
    end,
  }

  -- Agents run this with `rex do ask_user question=... options=...`, and the
  -- answer comes back as the action's JSON result. A missing answer is a
  -- result too, so a caller can tell a cancel from a timeout.
  rex.action{
    name = "ask_user",
    title = "Ask the User…",
    description = "Ask a question on every connected Rex app and return the answer. Meant for agents through rex do; "
      .. "the question is visible on every device, so it must not contain secrets.",
    category = "Agents",
    keywords = "agent question prompt answer approve choose",
    args = {
      question = "string",
      options = "array?",
      placeholder = "string?",
      value = "string?",
      confirm = "string?",
      allow_other = "boolean?",
      multiple = "boolean?",
      timeout = "integer?",
    },
    run = function(_ctx, args)
      if not rex.ui or not rex.ui.pick then
        return prompt_failure("unsupported", "This Rex server has no native prompts")
      end
      local question = args.question
      if type(question) ~= "string" or question == "" then
        error("ask_user needs a question", 0)
      end
      local timeout = args.timeout
      if timeout ~= nil and (timeout < 1 or timeout > 3600) then
        error("timeout must be between 1 and 3600 seconds", 0)
      end

      local options = args.options or {}
      if #options == 0 then
        local text, why, detail = rex.ui.input{
          title = question,
          placeholder = args.placeholder,
          value = args.value,
          confirm = args.confirm,
          timeout = timeout,
        }
        if text == nil then return prompt_failure(why, detail) end
        return { status = "answered", answer = text }
      end

      local answer, why, detail = rex.ui.pick{
        title = question,
        placeholder = args.placeholder,
        value = args.value,
        confirm = args.confirm,
        items = options,
        allow_other = args.allow_other == true,
        multiple = args.multiple == true,
        timeout = timeout,
      }
      if answer == nil then return prompt_failure(why, detail) end
      if type(answer) == "table" and answer.text ~= nil then
        return { status = "answered", answer = answer.text, other = true }
      end
      return { status = "answered", answer = answer }
    end,
  }
end
