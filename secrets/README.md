# Secrets (agenix)

Secrets live in this repo as **age-encrypted** `.age` files. They are safe to
commit and safe to publish: only the private SSH keys listed in
`secrets/secrets.nix` can decrypt them. The homeserver decrypts them at
activation with its **SSH host key**, into `/run/agenix/<name>` — a tmpfs, so
plaintext never lands on disk.

## How it fits together

There are two kinds of secret, wired in two different places:

| Kind | Declared where | Example |
|---|---|---|
| **Per-agent** | **Automatic** — derived from `services.hermes-agents.agents` in `modules/services/hermes/hermes.nix` | `hermes-karl`, `hermes-joni` |
| **Machine-level** | By hand in `secrets/secrets.nix` + a consumer | `tailscale-homeserver`, `restic-homeserver`, `google-client` |

Per-agent secrets need **no Nix wiring at all**. Adding an agent to
`agents` automatically declares `hermes-<name>`, owns it by that user at mode
`0400`, and points their `environmentFile` at `/run/agenix/hermes-<name>`.
The only manual steps are adding a recipient rule and creating the file.

This is switched on by `services.hermes-agents.secretsBackend = "agenix"`.
The default is still `"envFile"` (`/etc/hermes/<name>.env`), so the module
works unchanged on a host that hasn't migrated.

## Who can decrypt what

**You never declare keys twice.** `secrets/secrets.nix` derives every recipient
from the per-account files in `hermes/users/` (`karl.nix`, `joni.nix`, …) — the
`sshKeys` you already set per
agent. Adding an agent there automatically creates a rule for
`hermes-<name>.age` encrypted to that person plus the host.

| Secret | Recipients | Source |
|---|---|---|
| `hermes-karl.age` | karl + homeserver | derived from `agents.karl.sshKeys` |
| `hermes-joni.age` | joni + homeserver | derived from `agents.joni.sshKeys` |
| `tailscale-authkey.age` | admin + homeserver | declared in `secrets.nix` (belongs to no agent) |
| `google-client.age` | admin + homeserver | declared in `secrets.nix` — one app credential for the whole fleet, see below |
| `pihole-webpass.age` | admin + homeserver | declared in `secrets.nix` — Pi-hole web UI password, mounted at `/run/secrets/pihole-webpass` |

`secrets.nix` is not a NixOS module — the agenix CLI plain-`import`s it
(`RULES=./secrets.nix`). That is what lets it import the host profile with dummy
module arguments: Nix is lazy, so reading `sshKeys` never forces `pkgs.elan` or
anything else in that file.

Each agent's secret is encrypted to **that person and the host only**. Karl is
deliberately *not* a recipient of Joni's secret: as administrator he can always
read the decrypted file as root, but keeping him off the recipient list means
the stored ciphertext is not his to open and the separation is visible in the
repo.

An agent with an empty `sshKeys` list would produce a secret nobody could edit,
so `secrets.nix` turns that into an explicit error rather than a confusing
agenix failure.

**Trade-off:** if Joni loses his laptop key, his secret is unrecoverable — it
must be recreated and the upstream credentials rotated. That is the right
trade for individually rotatable API tokens.

## Editing without a Nix machine

`agenix` is a wrapper around [`age`](https://github.com/FiloSottile/age), and
the `.age` files are plain age files — so any machine with the `age` binary can
read and write them (`brew install age`, `winget install age`,
`apt install age`). Verified: a file created with plain `age` decrypts with
`agenix` and vice versa.

```bash
# read
age -d -i ~/.ssh/id_ed25519 secrets/hermes-karl.age

# edit, then re-encrypt to the SAME recipients
age -d -i ~/.ssh/id_ed25519 secrets/hermes-karl.age > /tmp/s.env
$EDITOR /tmp/s.env
age -R recipients.txt -o secrets/hermes-karl.age /tmp/s.env && shred -u /tmp/s.env
```

`recipients.txt` is one public key per line, and **must** match the rule for
that file — miss the host key and the server can no longer decrypt it. Generate
it from the single source of truth instead of by hand:

```bash
nix-instantiate --json --eval --strict \
  -E '(import ./secrets/secrets.nix)."hermes-karl.age".publicKeys' \
  | jq -r '.[]' > recipients.txt
```

Where Nix *is* available (including macOS/WSL), prefer `nix run` — it reads the
rules itself, so recipients are always correct:

```bash
nix run github:ryantm/agenix -- -e secrets/hermes-karl.age
```

Editing on the homeserver works too (`agenix` is on its PATH), but note the
admin account there is **`homeserver`**, not `karl` — `karl` is a login-locked
agent account with no sudo. It also means putting your private key on the box,
which defeats keeping it on your laptop; treat it as a fallback.

---

## Step-by-step: Karl adds/edits his own secrets

On your laptop (the machine holding the private half of `karli@Karls-Surface`):

```bash
git clone git@github.com:Interorm/NixOS.git
cd NixOS

# Opens $EDITOR on the decrypted content, re-encrypts on save.
agenix -e secrets/hermes-karl.age
```

The content is `KEY=value`, exactly like the old `.env`:

```
OPEN_AI_API=sk-...
TELEGRAM_BOT_TOKEN=123456:ABC...
GITHUB_TOKEN=ghp_...
GMAIL_ADDRESS=hermes.agent.karl@gmail.com
GMAIL_PASSWORD=****************
```

Then:

```bash
git add secrets/hermes-karl.age
git commit -m "Update karl's agent secrets"
git push
sudo nixos-rebuild switch --flake .#homeserver   # or push + rebuild on the box
```

`agenix` is also on the homeserver's PATH, so you can do the same over SSH.

### FinTS (online banking) credentials

The FinTS MCP server reads its **five** configuration values from this **same**
file — there is deliberately no separate banking secret, because
`hermes-karl.age` already is "the credentials Karl's agent may use", it is
already encrypted to Karl + the host only, and a second file would be a second
thing to rekey.

Two of the five — `FINTS_BLZ` and `FINTS_ENDPOINT` — are **not secret**; they
are published facts about the bank. They live here anyway, because this file is
the one place **both** consumers read: Hermes resolves `${VAR}` from it when it
spawns the MCP server, and `fints-enroll` sources it from a login shell. Stating
them in Nix instead put them in the server's environment only, so `fints-enroll`
— the single bootstrap step of the whole feature — died with `missing required
env var(s): FINTS_BLZ, FINTS_ENDPOINT` on an otherwise correct box. One
declaration means the server and the enrolment CLI can never disagree, and a
future account or bank change is one `agenix -e` away with no rebuild.

Add five lines to the file opened by the command above:

```
FINTS_BLZ=25650106
FINTS_ENDPOINT=https://banking-ni3.s-fints-pt-ni.de/fints30
FINTS_USER_ID=<Anmeldename>
FINTS_PIN=<online-banking PIN>
FINTS_PRODUCT_ID=<FinTS Produkt-ID>
```

| Variable | What it is | Watch out |
|---|---|---|
| `FINTS_BLZ` | Bankleitzahl of Sparkasse Nienburg | Not secret. `25650106` — the BLZ, **not** the BIC (`NOLADE21NIB`) and not the first eight digits of the IBAN's account part. |
| `FINTS_ENDPOINT` | The bank's FinTS 3.0 PIN/TAN URL | Not secret. Must be the `…/fints30` PIN/TAN endpoint, not the online-banking web login URL. |
| `FINTS_USER_ID` | The **Anmeldename** — the login name typed into the Sparkasse online-banking form | **Not** the account number, not the IBAN, not the Legitimations-ID. Using the account number is the single most common FinTS setup mistake and the bank's error message does not say so. |
| `FINTS_PIN` | The online-banking PIN | The digits typed in the login form, **not** a TAN. A TAN is single-use and comes from the S-pushTAN app. The server never retries a rejected PIN — repeats lock the online banking. |
| `FINTS_PRODUCT_ID` | FinTS Produkt-ID identifying the client software | python-fints ≥ 4 has **no default** and raises without one. Try a placeholder string first; if the bank rejects it, register a real one (free) at <https://www.hbci-zka.de/register/prod_register.htm>. Changing it later is a one-line `.env` edit, no code change. |

No value may contain a line break, and quote it if it contains shell
metacharacters — `fints-enroll` sources this file like any env file.

Leave a line out and you get a structured setup error naming exactly what is
missing, not a stack trace:

```
SETUP ERROR: missing required env var(s): FINTS_BLZ
  Set FINTS_BLZ in the agenix-encrypted ~/.hermes/.env (the nixos card owns that wiring).
```

Then, once, on the homeserver (this is the one interactive bootstrap; it is
**not** repeated after every rebuild):

```bash
sudo -iu karl fints-enroll        # approve the push notification in S-pushTAN
sudo -iu karl fints-enroll --status
```

That writes `~/.hermes/finance/fints_state.json` (0600), which is what lets
later syncs read TAN-free under the PSD2 exemption for about 180 days.
`fints_status` counts that window down locally and tells you when to re-run
it; nothing else about the setup changes.


### Google OAuth: the client secret is fleet-level, the token is not

Google access needs **two** credentials, and they have opposite properties. Getting
this distinction wrong is the whole reason this section exists.

| | **OAuth client secret** | **OAuth token** |
|---|---|---|
| What it is | identifies the *OAuth application* | identifies *one Google account's grant* |
| Scope | **one for the whole fleet** — byte-identical for every agent and every account | **one per account** |
| Contains | `client_id` + `client_secret` | `access_token` + **`refresh_token`** + a copy of the client id/secret |
| How sensitive | **weakly** secret. A desktop ("installed") client's secret is not a real secret — Google's own docs say so, and PKCE is what actually protects the flow | **genuinely dangerous.** The refresh token is live, long-lived access to that mailbox |
| Where it lives | `secrets/google-client.age` → `/run/agenix/google-<agent>`, tmpfs, `0400` | `~/.hermes/google/<account>/google_token.json`, `0600` |
| In the repo? | **yes**, as ciphertext | **never** |
| Reproducible? | **yes** — a rebuild from nothing restores it | **no** — only an interactive human consent mints one |
| Read by | the consent flow, at setup time only | every API call |

**State the asymmetry plainly: the *less* sensitive half is the reproducible one.**
The genuinely dangerous half can never be reproducible, because only a human
clicking through a consent screen can create it. That is not a gap in the
declarative story — it is a one-time bootstrap per account, and crucially **nothing
has to be re-run after a rebuild**. The token lives in the agent's home, outside
the store, and refreshes itself.

#### One ciphertext, fanned out per agent

`google-client.age` is a **machine-level** secret: recipients are the admin (who
replaces it when the Cloud Console credential rotates) and the host (which must
decrypt it at activation). It was previously `google-<agent>.age`, derived per
google-enabled agent — which was wrong on the facts, since the plaintext is one app
credential and not personal data.

`modules/services/hermes/hermes.nix` declares one `age.secrets` entry per
google-enabled agent, all pointing at that same `file`:

```
secrets/google-client.age ──┬──► /run/agenix/google-karl   owner karl 0400
                            ├──► /run/agenix/google-nana   owner nana 0400
                            └──► …
```

Several `age.secrets` entries may legitimately share one `file`; agenix decrypts it
once per entry. So **per-agent `0400` isolation of the decrypted copy is unchanged**
— no agent can read another's — while the repo holds a single file with a single
rule. Enabling Google for a new agent needs **no new `.age` file and no new rule**.

A shared Unix group on one decrypted file was considered and rejected: it would
widen who can read the plaintext and add a group to the system's vocabulary, for no
gain over a decrypt that costs nothing.

#### Creating or rotating it

The plaintext is the JSON downloaded from the Google Cloud Console (APIs & Services
→ Credentials → the **Desktop app** OAuth client → *Download JSON*), pasted
verbatim:

```bash
agenix -e secrets/google-client.age
```

```json
{"installed":{"client_id":"…apps.googleusercontent.com",
 "project_id":"…","auth_uri":"https://accounts.google.com/o/oauth2/auth",
 "token_uri":"https://oauth2.googleapis.com/token",
 "client_secret":"…","redirect_uris":["http://localhost"]}}
```

It must be the **`installed`** (Desktop app) client type. A "Web application"
client refuses the `http://localhost:1` redirect the consent flow uses, and the
error at the token endpoint does not say so.

Rotating it does **not** invalidate existing tokens: each token embeds its own copy
of the client id/secret, and `google_api.py` never re-reads the client secret at
runtime.

#### The tokens

One interactive consent per declared account, run as the agent on the box:

```bash
sudo -iu karl hermes-google-status            # see every account and its state
sudo -iu karl hermes-google-auth <account>    # prints the consent URL
# open it, sign in as the address it names, grant the listed scopes.
# the browser ends on http://localhost:1 and FAILS TO LOAD -- that is expected.
sudo -iu karl hermes-google-auth <account> '<paste the whole failed URL>'
```

The token is written `0600` and the command reports **granted vs declared**, so a
partial consent (a scope unticked) is loud rather than silent. Nothing about this is
repeated after a `nixos-rebuild`.

Two operational caveats `hermes-google-status` will tell you about:

- **`publishing = testing`** → Google issues refresh tokens that expire after about
  **7 days** for users external to the OAuth app's own project. The agent's own
  mailbox survives; a human's personal Gmail does not. Expect a weekly re-consent
  until the app is verified for Production.
- **Declared ≠ granted.** Google enforces the scopes in the **token**, so shrinking
  `capabilities` in Nix does **not** shrink a token that already exists. Re-run the
  consent, or revoke the grant at <https://myaccount.google.com/permissions>.

See `docs/adr/0001-google-per-account-capabilities.md` for the model and
`hermes/google/capabilities.nix` for what each capability grants.

## Step-by-step: Joni adds/edits his own secrets

Joni never needs Karl, and Karl never sees the values.

**One-time:** confirm his key is in `secrets/secrets.nix` (it is —
`jonbrod@laptop`) and that he has the matching private key at
`~/.ssh/id_ed25519`.

```bash
# 1. get the repo
git clone git@github.com:Interorm/NixOS.git && cd NixOS

# 2. install the CLI ad-hoc (no system change needed)
nix run github:ryantm/agenix -- -e secrets/hermes-joni.age
#    ...or just `agenix -e secrets/hermes-joni.age` when on the homeserver

# 3. $EDITOR opens the decrypted file. Add KEY=value lines. Save & quit.

# 4. commit the CIPHERTEXT and open a PR
git checkout -b joni-secrets
git add secrets/hermes-joni.age
git commit -m "Update joni's agent secrets"
git push -u origin joni-secrets
```

Karl merges the PR **without being able to read it** — the diff is ciphertext.
On the next `nixos-rebuild switch`, Joni's agent picks up the new values.

If Joni is added to `agents` for the first time, one extra step comes first:
add the rule to `secrets/secrets.nix`
(`"hermes-joni.age".publicKeys = [ joni homeserver ];`) — that part is a normal
reviewable code change, and it contains no secret material.

## Step-by-step: a machine-level secret (e.g. Tailscale)

```bash
# 1. rule (already present for tailscale-authkey)
#    "tailscale-authkey.age".publicKeys = [ karl homeserver ];

# 2. create it -- paste the auth key, save, quit
agenix -e secrets/tailscale-authkey.age

# 3. uncomment the age.secrets block in
#    modules/services/secrets/default.nix, and the service that consumes it:
#      services.tailscale.authKeyFile =
#          config.age.secrets.tailscale-authkey.path;

# 4. commit + rebuild
```

Always consume a secret by **`.path`**, never by value — interpolating the
contents into a Nix string would copy it into the world-readable `/nix/store`.

---

## Migrating off `/etc/hermes/<agent>.env`

Nothing breaks when this lands: `secretsBackend` flips the default, but the
agent only reads the new path once the `.age` file exists. Do it one agent at
a time:

```bash
# 1. copy the existing plaintext in
sudo cat /etc/hermes/karl.env        # the values to carry over
agenix -e secrets/hermes-karl.age    # paste them, save

# 2. rebuild
sudo nixos-rebuild switch --flake .#homeserver

# 3. VERIFY before deleting anything
systemctl --user -M karl@ status hermes-agent
sudo ls -l /run/agenix/              # hermes-karl, owned by karl, 0400

# 4. only now remove the old file
sudo rm /etc/hermes/karl.env
```

A missing env file is a silent auth failure, not a loud one — verify the
gateway is actually up before deleting.

## Rotating and recovery

- **Change who can read a secret**: edit `secrets/secrets.nix`, then
  `agenix -r` (rekey). Needs a private key that can already decrypt it.
- **Host key regenerated** (reinstall, new disk): every secret must be rekeyed
  or activation fails to decrypt. The user key on each secret is what makes
  this recoverable.
- **All private keys for a secret lost**: unrecoverable by design. Rotate the
  underlying credential upstream and create a fresh secret.

## Threat model

- `.age` files are safe in a public repo, but that is still *harvest now,
  decrypt later* exposure. Prefer credentials you can rotate.
- agenix has not had a formal security audit (upstream says so plainly).
- `/run/agenix` is tmpfs — plaintext is gone on reboot and never hits disk.
- Root on the homeserver can read every decrypted secret. The per-user
  recipient split protects the *ciphertext at rest*, not against root.
