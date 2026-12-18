{ lib, pkgs, pkgs-master ? pkgs, ... }:

let
  # ../packages.txt: one nixpkgs attribute per line, `#` comments.
  names = lib.pipe (builtins.readFile ../packages.txt) [
    (lib.splitString "\n")
    (map (line: lib.trim (builtins.head (lib.splitString "#" line))))
    (lib.filter (name: name != ""))
  ];

  lookup = name:
    lib.attrByPath (lib.splitString "." name)
      (throw "packages.txt: '${name}' is not a nixpkgs package (try `nix search nixpkgs ${name}`)")
      pkgs;

  # Platform-specific builds (e.g. ghostty-bin, macOS only) are skipped
  # where they don't build rather than failing the switch.
  listed = lib.filter (lib.meta.availableOn pkgs.stdenv.hostPlatform) (map lookup names);
in
{
  # Plain packages live in ../packages.txt; this file is for the ones that
  # need conditions, nixpkgs master, or programs.* config.
  home.packages = listed ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
    # macOS only. On CachyOS the pacman builds must win on PATH: Nix python3
    # can't load system libraries (gi, libz, libcuda), and Nix btop can't
    # load NVML, so it never sees the RTX 3090.
    pkgs.python3
    pkgs.btop
  ] ++ (with pkgs-master; [
    # AI tooling — pulled from nixpkgs master for faster-moving releases
    claude-code
  ]);

  # fzf keybindings (Ctrl-T file picker, Alt-C cd; atuin owns Ctrl-R)
  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    historyWidget.zsh.command = ""; # Ctrl-R belongs to atuin
  };

  # Searchable shell history; syncs E2E-encrypted between machines that
  # log into the same account (`atuin register` once, `atuin login`
  # elsewhere). Machines that never log in keep local-only history.
  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
    # Up-arrow stays with history-substring-search; atuin keeps Ctrl-R
    flags = [ "--disable-up-arrow" ];
    settings = {
      # Don't hijack `?` for atuin's AI assistant; flip to true to try it
      ai.enabled = false;
    };
  };
}
