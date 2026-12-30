{
  description = "System configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    brew-src = {
      url = "github:Homebrew/brew";
      flake = false;
    };

    nix-homebrew = {
      url = "github:zhaofengli-wip/nix-homebrew";
      inputs.brew-src.follows = "brew-src";
    };

    neovim-nightly-overlay = {
      url = "github:nix-community/neovim-nightly-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    obsidian-nvim = {
      url = "github:markfeinstein/obsidian.nvim/main";
      flake = false;
    };

    rex-picker = {
      url = "github:markfeinstein/rex-picker/main";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-packages = {
      url = "git+https://github.com/markfeinstein/nix-packages.git?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # Local checkout: rebuild refreshes the lock from committed main by default.
    pie = {
      url = "git+file:///Users/mark/dev/pie?ref=main";
      flake = false;
    };

    # rebuild moves this to the newest vX.Y.Z tag before updating the lock.
    pi-subagents = {
      url = "github:nicobailon/pi-subagents/v0.91.0"; # rebuild: latest-release
      flake = false;
    };

    yabai = {
      url = "github:markfeinstein/yabai/main";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
  };

  outputs = inputs: import ./nix inputs;
}
