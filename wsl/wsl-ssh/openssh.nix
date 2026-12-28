{ pkgs, ... }:
let
    windows-ssh = pkgs.symlinkJoin {
        name = "windows-ssh";
        paths = [ pkgs.openssh ];

        postBuild = ''
            rm -f $out/bin/ssh $out/bin/ssh-add
            ln -s /mnt/c/Windows/System32/OpenSSH/ssh.exe $out/bin/ssh
            ln -s /mnt/c/Windows/System32/OpenSSH/ssh-add.exe $out/bin/ssh-add
        '';
    };
in {
    programs.ssh.package = windows-ssh;

    programs.git.config = {
        user.name = "Karl-Henrik Lohmann";
        user.email = "karlhenrik.lohmann@stud.uni-goettingen.de";
        core.sshCommand = "/mnt/c/Windows/System32/OpenSSH/ssh.exe";
    };
}