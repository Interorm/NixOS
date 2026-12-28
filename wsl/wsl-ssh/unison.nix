{ pkgs, ... }:
let
    unison-windows-ssh = pkgs.symlinkJoin {
        name = "unison-windows-ssh";
        paths = [ pkgs.unison ];
        nativeBuildInputs = [ pkgs.makeWrapper ];

        postBuild = ''
            wrapProgram $out/bin/unison \
                --add-flags "-sshcmd /mnt/c/Windows/System32/OpenSSH/ssh.exe"
        '';
    };
in {
    environment.systemPackages = [ unison-windows-ssh ];
}
