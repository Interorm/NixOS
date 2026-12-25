let
  usersDir = ../homeserver/hermes/users;
  userFiles = builtins.filter
    (n: builtins.match ".*\\.nix" n != null)
    (builtins.attrNames (builtins.readDir usersDir));

  dummyArgs = { pkgs = null; config = null; lib = null; };

  agents = builtins.foldl'
    (acc: f: acc // (import (usersDir + "/${f}") dummyArgs).services.hermes-agents.agents)
    { } userFiles;


  homeserver = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHqEd/Iew4ztsH+j5G1gsL9332sccR/5Aiq8Wl3AUpt9 root@nixos";
  workstation = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGklMfPSM6jJ7F6dyyG5Au7tBliFX0EkHfVMWPA461Fz root@nixos";
  wsl = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMH2S3ZA0agXgsNM8RWJ1JvJrfe2Bq00Zc2mQwmjhAjX karli@Karls-Surface";
  admin = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMH2S3ZA0agXgsNM8RWJ1JvJrfe2Bq00Zc2mQwmjhAjX karli@Karls-Surface";


  agentRules = builtins.mapAttrs (name: agent:
    if agent.sshKeys != [ ] then
      { publicKeys = agent.sshKeys ++ [ homeserver ]; }
    else
      { publicKeys = [ admin homeserver ]; }
  ) agents;

  hermesSecrets = builtins.listToAttrs (map (name: {
    name = "hermes-${name}.age";
    value = agentRules.${name};
  }) (builtins.attrNames agentRules));


  secrets = {
    "tailscale.age".publicKeys = [ admin homeserver workstation ];
    "restic-homeserver.age".publicKeys = [ admin homeserver ];
    "google-client.age".publicKeys = [ admin homeserver ];
    "pihole-webpass.age".publicKeys = [ admin homeserver ];
    "hf-token.age".publicKeys = [ admin homeserver workstation wsl ];
    # Pinned Syncthing identities (see services/obsidian-notes and
    # services/hermes obsidian.sync). Encrypted to the host that runs them --
    # `admin` is omitted because age rejects the karli@Karls-Surface key as an
    # invalid Ed25519 point; re-add it here once that key string is corrected.
    "syncthing-notes-key.age".publicKeys = [ homeserver ];
    "syncthing-karl-key.age".publicKeys = [ homeserver ];
    "syncthing-workstation-key.age".publicKeys = [ workstation ];
  };
in
hermesSecrets // secrets
