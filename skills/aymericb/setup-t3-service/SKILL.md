---
name: setup-t3-service
description: Set up T3 Code (`t3 serve`) as an auto-starting background service inside a project's Dev Container, optionally published on a Tailscale tailnet. Use when asked to add, install or set up the t3 / T3 Code service in a dev container, or to make a dev container's T3 reachable over Tailscale.
---

# Set up the T3 Code service in a Dev Container

Dev Containers have no systemd, so this skill installs a small supervisor script (`.devcontainer/t3-service.sh`) that runs `t3 serve` in the background, restarts it when it exits, and is launched by `postStartCommand`. T3 state (`~/.t3`) is persisted on the host through a bind mount under `.state/t3`. Optionally, Tailscale runs in the container too, so that other devices can reach T3 over HTTPS.

Templates live next to this file in `templates/`:

- `t3-service.sh`: the service wrapper (`start|stop|restart|status|pair`), the same with or without Tailscale
- `post-create.sh`: minimal post-create script, used only if the project has none
- `create-state.sh`: minimal host-side state directory script, used only if the project has none
- `tailscale.sh`, `install-tailscale.sh`: only with Tailscale

**Do not modify any file until the user has approved the plan (step 4).**

## 1. Inspect the project

Read, without changing anything:

- `.devcontainer/devcontainer.json` (or `.devcontainer.json`): `name`, `image`, `runArgs` (`--hostname`, `--name`), `workspaceFolder`, `mounts`, `postCreateCommand`, `postStartCommand`, `initializeCommand`, `remoteUser`.
- `.devcontainer/post-create.sh` (or whatever `postCreateCommand` points to).
- `.devcontainer/create-state.sh` (or whatever creates the `.state` dirs, often `initializeCommand`).
- `.devcontainer/t3-service.sh` and `.devcontainer/tailscale.sh` if they already exist.
- `.gitignore`: is `.state/` ignored?
- `mise.toml`: does it already install `npm:t3`? Which `[tasks]` does it define, in particular `t3:*` ones?
- Every `package.json` in the repo (skip `node_modules`): is `t3` listed in `dependencies`, `devDependencies`, or invoked from `scripts`?

Derive the project-specific values:

| Placeholder | Source | Example (Googs) |
| --- | --- | --- |
| `__WORKSPACE_FOLDER__` | `workspaceFolder`, else `/workspaces/<repo-dir-name>` | `/workspaces/Googs` |
| `__CONTAINER_HOSTNAME__` | `--hostname` in `runArgs`, else `--name`, else devcontainer `name` lower-cased and dash-separated | `googs-dev` |
| Remote user home | `/home/<remoteUser>` (default `node` for the typescript-node images) | `/home/node` |

If a value cannot be determined, ask the user rather than guessing.

## 2. Ask about Tailscale and mise tasks

Ask both questions in one AskUserQuestion call, before building the plan.

### Tailscale

Should T3 be reachable from other devices through Tailscale?

- **No, this computer only**: T3 is reached at the OrbStack URL. Nothing else to install.
- **Yes, set up Tailscale**: T3 also gets an HTTPS address on the tailnet, plus SSH into the container. Needs a one-time sign-in.

Skip the question only if the user has already said which they want. If the project already has Tailscale set up, say so in the question; a "no" then means proposing its removal in the plan.

On "yes", read [`TAILSCALE.md`](TAILSCALE.md) now: it holds the extra values, plan items and manual steps.

### mise tasks

Only if the project has a `mise.toml`: should the service get mise tasks, so that it can be run with `mise run`? Name them in the question: `t3:start`, `t3:stop` and `t3:pair`, plus `tailscale:up` and `tailscale:status` if Tailscale is chosen. Skip the question if they all exist already or the user has already answered it.

## 3. Build the plan

Work out exactly which of these changes are needed (skip anything already in place):

1. **Global install**: ensure `npm install --global t3` is in the post-create script, unless mise already installs `npm:t3`.
   - If a post-create script exists, append the line (after any other global installs).
   - If `postCreateCommand` is an inline command, propose either appending `&& npm install --global t3` or converting it into a `.devcontainer/post-create.sh`. With Tailscale, convert it.
   - If there is no post-create step at all, **propose** creating `.devcontainer/post-create.sh` from `templates/post-create.sh` and setting `"postCreateCommand": ".devcontainer/post-create.sh"`.
2. **Service script**: create `.devcontainer/t3-service.sh` from `templates/t3-service.sh`, replacing `__WORKSPACE_FOLDER__` and `__CONTAINER_HOSTNAME__`, and `chmod +x` it. If one already exists, show the diff against the rendered template and ask before overwriting.
3. **Auto start**: set `postStartCommand` in `devcontainer.json` to the startup sequence for the answer in step 2:

   | Tailscale | Startup sequence |
   | --- | --- |
   | No | `.devcontainer/t3-service.sh start` |
   | Yes | `.devcontainer/tailscale.sh start; .devcontainer/t3-service.sh start` |

   Tailscale goes first because T3 decides whether to publish itself when it starts. The `;` is deliberate: if Tailscale fails, T3 still starts for local use.

   If a `postStartCommand` already exists, propose chaining (`"<existing> && { <startup sequence>; }"`) or the object form (`{ "app": "<existing>", "t3": "<startup sequence>" }`). Object entries run in parallel, so keep the whole sequence in the single `t3` entry.
4. **State directory**: ensure `"$state_dir/t3"` is created by `create-state.sh` (add it to the existing `mkdir -p` list, keeping the `\` continuation style). If no such script exists, propose creating `.devcontainer/create-state.sh` from `templates/create-state.sh` and wiring it as `"initializeCommand": ".devcontainer/create-state.sh"` (runs on the host, before the bind mount needs the directory to exist).
5. **State mount**: ensure `mounts` contains `"source=${localWorkspaceFolder}/.state/t3,target=<home>/.t3,type=bind"`.
6. **Git ignore**: ensure `.state/` is in `.gitignore`.
7. **mise tasks**, if the user said yes in step 2: add these to `mise.toml`.

   ```toml
   [tasks."t3:start"]
   description = "Start the T3 background service if it isn't running"
   run = "bash .devcontainer/t3-service.sh start"

   [tasks."t3:stop"]
   description = "Stop the T3 background service"
   run = "bash .devcontainer/t3-service.sh stop"

   [tasks."t3:pair"]
   description = "Print a fresh T3 pairing token and URL, starting the service if needed"
   run = "bash .devcontainer/t3-service.sh pair"
   ```

   If a task of the same name exists, show the difference and ask before replacing it. If another task runs `t3 serve` directly, propose removing it: it starts a second server next to the service.
8. **With Tailscale**: every item under "Extra plan items" in `TAILSCALE.md`.

## 4. Summarize and wait for approval

Present the plan to the user before touching anything. For every file list: create / modify / unchanged, and show the exact lines to be added or changed (a short diff or snippet). Include the derived values (workspace folder, hostname, OrbStack URL `http://<hostname>.orb.local:3773`, and with Tailscale the tailnet machine name and tag) so the user can correct them.

Then ask for approval with the AskUserQuestion tool (Approve / Change something / Cancel). **Stop and wait.** Do not edit any file until the user approves. If they ask for changes, update the plan and summarize again.

## 5. Ask separately about a package.json install

If step 1 found `t3` in any `package.json`, ask a **separate** question (its own AskUserQuestion call, not bundled with the plan approval): name the file(s) and the dependency entry, explain that the service uses the globally installed `t3` so the local dependency is redundant, and ask whether to remove it. Only if the user says yes, remove it with `npm uninstall t3` run in that package's directory (so the lockfile is updated too). If they say no, leave it alone.

## 6. Apply

Apply only the approved changes, preserving each file's existing formatting (indentation, quotes, trailing commas). Keep shell scripts executable.

## 7. Verify and report

- `bash -n` every script touched, and check that no `__PLACEHOLDER__` is left in them.
- Validate `devcontainer.json` still parses (it is JSONC; strip comments if needed).
- If running inside the dev container and `t3` is installed, optionally offer to run `.devcontainer/t3-service.sh start` then `.devcontainer/t3-service.sh status`. If `t3` is not installed yet, say the service will start after the container is rebuilt.
- Tell the user:
  - Rebuild the container for the post-create, mount and `postStartCommand` changes to take effect.
  - Make sure every `.state/` directory used by a mount exists on the host before rebuilding (run `create-state.sh` if it is not wired as `initializeCommand`).
  - Useful commands: `.devcontainer/t3-service.sh {start|stop|restart|status|pair}`; `pair` prints a fresh pairing token and URL for each new client. If the mise tasks were added, give `mise run t3:{start|stop|pair}` first. Logs are in `/tmp/t3-serve.log` and contain pairing tokens.
  - Settings can be overridden with `T3_HOST`, `T3_PORT`, `T3_CWD`, `T3_ORB_HOST`, and with Tailscale `TS_HOSTNAME`, `TS_TAGS`.
  - With Tailscale: the steps under "What the user does by hand" in `TAILSCALE.md`.
