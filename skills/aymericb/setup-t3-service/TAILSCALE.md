# Tailscale for the T3 service

`tailscaled` runs inside the container with userspace networking. Tailscale Serve publishes `https://<hostname>.<tailnet>.ts.net` and proxies it to T3 on `127.0.0.1:3773`; Tailscale SSH gives a shell as the remote user.

## Requirements

- Debian or Ubuntu image with `sudo`. `templates/install-tailscale.sh` uses Tailscale's apt repository, because mise's package only ships macOS builds. For another distribution, adapt the install and say so in the plan.
- No TUN device, extra capabilities or published ports.

## Extra values

| Placeholder | Value |
| --- | --- |
| `__CONTAINER_HOSTNAME__` | Same as for `t3-service.sh`. Must be unique in the tailnet, or Tailscale adds a `-1` suffix |
| `__TAILSCALE_TAG__` | `tag:devbox` unless the user has their own tag. Empty signs the container in as the user's own device, whose key expires periodically |

## Extra plan items

1. **Install**: insert the contents of `templates/install-tailscale.sh` into the post-create script, before the global npm installs.
2. **Script**: create `.devcontainer/tailscale.sh` from `templates/tailscale.sh`, replace both placeholders, `chmod +x`. If one exists, show the diff and ask before overwriting. `t3-service.sh` detects this file and needs no change of its own.
3. **State directory**: add `"$state_dir/tailscale"` to `create-state.sh`.
4. **State mount**: add `"source=${localWorkspaceFolder}/.state/tailscale,target=/var/lib/tailscale,type=bind"`. It holds the node key, so `.state/` must be in `.gitignore` before the first launch.
5. **mise tasks**, if the user said yes to mise tasks: `tailscale:up` running `bash .devcontainer/tailscale.sh up`, and `tailscale:status` running `bash .devcontainer/tailscale.sh status`.

## What the user does by hand

Assume the tailnet is already configured. End the final report with these steps, with the real names filled in, and use the `mise run` form of the commands if the mise tasks were added:

1. **Connect to Tailscale**, once, after the rebuild: run `.devcontainer/tailscale.sh up` from a terminal outside T3 and open the login URL it prints. T3 restarts and publishes itself. `TS_AUTHKEY=... .devcontainer/tailscale.sh up` skips the browser.
2. **Pair**, for each client: run `.devcontainer/t3-service.sh pair`. The Tailscale URL only appears once step 1 is done.
3. **Add it to the client**: paste the Tailscale URL into the T3 Code client on the other device, which must be connected to the tailnet too. The URL works once and expires after 5 minutes.

Then add a one-line reminder: this relies on MagicDNS, HTTPS Certificates and an access rule for the tag on ports 443 and 22, with no allow-all rule.

Each container needs its own sign-in: copying `.state/tailscale` to another project gives both containers the same node identity.

## Tailnet policy

Show this only if the user asks, or if the tag or a connection is refused:

```json
{
  "tagOwners": { "tag:devbox": ["autogroup:admin"] },
  "grants": [
    { "src": ["you@example.com"], "dst": ["tag:devbox"], "ip": ["tcp:443", "tcp:22"] }
  ],
  "ssh": [
    { "action": "accept", "src": ["you@example.com"], "dst": ["tag:devbox"], "users": ["<remoteUser>"] }
  ]
}
```

**The policy is what protects the other ports.** In userspace mode `tailscaled` forwards any allowed port to the same port on the container's `127.0.0.1`. With an allow-all policy, the default for a new tailnet, T3 on 3773 and anything else on localhost, such as a database, is reachable from the tailnet.

## Troubleshooting

| Symptom | What to do |
| --- | --- |
| No Tailscale URL from `pair` | `.devcontainer/tailscale.sh status`, then `up` if it isn't signed in |
| Signed in, but the HTTPS address doesn't answer | `.devcontainer/t3-service.sh restart`, then check HTTPS certificates and the policy's port 443 rule |
| Tailscale refuses the tag | Declare it in `tagOwners` and sign in as an owner of the tag or an admin |
| `tailscaled` doesn't start, or dies | Read `/tmp/tailscaled.log`. Nothing restarts it after a crash: run `.devcontainer/tailscale.sh start` |
