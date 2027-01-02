# Coding agents and untrusted code

## Untrusted repositories on macOS

Use [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/usage/) for a
networked development microVM per project. Tested with `docker/tap/sbx` 0.56.0
on Apple Silicon. On a new Mac, follow the [Docker install and sign-in steps](https://docs.docker.com/ai/sandboxes/install/)
including Homebrew tap trust. chezmoi installs the commands in `~/.local/bin`.

```sh
git secure-clone https://github.com/octocat/Hello-World.git demo
secure-audit demo         # report on install hooks, hidden code and dependencies
make secure-nix NAME=demo # optional: slim Nix profile and dotfiles, about a minute
secure-shell demo git status
secure-shell demo         # interactive Bash in /home/agent/workspace/repo
secure-codex demo         # interactive Codex in the same checkout
secure-stop demo          # keeps the checkout and guest home for the next session
```

Omit `demo` to derive the name from the repository, replacing dots and
underscores with hyphens. Use a distinct name for each clone. The sandbox
is called `secure-demo` in `sbx ls`. Inspect it with `sbx inspect secure-demo`
and check egress rules with `sbx policy ls secure-demo --wide`. A failed clone
can leave a sandbox behind. Removing it with `sbx rm secure-demo` permanently
deletes guest files, including unpushed changes.

`make secure-nix` copies the tracked dotfiles into the guest and activates the
`slim` profile there; use `secure-shell demo zsh` afterwards. Private data is
not copied. That sandbox keeps access to the Nix cache and installer.

`secure-audit` reads the checkout and executes nothing from it. It lists code
that runs on install or when an editor opens the folder, off-screen and
obfuscated code, dynamic execution, compiled files, unusual dependency sources,
and known malicious or vulnerable dependencies. A clean report does not prove
that a repository is safe: open and run it only in the sandbox.

The sandbox suits unknown repositories. Do not run known malware in it: use a
separate disposable server without Tailscale, credentials or access to your network.

The wrapper creates a Docker Codex kit with 2 CPUs and 4 GiB, without a host
workspace, shared skills or MCP servers. Git clones over HTTPS in the guest
without credential helpers, redirects or recursive submodules. It never
runs the repository's Dev Container configuration. The wrapper clears the
host environment except for HOME, USER, PATH and TERM, checks mounts and
SSH forwarding, and rejects other services' credentials in the global and
project scopes. Use the wrappers on resume too. A direct sbx session can
forward your SSH agent.

This is a **networked** environment. The existing sbx policy applies.
Guest code can make allowed requests, use authorized services, and interact
with enabled host integrations such as the browser and clipboard. Review
project instructions before trusting them. Avoid entering secrets in the guest.

For [Codex authentication](https://docs.docker.com/ai/sandboxes/agents/codex/),
prefer `sbx secret set openai --sandbox secure-demo` on the Mac after creation
for a project-specific API key. The ChatGPT alternative
`sbx secret set openai --oauth` is global. Use it before creating sandboxes
only if you want to share that authorization. The wrapper uses
`workspace-write` with `on-request` approvals and skips the host Codex
configuration, including `~/.codex/.env` and `auth.json`.

The tested kit has Python and a private Docker Engine. For Node.js, run
this **inside** `secure-shell demo`. The bind mount refers to the guest checkout.

```sh
docker run --rm -it -v "$PWD:/app" -w /app node:24-alpine sh
```

## Codex secrets

Keep local secrets in `~/.codex/.env` with permissions `0600`; do not add the
file to this repository. Use trusted, shell-compatible `NAME=value` assignments.
The zsh `codex` function exports these values only for the CLI and its children
when invoked. It respects `CODEX_HOME` and works without an `.env` file.

Codex desktop reads `~/.codex/.env` directly. Fully quit and reopen the app after
changing it; the zsh function is only for CLI launches. MCP forwarding still
depends on each server's `config.toml` settings. See the
[official desktop environment guidance](https://help.openai.com/en/articles/20001253-configure-codex-with-amazon-bedrock).
