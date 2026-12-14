{ config, ... }: {
  programs.git = {
    enable = true;

    ignores = [
      ".plans/**"
    ];

    settings = {
      init.defaultBranch = "main";

      pull = {
        autoStash = true;
        rebase = true;
      };

      rebase.autoStash = true;

      rerere = {
        autoUpdate = true;
        enabled = true;
      };

      user = {
        name = config.profile.user.fullName;
        email = config.profile.user.email;
      };
    };
  };
}
