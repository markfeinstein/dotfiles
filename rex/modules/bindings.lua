return function(context)
  local prefix = context.prefix
  local password_picker_enabled = context.password_picker_enabled
  local terminal_creator = context.terminal_creator

-- Direct macOS overrides extend the built-in terminal workflow.
rex.bind("cmd+l", "session.previous")
rex.bind("cmd+shift+l", "session.next")
rex.bind("cmd+m", "model_picker")
rex.bind("cmd+`", "toggle_scratch_terminal")
-- yabai maps Cmd-H to this private direct chord so macOS Hide cannot win
-- and no prefix timing is involved.
rex.bind("ctrl+alt+cmd+[KeyH]", "client.sidebar.toggle")
rex.bind("cmd+shift+r", "client.config.reload")
rex.bind("cmd+u", "open_url_picker")
rex.bind("cmd+o", "file_picker")
rex.bind("cmd+f", "find_in_pane")

rex.action{
  name = "send_ctrl_space",
  title = "Send Ctrl-Space to Terminal",
  description = "Send Ctrl-Space to the invoking terminal without starting another key sequence.",
  category = "Pane",
  run = function(ctx)
    if ctx.block_id == nil then
      return false
    end
    local result, err = rex.block.call(terminal_creator, "input", {
      block_id = ctx.block_id,
      parts = { { key = "ctrl+space" } },
    })
    if result == nil then
      error(err, 0)
    end
    return true
  end,
}

-- Ctrl-Space adds workflow shortcuts without repeating the Mac tab and split keys.
prefix("ctrl+space", "send_ctrl_space")
-- Allow the same input without having to repeat the prefix chord.
prefix("space", "send_ctrl_space")
prefix("h", "client.key_hints.show")
prefix("r", "client.mode.enter", { name = "resize" })
prefix("shift+r", "client.config.reload")
if password_picker_enabled then
  prefix("shift+p", "password_picker")
end
prefix("l", "session.previous")
prefix("shift+l", "session.next")
prefix("b", "client.sidebar.toggle")
prefix("shift+b", "client.sidebar.activity.toggle")
prefix("o", "transpose_split")
prefix("u", "open_url_picker", { scope = "screen" })
prefix("y", "open_url_picker", { mode = "copy" })
prefix("shift+y", "open_url_picker", { mode = "copy", scope = "screen" })
prefix("w", "worktree_switch")
prefix("shift+w", "worktree_create")
prefix("f", "client.find.open")
prefix("g", "open_github_dashboard")
prefix("shift+g", "open_lazygit")
prefix("e", "edit_scrollback")
prefix("alt+n", "client.find.next")
prefix("alt+p", "client.find.previous")
prefix("up", "client.prompt.previous")
prefix("down", "client.prompt.next")
prefix("shift+=", "client.font.increase")
prefix("-", "client.font.decrease")
prefix("0", "client.font.reset")
prefix("t", "client.theme.change")
prefix("shift+t", "client.appearance.switch_mode", { mode = "toggle" })
prefix("alt+t", "client.tab_style.toggle")
-- Started from the command palette, the docs picker's prompt never shows
-- (the closing palette appears to cancel it), so give it a key.
prefix("shift+/", "rex_docs_picker")

-- Arrows always resize; Shift takes a larger step and Option moves floats.
-- Escape exits the mode without an explicit binding.
rex.mode("resize", { exclusive = true })
for _, direction in ipairs({ "left", "down", "up", "right" }) do
  for _, step in ipairs({
    { modifier = "", amount = 5, operation = "resize" },
    { modifier = "shift+", amount = 15, operation = "resize" },
    { modifier = "alt+", amount = 5, operation = "move" },
  }) do
    rex.bind("resize/" .. step.modifier .. direction, "adjust_pane_geometry", {
      amount = step.amount,
      direction = direction,
      operation = step.operation,
    })
  end
end
rex.bind("resize/=", "pane.balance")
rex.bind("resize/enter", "client.mode.exit")

end
