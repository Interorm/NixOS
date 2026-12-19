{
    config,
    lib,
    ...
}: let
    cfg = config.services.pi-hole;

    # FTL environment variables override pihole.toml (see
    # https://docs.pi-hole.net/docker/configuration/), which keeps the
    # Nix options the single source of truth for these settings; anything
    # not listed here stays editable in the web UI (stored in pihole.toml
    # on the data volume).
    containerEnv = {
        # Derive from the host clock instead of a second timezone option.
        TZ = config.time.timeZone;

        # The container sits behind Docker's bridge network; Pi-hole's default
        # listening mode "LOCAL" only answers on the container's own addresses
        # and never receives the published LAN queries.
        FTLCONF_dns_listeningMode = "ALL";

        # Semicolon-delimited array syntax required by FTL.
        FTLCONF_dns_upstreams = lib.concatStringsSep ";" cfg.upstreamDns;
    } // lib.optionalAttrs (cfg.revServers != []) {
        # Conditional forwarding: "true,<CIDR>,<target>,<domain>".
        # Only PTR lookups for the subnet and the local domain reach the
        # router, so client hostnames appear instead of IPs in the dashboard.
        FTLCONF_dns_revServers = lib.concatStringsSep ";" (
            map (r: "true,${r.subnet},${r.router},${r.domain}") cfg.revServers
        );
    } // lib.optionalAttrs (cfg.passwordFile != null) {
        # The image reads /run/secrets/$WEBPASSWORD_FILE itself and exports
        # FTLCONF_webserver_api_password, so the password never lands in the
        # container environment or /nix/store.
        WEBPASSWORD_FILE = "pihole-webpass";
    };

    passwordMount = lib.optional (cfg.passwordFile != null)
        "${cfg.passwordFile}:/run/secrets/pihole-webpass:ro";

in {
    options.services.pi-hole = {
        enable = lib.mkEnableOption "Pi-hole DNS sinkhole as an OCI container";

        version = lib.mkOption {
            type = lib.types.str;
            default = "2026.11.0";
            description = ''
                Date-based docker image tag (pihole/pihole).  Pinned so an
                upgrade is a deliberate commit, not whatever :latest is at
                the next restart.
            '';
        };

        dataDir = lib.mkOption {
            type = lib.types.str;
            default = "/var/lib/pi-hole";
            description = ''
                Host directory bind-mounted at /etc/pihole: gravity database,
                query log, pihole.toml and TLS material.
            '';
        };

        dnsPort = lib.mkOption {
            type = lib.types.port;
            default = 53;
            description = ''
                Host TCP/UDP port mapped to Pi-hole's DNS server.  Keep 53:
                FRITZ!Box's "local DNS server" field only takes an address
                and assumes port 53.
            '';
        };

        webPort = lib.mkOption {
            type = lib.types.port;
            default = 8081;
            description = ''
                Host port mapped to the Pi-hole web interface (container
                port 80).  8080 is already taken by model-gateway.
            '';
        };

        upstreamDns = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ "9.9.9.9" "149.112.112.112" ];
            description = ''
                Upstream resolvers Pi-hole forwards non-blocked queries to.
                Do NOT put the FRITZ!Box here if the FRITZ!Box also forwards
                its queries to Pi-hole (DNS loop).
            '';
        };

        revServers = lib.mkOption {
            type = lib.types.listOf (lib.types.submodule {
                options = {
                    subnet = lib.mkOption {
                        type = lib.types.str;
                        example = "192.168.42.0/24";
                        description = "Local network in CIDR notation.";
                    };
                    router = lib.mkOption {
                        type = lib.types.str;
                        example = "192.168.42.1";
                        description = "DNS server that knows the local hostnames (the FRITZ!Box).";
                    };
                    domain = lib.mkOption {
                        type = lib.types.str;
                        default = "fritz.box";
                        description = "Local domain forwarded to the router; FRITZ!Box uses fritz.box.";
                    };
                };
            });
            default = [];
            description = ''
                Conditional forwarding entries (Pi-hole "revServers").
                Empty list disables conditional forwarding.
            '';
        };

        passwordFile = lib.mkOption {
            type = lib.types.nullOr lib.types.path;
            default = null;
            example = lib.literalExpression ''config.age.secrets."pihole-webpass".path'';
            description = ''
                File containing the web UI admin password, mounted read-only
                at /run/secrets/pihole-webpass in the container.  Consumed by
                path, never read into a Nix string.  When null, the container
                generates a random password on first start and prints it to
                the journal.
            '';
        };
    };

    config = lib.mkIf cfg.enable {
        systemd.tmpfiles.rules = [
            # The container entrypoint runs as root and chowns /etc/pihole to
            # the in-container pihole user on every start, so root:root is fine.
            "d ${cfg.dataDir} 0755 root root - -"
        ];

        virtualisation.oci-containers.containers.pi-hole = {
            image = "docker.io/pihole/pihole:${cfg.version}";

            ports = [
                "${toString cfg.dnsPort}:53/tcp"
                "${toString cfg.dnsPort}:53/udp"
                "${toString cfg.webPort}:80/tcp"
            ];

            environment = containerEnv;

            volumes = [ "${cfg.dataDir}:/etc/pihole" ] ++ passwordMount;

            # No --cap-add=NET_ADMIN: only Pi-hole's DHCP server needs it,
            # and the FRITZ!Box stays the DHCP server in this setup.
        };

        networking.firewall = {
            allowedTCPPorts = [ cfg.dnsPort cfg.webPort ];
            allowedUDPPorts = [ cfg.dnsPort ];
        };
    };
}
