# obsidian-notes — Karl's personal Obsidian vault

A standalone sync service for the personal note-taking vault at `/mnt/obsidian`.
It has **nothing to do with Hermes**: the vault is owned by the dedicated system
user `obsidian`, lives outside `/home`, and is served by its own Syncthing
instance. The assistant is at most a future *visitor* (see `readers`).

The assistant's own memory vault (`/home/karl/.hermes-obsidian`) is a separate
project: it is mirrored by a per-agent Syncthing user service and declared in
`services/hermes/engine/hermes.nix` (`obsidian.sync`) together with
`homeserver/hermes/users/karl.nix`.

## Moving parts

| Thing | Value |
|---|---|
| Vault path | `/mnt/obsidian` (0750, owned by `obsidian:obsidian`) |
| Service user | `obsidian` (system user, no login) |
| Syncthing data | `/var/lib/obsidian-notes` (0700) |
| Sync port | `22000/tcp` (`listenAddresses = tcp://0.0.0.0:22000`) |
| Web UI | `127.0.0.1:8384` — loopback only, reach it via SSH tunnel |
| Folder id / label | `notes` / `Notes` |
| Pinned device ID | `53ERRTR-HSA5IAP-NKEF2IF-MIU5KTV-OY52NH3-GCEYUZJ-IYIXI72-Z3CNDQ2` |
| Private key | `secrets/syncthing-notes-key.age` → `/run/agenix/syncthing-notes-key` |
| History | Syncthing staggered versioning, 90 days (`.stversions/` in the vault) |
| Backup | restic job `obsidian-notes` (services/backup.nix) |

Nothing touches the internet: global discovery, local announce, relays, NAT
traversal and usage reporting are all off. Peers are dialled by their tailnet
address; `22000/tcp` is only reachable through `tailscale0` (firewall), like
every other service on the host.

## Device identity is pinned, not generated

The Syncthing certificate (`certPem` in `notes.nix`, public) and the matching
private key (agenix secret) are fixed in the repo. That makes the device ID a
constant, so a client's config can name the homeserver before it has ever seen
it — no "copy the ID from the other GUI" step for NixOS hosts.

A client is paired in one of two ways:

1. **Declarative (NixOS hosts).** The peer's device ID goes into
   `services.obsidian-notes.devices` here and into the client's own config
   (see `workstation/users/karl/syncthing.nix`).
2. **GUI (phone, Windows tablet).**
   - On the device: install Syncthing (Android: Syncthing-Fork), open the web
     UI, copy its *device ID*.
   - On the homeserver, tunnel to the loopback UI:
     `ssh -L 8384:localhost:8384 homeserver@100.85.69.106`
     then open <http://localhost:8384> → *Add Remote Device*: paste the ID,
     advanced → addresses `dynamic` is fine (the phone dials out), accept the
     folder share for `Notes`.
   - On the device, accept the incoming share of folder `Notes` and point it
     at an empty local directory.
   - Record the phone's ID in `devices` (homeserver/default.nix) so it becomes
     declarative. `overrideDevices` is off, so nothing disappears in the
     meantime.

On the device the vault is then opened in Obsidian via *Open folder as vault*.
`.obsidian/workspace*.json` and `.trash/` are ignored, so per-device UI state
and the local trash never sync.

## The assistant as a visitor (not an owner)

Reading the notes later is a group membership, not a second owner:

```nix
services.obsidian-notes.readers = [ "karl" ];  # hermes agent user
```

Files are created 0640 and the vault directory is 0750 (`UMask=0027` on the
service), so the added user can read every note and write none. Nothing is
enabled by default.

## Operations

- Status/UI: `ssh -L 8384:localhost:8384 homeserver@100.85.69.106` →
  <http://localhost:8384>.
- Health: `systemctl status syncthing` and `journalctl -u syncthing-init -n 30`
  (the init unit posts the declared config via the REST API on every switch).
- The vault is plain files: `ls /mnt/obsidian` as `homeserver` (sudo) works.
