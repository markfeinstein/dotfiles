-- Open the SSH key manager in a visible terminal so 1Password can authorize
-- the CLI process in the correct terminal session.
return function(context)
  local open_terminal_layer = context.open_terminal_layer
  local ssh_key_manager = context.ssh_key_manager

  rex.action{
    name = "ssh_key_manager",
    title = "Manage SSH Keys…",
    description = "Open the SSH key manager in a floating terminal",
    category = "Security",
    keywords = "ssh key 1password op export import update compare fingerprint float",
    run = function()
      return open_terminal_layer(
        "SSH Key Manager",
        { ssh_key_manager, "interactive" },
        { 0.10, 0.10, 0.80, 0.80 }
      )
    end,
  }
end
