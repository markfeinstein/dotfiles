# Optional local SSH keys from 1Password

The 1Password SSH agent remains the default. Local export is separate and off
unless you explicitly select one or more vaults. An export copies **every SSH
key** in those vaults into unencrypted local files (`0600`, in a `0700` directory
under `~/.ssh/onepassword-export`). Use only vaults whose keys may be stored on
that host. The private keys are never stored in Nix.

Set `profile.ssh.onePasswordExport` on a profile or host. Find the vault and item
IDs using the 1Password CLI; replace the placeholder IDs below. The optional
identity mapping applies to an exact host and user, only when the exported file
exists. Other connections keep their usual agent behavior.

```nix
profile.ssh.onePasswordExport = {
  vaults = [ "xxxxxxxxxxxxxxxxxxxxxxxxxx" ];
  revision = 1;
  identities = [
    {
      host = "example.com";
      user = "deploy";
      vault = "xxxxxxxxxxxxxxxxxxxxxxxxxx";
      item = "yyyyyyyyyyyyyyyyyyyyyyyyyy";
    }
  ];
};
```

Normal activation only checks the local export manifest. To import keys, run
`rebuild --no-update --sync-ssh-keys` from your user session with 1Password CLI
access. The importer runs after the switch, outside `sudo`. You can also run
`~/.ssh/onepassword-export-sync --sync` directly after activation.

Bump `revision` when adding, rotating, or removing keys in 1Password. A failed
refresh leaves the previous key set intact. Setting `vaults = [ ];` disables
sync and the managed bindings but does not erase existing exported files.
