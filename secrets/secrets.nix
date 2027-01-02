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
  workstation = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA+jEhNBi22xyaUld2o0vSnmsJHYw99DYR4Pld58ErJT root@workstation";
  wsl = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMH2S3ZA0agXgsNM8RWJ1JvJrfe2Bq00Zc2mQwmjhAjX karli@Karls-Surface";
  admin = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMH2S3ZA0agXgsNM8RWJ1JvJrfe2Bq00Zc2mQwmjhAjX karli@Karls-Surface";


  agentRules = builtins.mapAttrs (name: agent:
    if agent.sshKeys != [ ] then
      { publicKeys = agent.sshKeys ++ [ homeserver admin ]; }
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
  };
in
hermesSecrets // secrets
