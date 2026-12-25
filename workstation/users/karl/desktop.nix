{
    pkgs,
    ...
}: {
    home.packages = with pkgs; [ kdePackages.kate obsidian ];
}