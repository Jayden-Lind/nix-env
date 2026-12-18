{ pkgs, ... }:

# M1 MacBook — macOS-only packages and overrides go here.
{
  # Copy GUI apps (e.g. Ghostty from packages.txt) into
  # ~/Applications/Home Manager Apps instead of symlinking them, so Spotlight,
  # Launchpad and the Dock can find them. This is the default from
  # stateVersion 25.11; our 25.05 pin still defaults to linkApps.
  targets.darwin.linkApps.enable = false;
  targets.darwin.copyApps.enable = true;

  # Example:
  # home.packages = with pkgs; [ colima ];
}
