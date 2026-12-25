{
    config,
    lib,
    pkgs,
    ...
}: let
    vaultRoot = "${config.home.homeDirectory}/vaults";

    # The homeserver runs two independent Syncthing identities; each folder
    # syncs with its own one:
    #   homeserver-notes  -> services/obsidian-notes   (personal vault, port 22000)
    #   homeserver-hermes -> hermes obsidian.sync      (assistant vault, port 22001)
    # Both homeserver identities are pinned in the repo (cert + agenix key), so
    # these IDs are stable constants -- no GUI pairing needed for this host.
    homeserverNotesId = "53ERRTR-HSA5IAP-NKEF2IF-MIU5KTV-OY52NH3-GCEYUZJ-IYIXI72-Z3CNDQ2";
    homeserverHermesId = "ZUNSMJO-76EHA6W-7TRD46M-VI7FJMJ-J4X5FIR-CUOMBH5-IJONPZQ-SOUXNA7";

    # Root certificate of this host's pinned identity (public -- the device ID
    # KX4TJC4-EPAOWZQ-3XTXZDP-QEYJFGX-QRQQ662-Y4NPH4H-SAPS2KS-EQYL6AJ derives
    # from it). Private key: secrets/syncthing-workstation-key.age.
    certPem = ''
        -----BEGIN CERTIFICATE-----
        MIIBoDCCAVKgAwIBAgIJAMn+5pzoOJghMAUGAytlcDBKMRIwEAYDVQQKEwlTeW5j
        dGhpbmcxIDAeBgNVBAsTF0F1dG9tYXRpY2FsbHkgR2VuZXJhdGVkMRIwEAYDVQQD
        EwlzeW5jdGhpbmcwHhcNMjYxMjI1MDAwMDAwWhcNNDYxMjIwMDAwMDAwWjBKMRIw
        EAYDVQQKEwlTeW5jdGhpbmcxIDAeBgNVBAsTF0F1dG9tYXRpY2FsbHkgR2VuZXJh
        dGVkMRIwEAYDVQQDEwlzeW5jdGhpbmcwKjAFBgMrZXADIQBjt5TxI9BK2m7OuAQq
        GbWDd94Xm/N2XHbC4MXFTBy7ZKNVMFMwDgYDVR0PAQH/BAQDAgWgMB0GA1UdJQQW
        MBQGCCsGAQUFBwMBBggrBgEFBQcDAjAMBgNVHRMBAf8EAjAAMBQGA1UdEQQNMAuC
        CXN5bmN0aGluZzAFBgMrZXADQQDFRUL5LUTqfY0WGKv4pAVcgOeI/PITwHj3jhIP
        +cnucxLp5HAdqywhaNUpuTSXsSg1GTrzAp8Ry004a8qpEToC
        -----END CERTIFICATE-----
    '';
in {
    services.syncthing = {
        enable = true;
        guiAddress = "127.0.0.1:8384";
        cert = toString (pkgs.writeText "syncthing-karls-pc-cert.pem" certPem);
        key = "/run/agenix/syncthing-workstation-key";
        overrideDevices = false;
        overrideFolders = true;
        settings = {
            options = {
                globalAnnounceEnabled = false;
                localAnnounceEnabled = false;
                relaysEnabled = false;
                natEnabled = false;
                urAccepted = -1;
            };
            devices = {
                homeserver-notes = {
                    id = homeserverNotesId;
                    addresses = [ "tcp://100.85.69.106:22000" ];
                };
                homeserver-hermes = {
                    id = homeserverHermesId;
                    addresses = [ "tcp://100.85.69.106:22001" ];
                };
            };
            folders = {
                notes = {
                    id = "notes";
                    label = "Notes";
                    path = "${vaultRoot}/notes";
                    type = "sendreceive";
                    versioning = {
                        type = "staggered";
                        params.maxAge = "90";
                    };
                    ignorePatterns = [
                        ".obsidian/workspace.json"
                        ".obsidian/workspace-mobile.json"
                        ".trash/"
                    ];
                    devices = [ "homeserver-notes" ];
                };
                hermes-karl = {
                    id = "hermes-karl";
                    label = "Hermes Memory (karl)";
                    path = "${vaultRoot}/hermes-memory";
                    type = "sendreceive";
                    versioning = {
                        type = "staggered";
                        params.maxAge = "90";
                    };
                    ignorePatterns = [ ".obsidian/" ];
                    devices = [ "homeserver-hermes" ];
                };
            };
        };
    };
}
