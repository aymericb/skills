# Tailscale, from its apt repository (Debian and Ubuntu). .devcontainer/tailscale.sh starts it.
# In a subshell, so that os-release's variables don't leak into the rest of the script.
(
    . /etc/os-release
    repo="https://pkgs.tailscale.com/stable/${ID}/${VERSION_CODENAME}"
    curl -fsSL "${repo}.noarmor.gpg" | sudo tee /usr/share/keyrings/tailscale-archive-keyring.gpg >/dev/null
    curl -fsSL "${repo}.tailscale-keyring.list" | sudo tee /etc/apt/sources.list.d/tailscale.list >/dev/null
    sudo apt-get update
    sudo apt-get install -y tailscale jq
)
