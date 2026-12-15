{
  config,
  lib,
  pkgs,
  ...
}:
let
  theme = import ../../lib/theme.nix;
  yamlFormat = pkgs.formats.yaml { };

  # gh-dash's color library sends 24-bit RGB even for ANSI indices, so the
  # terminal palette never applies. Give it the Rosé Pine colors directly.
  dashColors =
    variant:
    let
      c = theme.colors variant;
    in
    {
      text = {
        primary = c.text;
        secondary = c.subtle;
        inverted = c.base;
        faint = c.muted;
        warning = c.gold;
        success = c.pine;
        error = c.love;
        actor = c.subtle;
      };
      background.selected = c.highlightMed;
      border = {
        primary = c.highlightHigh;
        secondary = c.muted;
        faint = c.highlightLow;
      };
      icon = {
        newcontributor = c.foam;
        contributor = c.iris;
        collaborator = c.gold;
        member = c.gold;
        owner = c.rose;
        unknownrole = c.muted;
      };
    };

  # gh-dash always loads config.yml (dark colors) and merges GH_DASH_CONFIG
  # over it, so the light overlay holds only the colors.
  lightOverlay = yamlFormat.generate "gh-dash-rose-pine-dawn.yml" {
    theme.colors = dashColors "rose-pine-dawn";
  };

  ghDashWrapper = pkgs.writeShellApplication {
    name = "gh-dash";
    text = ''
      light_config=${lightOverlay}

      # Ask the terminal for its color scheme (CSI ? 996 n; 997;1 is dark,
      # 997;2 is light). The trailing device-attributes query is answered by
      # every terminal, so the read ends promptly without a late reply leaking
      # into gh-dash's input.
      terminal_scheme() {
        [[ -t 0 && -t 1 ]] || return 1
        local saved reply="" da_end=c
        saved=$(stty -g </dev/tty) || return 1
        stty -echo -icanon min 1 time 0 </dev/tty
        printf '\e[?996n\e[c' >/dev/tty
        IFS= read -r -s -t 1 -d "$da_end" reply </dev/tty || true
        stty "$saved" </dev/tty
        case $reply in
          *'[?997;1n'*) echo dark ;;
          *'[?997;2n'*) echo light ;;
          *) return 1 ;;
        esac
      }

      system_scheme() {
        [[ -x /usr/bin/defaults ]] || return 1
        if /usr/bin/defaults read -g AppleInterfaceStyle >/dev/null 2>&1; then
          echo dark
        else
          echo light
        fi
      }

      explicit_config=0
      for arg in "$@"; do
        case $arg in
          -c | --config | --config=*) explicit_config=1 ;;
        esac
      done

      if [[ -z ''${GH_DASH_CONFIG:-} && $explicit_config -eq 0 ]]; then
        scheme=$(terminal_scheme || system_scheme || echo dark)
        if [[ $scheme == light ]]; then
          export GH_DASH_CONFIG=$light_config
        fi
      fi

      exec ${lib.getExe pkgs.gh-dash} "$@"
    '';
  };

  # gh links each extension as <pname>/<bin>, so keep gh-dash's name.
  ghDash =
    pkgs.runCommand "gh-dash-rose-pine"
      {
        pname = "gh-dash";
        inherit (pkgs.gh-dash) version;
        meta.mainProgram = "gh-dash";
      }
      ''
        mkdir -p "$out/bin"
        ln -s ${lib.getExe ghDashWrapper} "$out/bin/gh-dash"
      '';
in
{
  # This file may predate Home Manager ownership (for example, from a direct
  # gh-dash install), so replace it when adopting the managed configuration.
  xdg.configFile."gh-dash/config.yml".force = true;

  programs.gh-dash = {
    enable = true;
    package = ghDash;
    settings = {
      prSections = [
        {
          title = "My Pull Requests";
          filters = "is:open author:@me";
        }
        {
          title = "Needs My Review";
          filters = "is:open review-requested:@me";
        }
        {
          title = "Involved";
          filters = "is:open involves:@me -author:@me";
        }
      ];
      issuesSections = [
        {
          title = "My Issues";
          filters = "is:open author:@me";
        }
        {
          title = "Assigned";
          filters = "is:open assignee:@me";
        }
        {
          title = "Involved";
          filters = "is:open involves:@me -author:@me";
        }
      ];
      notificationsSections = [
        {
          title = "All";
          filters = "";
        }
        {
          title = "Created";
          filters = "reason:author";
        }
        {
          title = "Participating";
          filters = "reason:participating";
        }
        {
          title = "Mentioned";
          filters = "reason:mention";
        }
        {
          title = "Review Requested";
          filters = "reason:review-requested";
        }
        {
          title = "Assigned";
          filters = "reason:assign";
        }
        {
          title = "Subscribed";
          filters = "reason:subscribed";
        }
        {
          title = "Team Mentioned";
          filters = "reason:team-mention";
        }
      ];
      repo = {
        branchesRefetchIntervalSeconds = 30;
        prsRefetchIntervalSeconds = 60;
      };
      defaults = {
        preview = {
          open = true;
          width = 0.45;
          height = 0.6;
          position = "auto";
        };
        prsLimit = 20;
        prApproveComment = "LGTM";
        issuesLimit = 20;
        notificationsLimit = 20;
        view = "prs";
        layout = {
          prs = {
            updatedAt.width = 5;
            createdAt.width = 5;
            repo.width = 20;
            author.width = 15;
            authorIcon.hidden = false;
            labels = {
              width = 22;
              hidden = true;
            };
            assignees = {
              width = 20;
              hidden = true;
            };
            base = {
              width = 15;
              hidden = true;
            };
            lines.width = 15;
          };
          issues = {
            updatedAt.width = 5;
            createdAt.width = 5;
            repo.width = 15;
            creator.width = 10;
            creatorIcon.hidden = false;
            assignees = {
              width = 20;
              hidden = true;
            };
          };
        };
        refetchIntervalMinutes = 30;
      };
      keybindings = { };
      repoPaths = { };
      theme = {
        ui = {
          sectionsShowCount = true;
          table = {
            showSeparator = true;
            compact = false;
          };
        };
        colors = dashColors config.dotfiles.theme.darkVariant;
      };
      pager.diff = "";
      confirmQuit = false;
      showAuthorIcons = true;
      smartFilteringAtLaunch = true;
      includeReadNotifications = true;
    };
  };
}
