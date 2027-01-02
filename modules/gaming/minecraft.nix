{ pkgs, ... }:

{
  # Minecraft client for the workstation: Prism Launcher.
  #
  # Prism is a multi-instance launcher: every instance is a self-contained
  # Minecraft installation (its own version, mods, resource packs), and
  # Modrinth/CurseForge modpacks are installed inside the launcher at
  # runtime. Nothing per-version or per-modpack needs to be declared here —
  # nix only provides the launcher itself, all game content lives in the
  # per-instance directories under ~/.local/share/PrismLauncher.
  environment.systemPackages = with pkgs; [
    prismlauncher
  ];
}