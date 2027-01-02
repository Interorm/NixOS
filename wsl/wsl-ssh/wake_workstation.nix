{ pkgs, ... }:
let
    workstation_mac = "60:CF:84:83:C9:43";
in {
    environment.systemPackages = [
        (pkgs.writeShellScriptBin "wake_workstation" ''
            set -euo pipefail
            ssh homeserver "wakeonlan ${workstation_mac}"
        '')
    ];
}