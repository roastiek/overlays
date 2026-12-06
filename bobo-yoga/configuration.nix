# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    # Include the results of the hardware scan.
    ./hardware/configuration.nix
    ./dev-services.nix
    ./incus.nix
    ../modules/audio.nix
    ../modules/backup.nix
    ../modules/boot-splash.nix
    ../modules/chrome-gnome-shell.nix
    ../modules/desktop.nix
    ../modules/extensions.nix
    ../modules/fonts.nix
    ../modules/games.nix
    ../modules/locales.nix
    ../modules/mypkgs.nix
    ../modules/network-shares.nix
    ../modules/network.nix
    ../modules/nix.nix
    ../modules/nix-index.nix
    ../modules/printing.nix
    ../modules/secure-boot.nix
    ../modules/sentinelone.nix
    ../modules/snapshots.nix
    ../modules/system-services.nix
    ../modules/users.nix
    ../privatemodules/work-certs.nix
  ];

  nixpkgs.overlays = [
    (import ../privatepkgs)
  ];

  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "26.05"; # Did you read the comment?

  environment.systemPackages = with pkgs; [
    easyeffects
  ];

  networking.hostName = "bobo-yoga"; # Define your hostname.

  networking.networkmanager.plugins = with pkgs; [
    networkmanager-openconnect
    networkmanager-openvpn
  ];

  networking.wireless.enableHardening = false;

  # Token file is created manually (root-readable); it is only read on the
  # first start, when /var/lib/sentinelone is empty.
  services.sentinelone = {
    enable = true;
    sentinelOneManagementTokenPath = "/run/secrets/s1_mgmt_token";
  };

  # Show the boot menu briefly (boot-splash.nix sets 0, which hides it).
  boot.loader.timeout = lib.mkForce 2;

  # Boot entry without SentinelOne. Pick it from the boot menu; do not switch
  # to it at runtime, since the agent refuses manual stop.
  specialisation.no-s1.configuration = {
    services.sentinelone.enable = lib.mkForce false;
  };

}
