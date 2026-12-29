{
    pkgs, config, lib, inputs,
    ...
}: {
    nix.settings.experimental-features = [ "nix-command" "flakes" ];

    wsl = {
        enable = true;
        defaultUser = "nixos";
    };
    programs.nix-ld.enable = true;

    hardware.nvidia-container-toolkit.enable = lib.mkForce false;


    imports = [
        ../modules/development
        ../modules/development/claude-code.nix
        ../modules/development/latex.nix

        ./wsl-ssh
    ];

    environment.systemPackages = [ inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default ];
    age.identityPaths = [ "/mnt/c/Users/karli/.ssh/id_ed25519" ];

    programs.git = {
        enable = true;
        lfs.enable = true;

        config = {
            user.name = "Karl-Henrik Lohmann";
            user.email = "karlhenrik.lohmann@stud.uni-goettingen.de";
            core.sshCommand = "/mnt/c/Windows/System32/OpenSSH/ssh.exe";
        };
    };

    wsl.ssh-agent.enable = true;


    system.stateVersion = "26.05";
    home-manager.users.nixos.home.stateVersion = "26.05";
}