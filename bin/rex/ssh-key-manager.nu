def fail [message: string] {
    print -e $"ssh-key-manager: ($message)"
    exit 1
}

def require-value [name: string, value: any] {
    if ($value | is-empty) {
        fail $"missing ($name)"
    }
}

def expanded-path [value: string] {
    $value | path expand
}

def item-fields [vault_id: string, item_id: string, field: string] {
    let direct = $"op://($vault_id)/($item_id)/($field)"
    let sectioned = $"op://($vault_id)/($item_id)/ssh key/($field)"
    [$direct, $sectioned] | uniq
}

def require-op-session [] {
    let current = (op whoami | complete)
    if $current.exit_code == 0 {
        return
    }

    let signed_in = (op signin --raw | complete)
    if $signed_in.exit_code != 0 {
        fail "1Password CLI could not sign in through the desktop app; enable Integrate with 1Password CLI and try again"
    }
    let session = ($signed_in.stdout | str trim)
    if $session == "" {
        fail "1Password CLI returned an empty session; enable Integrate with 1Password CLI and try again"
    }

    # Keep the short-lived token only in this process tree. Rex's hidden
    # terminal does not inherit OP_SESSION from the interactive Nushell pane.
    $env.OP_SESSION = $session
    let verified = (op whoami | complete)
    if $verified.exit_code != 0 {
        fail "1Password CLI sign-in did not establish a session for the SSH key manager"
    }
}

def list-items [] {
    let result = (op item list --categories "SSH Key" --format json | complete)
    if $result.exit_code != 0 {
        fail ($result.stderr | str trim)
    }

    let items = try {
        $result.stdout | from json
    } catch {
        fail "1Password returned invalid JSON"
    }

    $items
    | each { |item|
        let vault = $item.vault
        {
            id: $item.id
            title: $item.title
            vault: (try { $vault.name } catch { $vault })
            vault_id: (try { $vault.id } catch { $vault })
        }
    }
    | to json
}

def local-fingerprint [path: string] {
    let target = (expanded-path $path)
    if not ($target | path exists) {
        fail $"local key does not exist: ($target)"
    }

    let public = if (($target + ".pub") | path exists) {
        let fingerprint = (ssh-keygen -lf ($target + ".pub") | complete)
        if $fingerprint.exit_code != 0 {
            fail ($fingerprint.stderr | str trim)
        }
        $fingerprint
    } else {
        let derived = (ssh-keygen -y -f $target | complete)
        if $derived.exit_code != 0 {
            fail ($derived.stderr | str trim)
        }
        $derived.stdout | ssh-keygen -lf - | complete
    }
    let fingerprint = $public
    if $fingerprint.exit_code != 0 {
        fail ($fingerprint.stderr | str trim)
    }
    $fingerprint.stdout | str trim
}

def remote-public-key [vault_id: string, item_id: string] {
    mut last_error = "could not read the public key"
    for $reference in (item-fields $vault_id $item_id "public key") {
        let result = (op read $reference | complete)
        if $result.exit_code == 0 {
            return ($result.stdout | str trim)
        }
        $last_error = ($result.stderr | str trim)
    }
    fail $last_error
}

def remote-fingerprint [vault_id: string, item_id: string] {
    let public = (remote-public-key $vault_id $item_id)
    let fingerprint = ($public | ssh-keygen -lf - | complete)
    if $fingerprint.exit_code != 0 {
        fail ($fingerprint.stderr | str trim)
    }
    $fingerprint.stdout | str trim
}

def compare-key [item_id: string, vault_id: string, path: string] {
    let local_path = (expanded-path $path)
    let local = (local-fingerprint $local_path)
    let remote = (remote-fingerprint $vault_id $item_id)
    {
        item_id: $item_id
        vault_id: $vault_id
        path: $local_path
        local_fingerprint: $local
        remote_fingerprint: $remote
        matches: ($local == $remote)
    } | to json
}

def export-key [item_id: string, vault_id: string, path: string, force: bool] {
    let target = (expanded-path $path)
    let parent = ($target | path dirname)
    if not ($parent | path exists) {
        fail $"parent directory does not exist: ($parent)"
    }
    if ($target | path exists) and not $force {
        fail $"local key already exists: ($target); confirm the replacement first"
    }

    let public_key = (remote-public-key $vault_id $item_id)
    let temporary = (^mktemp $"($parent)/.ssh-key-manager.XXXXXX" | str trim)
    mut last_error = "could not read the private key"
    mut copied = false
    for $reference in (item-fields $vault_id $item_id "private key") {
        let result = (op read --file-mode 0600 --out-file $temporary $reference | complete)
        if $result.exit_code == 0 {
            $copied = true
            break
        }
        $last_error = ($result.stderr | str trim)
    }

    if not $copied {
        rm -f $temporary
        fail $last_error
    }

    let public_temporary = (^mktemp $"($parent)/.ssh-key-manager.XXXXXX" | str trim)
    ($public_key + "\n") | save --force $public_temporary
    mv -f $temporary $target
    mv -f $public_temporary ($target + ".pub")
    chmod 600 $target
    chmod 644 ($target + ".pub")
    {
        action: "exported"
        path: $target
        fingerprint: (local-fingerprint $target)
    } | to json
}

def update-item [item_id: string, vault_id: string, path: string] {
    let target = (expanded-path $path)
    let fingerprint = (local-fingerprint $target)
    let result = (
        op item get $item_id --vault $vault_id --reveal --format json
        | jq --rawfile privateKey $target '
            def is_private_key:
              ((.label // .name // .id // "") | ascii_downcase) == "private key";
            def replace_private_key:
              if is_private_key then .value = $privateKey else . end;
            ([.fields[]? | select(is_private_key)] +
             [.sections[]?.fields[]? | select(is_private_key)]) as $matches |
            if ($matches | length) != 1 then
              error("expected exactly one private key field")
            else
              (if has("fields") then .fields |= map(replace_private_key) else . end) |
              (if has("sections") then
                .sections |= map(if has("fields") then .fields |= map(replace_private_key) else . end)
               else . end)
            end
          '
        | op item edit $item_id --vault $vault_id
        | complete
    )
    if $result.exit_code != 0 {
        fail ($result.stderr | str trim)
    }

    {
        action: "updated"
        item_id: $item_id
        vault_id: $vault_id
        path: $target
        fingerprint: $fingerprint
    } | to json
}

def path-info [path: string] {
    let target = (expanded-path $path)
    {
        path: $target
        exists: ($target | path exists)
    } | to json
}

def choose [title: string, lines: list<string>] {
    if ($lines | is-empty) {
        return null
    }
    let result = ($lines
        | str join "\n"
        | fzf --height=80% --layout=reverse --border --prompt $"($title)> "
        | complete)
    if $result.exit_code != 0 {
        return null
    }
    let selection = ($result.stdout | str trim)
    if $selection == "" { null } else { $selection }
}

def confirm-action [message: string] {
    let answer = (input $"($message) [y/N] ")
    ($answer | str lowercase | str trim) in ["y", "yes"]
}

def pause [] {
    input "Press Enter to continue" | ignore
}

def select-item [action: string] {
    let items = (list-items | from json)
    let lines = ($items | each { |item|
        $"($item.id)\t($item.vault_id)\t($item.title)\t($item.vault)"
    })
    let selected = (choose $"($action) · 1Password key" $lines)
    if $selected == null {
        return null
    }
    let fields = ($selected | split row "\t")
    {
        id: ($fields | get 0)
        vault_id: ($fields | get 1)
        title: ($fields | get 2)
        vault: ($fields | get 3)
    }
}

def ask-path [prompt: string] {
    let value = (input $prompt | str trim)
    if $value == "" { null } else { $value }
}

def interactive-export [item: record] {
    let path = (ask-path $"Local path for ($item.title) [~/.ssh/key-name]: ")
    if $path == null { return }
    let info = (path-info $path | from json)
    let fingerprint = (remote-fingerprint $item.vault_id $item.id)
    let operation = if $info.exists { "Replace existing" } else { "Create" }
    if not (confirm-action $"($operation) ($info.path) from ($item.vault) / ($item.title) ($fingerprint)?") {
        return
    }
    print (export-key $item.id $item.vault_id $path true)
    pause
}

def interactive-compare-or-update [item: record, update: bool] {
    let path = (ask-path $"Local key for ($item.title) [~/.ssh/key-name]: ")
    if $path == null { return }
    let comparison = (compare-key $item.id $item.vault_id $path | from json)
    print $"Local:      ($comparison.local_fingerprint)"
    print $"1Password: ($comparison.remote_fingerprint)"
    if not $update {
        print (if $comparison.matches { "Fingerprints match" } else { "Fingerprints differ" })
        pause
        return
    }
    if not (confirm-action "Replace the 1Password private key with this local key?") {
        return
    }
    print (update-item $item.id $item.vault_id $path)
    pause
}

def interactive [] {
    require-op-session
    loop {
        let selected = (choose "SSH key manager" [
            "export\tExport a 1Password key to a local file"
            "update\tUpdate a 1Password key from a local file"
            "compare\tCompare local and 1Password fingerprints"
        ])
        if $selected == null {
            return
        }
        let action = ($selected | split row "\t" | get 0)
        let item = (select-item $action)
        if $item == null {
            return
        }
        if $action == "export" {
            interactive-export $item
        } else if $action == "update" {
            interactive-compare-or-update $item true
        } else {
            interactive-compare-or-update $item false
        }
    }
}

def main [
    action: string = "help"
    item_id?: string
    vault_id?: string
    path?: string
    --force (-f)
] {
    if $action == "interactive" {
        return (interactive)
    }

    if $action in ["list", "fingerprint", "export", "compare", "update"] {
        require-op-session
    }

    if $action == "list" {
        return (list-items)
    }

    if $action == "path-info" {
        require-value "path" $item_id
        return (path-info $item_id)
    }

    if $action == "fingerprint" {
        require-value "item id" $item_id
        require-value "vault id" $vault_id
        return ({ fingerprint: (remote-fingerprint $vault_id $item_id) } | to json)
    }

    if $action in ["export", "compare", "update"] {
        require-value "item id" $item_id
        require-value "vault id" $vault_id
        require-value "path" $path
    }

    if $action == "export" {
        return (export-key $item_id $vault_id $path $force)
    }
    if $action == "compare" {
        return (compare-key $item_id $vault_id $path)
    }
    if $action == "update" {
        return (update-item $item_id $vault_id $path)
    }

    print "Usage: ssh-key-manager <interactive|list|path-info|fingerprint|export|compare|update> ..."
}
