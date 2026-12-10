{ pkgs, ... }: {
    environment.systemPackages = with pkgs; [
        texliveFull   
        ltex-ls-plus  
    ];
}