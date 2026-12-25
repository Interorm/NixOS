{
    config,
    lib,
    pkgs,
    ...
}: let
    cfg = config.services.obsidian-notes;

    # Pinned Syncthing identity of this instance: cert here (public -- the device
    # ID is derived from it), private key in agenix. That makes the device ID a
    # repo constant, so clients can be declared against it without any GUI
    # pairing: 53ERRTR-HSA5IAP-NKEF2IF-MIU5KTV-OY52NH3-GCEYUZJ-IYIXI72-Z3CNDQ2
    # Cert and key belong together; regenerating one changes the device ID.
    certPem = ''
        -----BEGIN CERTIFICATE-----
        MIIBoDCCAVKgAwIBAgIJAMrJ2vQkB2hUMAUGAytlcDBKMRIwEAYDVQQKEwlTeW5j
        dGhpbmcxIDAeBgNVBAsTF0F1dG9tYXRpY2FsbHkgR2VuZXJhdGVkMRIwEAYDVQQD
        EwlzeW5jdGhpbmcwHhcNMjYxMjI1MDAwMDAwWhcNNDYxMjIwMDAwMDAwWjBKMRIw
        EAYDVQQKEwlTeW5jdGhpbmcxIDAeBgNVBAsTF0F1dG9tYXRpY2FsbHkgR2VuZXJh
        dGVkMRIwEAYDVQQDEwlzeW5jdGhpbmcwKjAFBgMrZXADIQARQCkKzmUChpEVkh61
        8ew26+TwuZtf8V7bDT4O1uoZo6NVMFMwDgYDVR0PAQH/BAQDAgWgMB0GA1UdJQQW
        MBQGCCsGAQUFBwMBBggrBgEFBQcDAjAMBgNVHRMBAf8EAjAAMBQGA1UdEQQNMAuC
        CXN5bmN0aGluZzAFBgMrZXADQQByrYFe8sNOd+jZVFVfFL5PfvJxEGxRu9Le6Oik
        e3m12HK1/0cXkSzssWTzjLYKXqdJCPuktrOdHUmRTwdnMsgI
        -----END CERTIFICATE-----
    '';
in {
    options.services.obsidian-notes = {
        enable = lib.mkEnableOption "Karl's personal Obsidian vault, synced by a dedicated Syncthing instance";

        path = lib.mkOption {
            type = lib.types.str;
            default = "/mnt/obsidian";
            description = ''
                Vault directory on the homeserver. Deliberately outside /home and
                owned by the service user: this vault is Karl's own note-taking
                service and has nothing to do with any Hermes agent.
            '';
        };

        user = lib.mkOption {
            type = lib.types.str;
            default = "obsidian";
            description = ''
                System user owning the vault and running Syncthing. Also the group
                a future reader (e.g. the Hermes agent acting as a visitor) is
                added to -- see `readers`.
            '';
        };

        dataDir = lib.mkOption {
            type = lib.types.path;
            default = "/var/lib/obsidian-notes";
            description = "Syncthing home/config/database directory for this instance.";
        };

        port = {
            gui = lib.mkOption {
                type = lib.types.port;
                default = 8384;
                description = ''
                    Syncthing web UI port, bound to loopback only. Pair devices through
                    an SSH tunnel: `ssh -L 8384:localhost:8384 homeserver@100.85.69.106`.
                '';
            };

            sync = lib.mkOption {
                type = lib.types.port;
                default = 22000;
                description = "Syncthing TCP sync port. Only reachable through tailscale0 (firewall) or loopback.";
            };
        };

        devices = lib.mkOption {
            type = lib.types.attrsOf lib.types.attrs;
            default = { };
            example = {
                karls-surface = {
                    id = "XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX";
                    addresses = [ "tcp://100.74.176.107:22000" ];
                };
            };
            description = ''
                Peers the notes folder is shared with, keyed by a readable name.
                Declared devices are re-posted to Syncthing on every activation;
                a device additionally paired through the loopback GUI (phone,
                tablet) is not deleted, so adding its ID here later just makes it
                declarative.
            '';
        };

        readers = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = ''
                Extra login users granted READ-ONLY access to the vault by adding
                them to the `obsidian` group. Files are created 0640 (UMask 0027)
                and the vault directory is 0750, so the grant cannot write.
                Reserved for the agent as a visitor -- not enabled by default.
            '';
        };
    };

    config = lib.mkIf cfg.enable {
        users.groups.${cfg.user} = {};

        users.users =
            {
                ${cfg.user} = {
                    isSystemUser = true;
                    group = cfg.user;
                    home = cfg.dataDir;
                    description = "Obsidian notes vault (Syncthing sync only, no login)";
                };
            }
            // lib.genAttrs cfg.readers (_: {
                extraGroups = [ cfg.user ];
            });

        systemd.tmpfiles.rules = [
            "d ${cfg.path} 0750 ${cfg.user} ${cfg.user} - -"
            "d ${cfg.dataDir} 0700 ${cfg.user} ${cfg.user} - -"
        ];

        age.secrets."syncthing-notes-key" = {
            file = ../../secrets/syncthing-notes-key.age;
            owner = cfg.user;
            group = cfg.user;
            mode = "0400";
        };

        services.syncthing = {
            enable = true;
            user = cfg.user;
            group = cfg.user;
            dataDir = cfg.dataDir;
            guiAddress = "127.0.0.1:${toString cfg.port.gui}";
            cert = toString (pkgs.writeText "syncthing-notes-cert.pem" certPem);
            key = config.age.secrets."syncthing-notes-key".path;

            # Declared devices are (re)posted on every activation, but NOT
            # overridden: a device paired through the loopback GUI (phone, tablet)
            # survives the next rebuild instead of silently vanishing. Record its
            # ID in `devices` below to make it declarative.
            overrideDevices = false;
            overrideFolders = true;

            settings = {
                # Tailscale only. No global discovery, no relays, no LAN announce,
                # no NAT traversal, no usage reporting: the daemon never needs to
                # talk to anything outside the tailnet. Peers are dialled by the
                # tailnet addresses declared in `devices`.
                options = {
                    listenAddresses = [ "tcp://0.0.0.0:${toString cfg.port.sync}" ];
                    globalAnnounceEnabled = false;
                    localAnnounceEnabled = false;
                    relaysEnabled = false;
                    natEnabled = false;
                    urAccepted = -1;
                };

                inherit (cfg) devices;

                folders.notes = {
                    id = "notes";
                    label = "Notes";
                    path = cfg.path;
                    type = "sendreceive";
                    # Keep overwritten/deleted notes on the homeserver for 90 days
                    # (.stversions) -- the notes vault has no other history.
                    versioning = {
                        type = "staggered";
                        params.maxAge = "90";
                    };
                    # Obsidian UI state is per-device; the trash is local.
                    ignorePatterns = [
                        ".obsidian/workspace.json"
                        ".obsidian/workspace-mobile.json"
                        ".trash/"
                    ];
                    devices = lib.attrNames cfg.devices;
                };
            };
        };

        # Files land as 0640 -- group-readable for a future `readers` grant, never
        # world-readable.
        systemd.services.syncthing.serviceConfig.UMask = "0027";
    };
}
