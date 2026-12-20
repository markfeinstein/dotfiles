{ lib, pkgs, ... }:
let
  # OMP's full preset without session_name and usage. Built-in presets ignore
  # segment overrides, so keep the full preset's wider path on a custom bar.
  statusLine = {
    leftSegments = [
      "pi"
      "vim"
      "hostname"
      "model"
      "mode"
      "path"
      "git"
      "pr"
      "subagents"
    ];
    rightSegments = [
      "cache_hit"
      "token_in"
      "token_out"
      "token_rate"
      "cache_read"
      "cache"
      "cost"
      "context_pct"
      "time_spent"
      "time"
    ];
    segmentOptions.path.maxLength = 50;
  };
  ompConfig = "${pkgs.omp}/bin/omp --profile default config set";
in
{
  home.packages = [ pkgs.omp ];

  # Let OMP lock and update its writable config rather than linking it into the store.
  home.activation.configureOmpStatusLine = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    ${lib.concatMapAttrsStringSep "\n" (key: value: ''
      run ${ompConfig} statusLine.${key} ${lib.escapeShellArg (builtins.toJSON value)}
    '') statusLine}
    run ${ompConfig} statusLine.preset custom
  '';
}
