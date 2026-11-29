{
  config,
  lib,
  ...
}:
{
  programs.bat = {
    enable = true;

    config = {
      theme = "ansi";
      style = "numbers,changes,header";
    };
  };

  # Home Manager rebuilds bat's asset cache even when no custom assets are
  # configured, which only recreates the built-in defaults and emits warnings
  # about the absent themes and syntaxes directories. Use bat's embedded assets
  # directly, clearing any stale user cache without activation noise.
  home.activation.batCache = lib.mkForce (
    lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      export XDG_CACHE_HOME=${lib.escapeShellArg config.xdg.cacheHome}
      run ${lib.getExe config.programs.bat.package} cache --clear >/dev/null
    ''
  );
}
