{ config, user, pkgs, lib, ... }:
{
    # Determinate already manages the Nix daemon, so nix-darwin shouldn't.
  nix.enable = false;

  nixpkgs.config.allowUnfree = true;
  nixpkgs.hostPlatform = "aarch64-darwin"; # use x86_64-darwin for Intel CPU

  system.primaryUser = user;
  # Plain string (not a path) so it never gets copied into the nix store.
  # Config symlinks (nvim, tmux) resolve here, so edits in the checkout
  # apply without a rebuild — same effect as mkOutOfStoreSymlink.
  dotfiles.dir = "/Users/${user}/.config/dotfiles";
  users.users.${user} = {
    home = "/Users/${user}";
  };
  system.stateVersion = 6;
  fonts.packages = [ pkgs.nerd-fonts.iosevka ];
  system.defaults = {
    NSGlobalDomain = {
      AppleInterfaceStyle = "Dark";
      KeyRepeat = 2;          # fast key repeat
      InitialKeyRepeat = 15;  # short delay before repeat
      _HIHideMenuBar = true;  # auto-hide the menu bar
      AppleShowAllExtensions = true;
    };
    dock.autohide = true;
    finder.FXPreferredViewStyle = "Nlsv";  # list view by default
    finder.CreateDesktop = false;          # clean desktop
    trackpad.Clicking = true;              # tap to click
  };
  nix-homebrew = {
    enable = true;
    autoMigrate = true;
    inherit user;
    # Written to ~/.homebrew/trust.json at activation, before brew bundle runs.
    trust.formulae = [ "superradcompany/tap/microsandbox" ];
  };
  homebrew = {
    enable = true;
    onActivation.cleanup = "zap";  # remove anything not listed here
    onActivation.autoUpdate = true;
    onActivation.extraFlags = [ "--force" ];
    taps = [
      "superradcompany/tap"  # microsandbox; zap cleanup untaps it otherwise
    ];
    brews = [
      "gh"
      "gnupg"
      "pango"
      "herdr"
      "agavra/tap/tuicr"  # TUI code-review tool from the agavra/tap third-party tap
      # microsandbox (`msb`) microVM sandboxes; bridge needs it. Listed with its trust
      # so zap cleanup keeps it; the Brewfile line gets `trusted: true`.
      { name = "superradcompany/tap/microsandbox"; trusted = true; }
      "tmux"
      "neovim"
      "jj"
      "starship"
      "ffmpeg"
      "fzf"
      "pyenv"
      "libb2"  # pyenv-built Python links _blake2 against this; zap cleanup removes it otherwise
      "awscli"
      "postgresql@15"
      "tfenv"  # manages terraform versions; avoids homebrew-core's removal of terraform (BSL license)
      "terragrunt"
      "cocoapods"  # chenplan's `make testflight-pilot` runs /opt/homebrew/bin/pod; zap cleanup removes it otherwise
      "cloudflared"  # manni's Cloudflare Access sign-in (`cloudflared access login/token`); zap cleanup removes it otherwise
    ];
    casks = [
      "claude-code"
    ];
  };
  modules = {
    homebrew.enable = false; # Defined inline
    editors = {
      nvim.enable = true;
    };
    # mkDefault so KRONOS (which reuses this config) can turn it off in flake.nix
    dev.hardware-hacking.enable = lib.mkDefault true;
    # AGENTS.md / CLAUDE.md pointing agents at the Obsidian vault; KRONOS
    # overrides the role to "work" in flake.nix.
    dev.coding-agents.enable = true;
    # Verified personal plugins on Damocles only; KRONOS shares this module
    # but must not acquire private plugins or opt into tracing/editor changes.
    dev.coding-agents.piPackages = lib.optionals
      (config.environment.variables.NIX_FLAKE_HOST == "DAMOCLES") [
        "git:github.com/kylesnowschwartz/pi-bionic-reading@88e912e677321de293543af4d5a77e2325eaa24e"
        "npm:@langchain/langsmith-pi-extension@0.2.1"
        "git:git@github.com:jack-michaud/pi-nvim.git@2723c28f0fb1b7bc165aa01a0f7fc55f333b312c"
      ];
    dev.coding-agents.piPackageAliases = lib.optionalAttrs
      (config.environment.variables.NIX_FLAKE_HOST == "DAMOCLES") {
        "../../Code/github.com/kylesnowschwartz/pi-bionic-reading" =
          "git:github.com/kylesnowschwartz/pi-bionic-reading";
        "/Users/${user}/Code/github.com/kylesnowschwartz/pi-bionic-reading" =
          "git:github.com/kylesnowschwartz/pi-bionic-reading";
      };
    # Current Go toolchain (go + gopls) from nixpkgs. The system Go at
    # /usr/local/bin/go is 1.11 (2018) and cannot build modern Go modules.
    # KRONOS gets it too since it reuses this config.
    dev.go.enable = true;
    # Private Go tool (flake input, built from source); KRONOS gets it too
    # since it reuses this config.
    dev.comment-trainer.enable = true;
    # Private Node/TS tool (flake input, builds its own buildNpmPackage
    # output); KRONOS gets it too since it reuses this config.
    dev.agent-harness.enable = true;
    # Upstream treehouse v2.3.0 (flake input, built from source), with
    # TREEHOUSE_VCS=jj set so it uses its jj backend on this machine.
    # KRONOS gets it too since it reuses this config.
    dev.treehouse.enable = true;
    # The Prime Agent runtime itself, installed by the vendor installer at
    # activation time (see the module for why it is not a nix package); the
    # skills it loads come from dev.coding-agents above. KRONOS gets it too.
    dev.prime-agent.enable = true;
    # Nightly copy of ~/.claude/projects and ccsa.db to ~/Backups/claude/DAMOCLES
    # and spark:~/Backups/claude/DAMOCLES. mkDefault so KRONOS turns it off.
    services.claude-backup = {
      enable = lib.mkDefault true;
      ccsaDb = "/Users/${user}/Code/github.com/jack-michaud/claude-code-session-aggregator/ccsa.db";
      remote = "spark:Backups/claude/DAMOCLES";
    };
    shells = {
      tmux.enable = true;
      zsh.enable = true;
      herdr.enable = true;
      # Add trusted GitHub plugins here; activation runs missing entries via
      # `herdr plugin install --yes`. Herdr owns versions and later updates.
      herdr.plugins = [
        "NathanFlurry/herdr-plugin-jj-workspace"
      ] ++ lib.optionals (config.environment.variables.NIX_FLAKE_HOST == "DAMOCLES") [
        # Add personal plugins to this list (not shared with KRONOS).
        "eliasstravik/herdr-projects"
      ];
    };
    desktop = {
      terminals.alacritty.enable = true;
      jankyborders.enable = true;
    };
  };
}
