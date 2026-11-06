#!/usr/bin/env bash
# =============================================================================
#  Fedora post-install setup (MangoWM + Noctalia + zsh/p10k)
#  Usage:  chmod +x install.sh && ./install.sh
#  Re-runnable: each step skips work that is already done.
# =============================================================================
set -uo pipefail

# ---- helpers ----------------------------------------------------------------
log()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }
dnfi() { sudo dnf install -y "$@" || warn "dnf install failed for: $*"; }

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user (not root). sudo is used where needed."
  exit 1
fi

ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
DOTFILES_REPO="https://github.com/devanandan-o-s/dotfiles.git"

mkdir -p "$HOME/.local/share/icons" "$HOME/.local/share/fonts" "$HOME/.local/bin"

# ---- 1. DNF config ----------------------------------------------------------
log "Configuring dnf"
if ! grep -q '^max_parallel_downloads' /etc/dnf/dnf.conf; then
  echo 'max_parallel_downloads=20' | sudo tee -a /etc/dnf/dnf.conf >/dev/null
fi
# NOTE: your old dnf.conf had "ipconfig=6", which is not a valid dnf option.
# If you wanted to force IPv4/IPv6 use: ip_resolve=4  (or 6)

# ---- 2. Repos ---------------------------------------------------------------
log "Adding Terra repo (mangowm, noctalia, ...)"
if ! rpm -q terra-release >/dev/null 2>&1; then
  sudo dnf install -y --nogpgcheck \
    --repofrompath 'terra,https://repos.fyralabs.com/terra$releasever' terra-release \
    || warn "Terra repo setup failed"
fi

log "Adding VS Code repo"
if [[ ! -f /etc/yum.repos.d/vscode.repo ]]; then
  sudo rpm --import https://packages.microsoft.com/keys/microsoft.asc
  sudo tee /etc/yum.repos.d/vscode.repo >/dev/null <<'EOF'
[code]
name=Visual Studio Code
baseurl=https://packages.microsoft.com/yumrepos/vscode
enabled=1
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
fi

# ---- 3. Core packages -------------------------------------------------------
log "Installing desktop / compositor stack"
dnfi mangowm noctalia kitty sddm nautilus yazi

log "Installing desktop integration (portals, polkit, file manager helpers)"
dnfi xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk \
     gvfs gvfs-mtp file-roller grim slurp brightnessctl
# polkit-gnome was in your first attempt but dropped later; uncomment if needed:
# dnfi polkit-gnome

log "Installing CLI tools"
dnfi zsh git curl unzip aria2 \
     fastfetch btop eza zoxide fzf bat ripgrep fd-find cmatrix

log "Installing apps & theming tools"
dnfi haruna qt6ct nwg-look telegram-desktop localsend code

log "Installing fonts"
dnfi google-noto-sans-malayalam-fonts google-noto-serif-malayalam-fonts \
     google-noto-emoji-color-fonts

# ---- 4. Audio (PipeWire) ----------------------------------------------------
log "Setting up PipeWire audio"
dnfi pipewire pipewire-alsa pipewire-pulseaudio wireplumber alsa-utils \
     alsa-sof-firmware alsa-ucm
systemctl --user enable --now pipewire.socket pipewire-pulse.socket || true
systemctl --user enable --now wireplumber.service || true
systemctl --user restart pipewire pipewire-pulse wireplumber || true

# ---- 5. Firmware updates ----------------------------------------------------
log "Setting up fwupd"
dnfi fwupd
sudo systemctl enable --now fwupd.service || true
# Run manually when you want:  sudo fwupdmgr refresh && sudo fwupdmgr update

# ---- 6. Virtualization ------------------------------------------------------
log "Setting up virtualization (libvirt / virt-manager / Boxes)"
sudo dnf install -y @virtualization || warn "virtualization group failed"
dnfi gnome-boxes
sudo systemctl enable --now libvirtd.socket || true
sudo systemctl start libvirtd || true
sudo usermod -aG libvirt,kvm "$USER"
warn "Log out/in for libvirt & kvm group membership to apply"

# ---- 7. Brave browser -------------------------------------------------------
log "Installing Brave"
if ! have brave-browser && ! have brave; then
  curl -fsS https://dl.brave.com/install.sh | FLAVOR=origin sh || warn "Brave install failed"
fi

# ---- 8. Limusic -------------------------------------------------------------
log "Installing Limusic"
if ! rpm -q limusic >/dev/null 2>&1; then
  LIMUSIC_RPM="/tmp/limusic-1.3.0-1.x86_64.rpm"
  curl -fL -o "$LIMUSIC_RPM" \
    "https://github.com/SimoHypers/limusic/releases/download/v1.3.0/limusic-1.3.0-1.x86_64.rpm" \
    && sudo dnf install -y "$LIMUSIC_RPM" || warn "Limusic install failed"
fi

# ---- 9. Oh My Zsh + plugins + Powerlevel10k ---------------------------------
log "Setting up Oh My Zsh"
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
    sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
fi

clone() {  # clone <url> <dest> [extra git args]
  local url="$1" dest="$2"; shift 2
  if [[ -d "$dest/.git" ]]; then
    echo "  already present: $dest"
  else
    git clone "$@" "$url" "$dest" || warn "clone failed: $url"
  fi
}

clone https://github.com/zsh-users/zsh-autosuggestions \
      "$ZSH_CUSTOM/plugins/zsh-autosuggestions"
clone https://github.com/zsh-users/zsh-syntax-highlighting \
      "$ZSH_CUSTOM/plugins/zsh-syntax-highlighting"
clone https://github.com/romkatv/powerlevel10k.git \
      "$ZSH_CUSTOM/themes/powerlevel10k" --depth=1

# ---- 10. Node / npm global prefix ------------------------------------------
log "Setting up Node.js with user-level npm prefix"
dnfi nodejs npm
mkdir -p "$HOME/.npm-global"
npm config set prefix "$HOME/.npm-global"
export PATH="$HOME/.npm-global/bin:$PATH"
npm install -g @ghgrab/ghgrab || warn "ghgrab install failed"

# ---- 11. Fonts: JetBrainsMono Nerd Font ------------------------------------
log "Installing JetBrainsMono Nerd Font"
FONT_DIR="$HOME/.local/share/fonts/JetBrainsMonoNerd"
if ! fc-list | grep -qi "JetBrainsMono Nerd Font"; then
  mkdir -p "$FONT_DIR"
  curl -fL -o /tmp/JetBrainsMono.zip \
    https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip \
    && unzip -o /tmp/JetBrainsMono.zip -d "$FONT_DIR" || warn "Nerd font download failed"
fi
fc-cache -f

# ---- 12. Cursor, icon & GTK themes -----------------------------------------
log "Installing Bibata cursor"
if [[ ! -d "$HOME/.local/share/icons/Bibata-Modern-Ice" ]]; then
  curl -fL -o /tmp/Bibata-Modern-Ice.tar.xz \
    https://github.com/ful1e5/Bibata_Cursor/releases/latest/download/Bibata-Modern-Ice.tar.xz \
    && tar -xf /tmp/Bibata-Modern-Ice.tar.xz -C "$HOME/.local/share/icons/" \
    || warn "Bibata download failed"
fi
gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Ice' || true
gsettings set org.gnome.desktop.interface cursor-size 24 || true

log "Installing WhiteSur icon theme"
clone https://github.com/vinceliuice/WhiteSur-icon-theme.git "$HOME/WhiteSur-icon-theme"
( cd "$HOME/WhiteSur-icon-theme" && ./install.sh ) || warn "WhiteSur install failed"

log "Installing adwaita-amoled theme"
clone https://github.com/librerob/adwaita-amoled.git "$HOME/adwaita-amoled"
( cd "$HOME/adwaita-amoled" && ./install.sh ) || warn "adwaita-amoled install failed"

# ---- 13. SDDM theme ---------------------------------------------------------
log "Installing SDDM Astronaut theme (interactive)"
bash -c "$(curl -fsSL https://raw.githubusercontent.com/keyitdev/sddm-astronaut-theme/master/setup.sh)" \
  || warn "SDDM theme setup failed"

# ---- 14. Boot into graphical target ----------------------------------------
log "Setting graphical target"
sudo systemctl set-default graphical.target

# ---- 15. Dotfiles -----------------------------------------------------------
log "Cloning dotfiles"
clone "$DOTFILES_REPO" "$HOME/dotfiles"
# Your history shows the repo contains configs (e.g. .local, mango config).
# Copy/symlink them however you normally do, for example:
#   cp -rT ~/dotfiles/. ~/            # copy everything (overwrites!)
#   stow -d ~/dotfiles -t ~ <pkg>     # or use GNU stow

# ---- 16. Shell config -------------------------------------------------------
log "Ensuring ~/.zshrc has required lines"
touch "$HOME/.zshrc"
add_line() { grep -qxF "$1" "$HOME/.zshrc" || echo "$1" >> "$HOME/.zshrc"; }
add_line 'export QT_QPA_PLATFORMTHEME=qt6ct'
add_line 'export PATH="$HOME/.local/bin:$PATH"'
add_line 'export PATH=~/.npm-global/bin:$PATH'
add_line 'eval "$(zoxide init --cmd cd zsh)"'
# (The oh-my-zsh / p10k / plugins block comes from your dotfiles' .zshrc.)

if [[ "$SHELL" != *zsh ]]; then
  log "Changing default shell to zsh"
  chsh -s "$(command -v zsh)" || warn "chsh failed; run: chsh -s \$(which zsh)"
fi

# ---- done -------------------------------------------------------------------
log "All done! Reboot (or log out/in) to apply groups, SDDM theme and defaults."
