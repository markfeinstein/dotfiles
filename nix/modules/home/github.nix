_: {
  # gh-dash.nix adds the gh-dash extension.
  programs.gh = {
    enable = true;
    settings.git_protocol = "ssh";
  };
}
