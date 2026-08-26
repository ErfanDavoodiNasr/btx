#!/usr/bin/env bash
set -euo pipefail

printf 'btx installer starting...\n'

progress() {
  percent=$1
  message=$2
  printf '\r[%3s%%] %s' "$percent" "$message"
  if [ "$percent" -ge 100 ]; then
    printf '\n'
  fi
}

die() {
  printf 'btx-install: %s\n' "$*" >&2
  exit 1
}

progress 5 "Checking system requirements"
os=$(uname -s)
arch=$(uname -m)
case "$os" in
  Darwin|Linux) ;;
  *) die "unsupported OS: $os" ;;
esac

need_cmd() {
  command -v "$1" >/dev/null 2>&1
}

need_cmd bash || die "bash is required (btx runs under bash via #!/usr/bin/env bash)"

BTX_BASE_URL=https://raw.githubusercontent.com/ErfanDavoodiNasr/btx/master
INSTALL_DIR=${BTX_INSTALL_DIR:-$HOME/.local/bin}
action="install"
if [ -f "$INSTALL_DIR/btx" ]; then
  action="update"
fi

can_prompt_user() {
  [ -n "${CI:-}" ] && return 1
  [ -t 0 ] || return 1
  [ -r /dev/tty ] || return 1
  return 0
}

rar_install_hint() {
  case "$os" in
    Darwin)
      if need_cmd brew; then
        printf 'brew install rar\n'
      else
        printf 'https://www.rarlab.com/download.htm (or install Homebrew, then: brew install rar)\n'
      fi
      ;;
    Linux)
      if need_cmd apt-get; then
        printf 'sudo apt install rar\n'
      elif need_cmd dnf; then
        printf 'sudo dnf install rar\n'
      elif need_cmd yum; then
        printf 'sudo yum install rar\n'
      elif need_cmd pacman; then
        printf 'sudo pacman -S rar\n'
      elif need_cmd zypper; then
        printf 'sudo zypper install rar\n'
      elif need_cmd apk; then
        printf 'https://www.rarlab.com/download.htm (rar is rarely packaged on Alpine)\n'
      else
        printf 'https://www.rarlab.com/download.htm\n'
      fi
      ;;
    *)
      printf 'https://www.rarlab.com/download.htm\n'
      ;;
  esac
}

try_install_rar() {
  local hint

  if need_cmd rar; then
    return 0
  fi

  hint=$(rar_install_hint)
  printf '\nOptional: btx --rar needs the rar command (not installed by default).\n'
  printf 'Install later with: %s\n' "$hint"

  if ! can_prompt_user; then
    return 0
  fi

  printf 'Install rar now? [y/N] '
  if ! read -r answer </dev/tty; then
    printf 'Skipped rar install.\n'
    return 0
  fi

  case "$answer" in
    y|Y|yes|Yes|YES)
      ;;
    *)
      printf 'Skipped rar install.\n'
      return 0
      ;;
  esac

  case "$os" in
    Darwin)
      if need_cmd brew; then
        printf 'Running: brew install rar\n'
        brew install rar
      else
        printf 'btx-install: Homebrew not found; install rar manually:\n  %s\n' "$hint"
        return 1
      fi
      ;;
    Linux)
      if need_cmd apt-get; then
        printf 'Running: sudo apt-get install -y rar\n'
        sudo apt-get install -y rar
      elif need_cmd dnf; then
        printf 'Running: sudo dnf install -y rar\n'
        sudo dnf install -y rar
      elif need_cmd yum; then
        printf 'Running: sudo yum install -y rar\n'
        sudo yum install -y rar
      elif need_cmd pacman; then
        printf 'Running: sudo pacman -S --noconfirm rar\n'
        sudo pacman -S --noconfirm rar
      elif need_cmd zypper; then
        printf 'Running: sudo zypper install -y rar\n'
        sudo zypper install -y rar
      else
        printf 'btx-install: no supported package manager found; install rar manually:\n  %s\n' "$hint"
        return 1
      fi
      ;;
    *)
      printf 'btx-install: install rar manually:\n  %s\n' "$hint"
      return 1
      ;;
  esac

  if need_cmd rar; then
    printf 'rar installed successfully.\n'
  else
    printf 'btx-install: rar install finished but rar is still missing on PATH.\n'
    return 1
  fi
}

ensure_rc_file() {
  rc_file=$1
  if [ -e "$rc_file" ] && [ ! -f "$rc_file" ]; then
    die "rc path is not a file: $rc_file"
  fi
  if [ -e "$rc_file" ] && [ ! -w "$rc_file" ]; then
    die "rc file is not writable: $rc_file"
  fi
  if [ ! -e "$rc_file" ]; then
    touch "$rc_file" 2>/dev/null || die "unable to create rc file: $rc_file"
  fi
}

progress 15 "Preparing download"
if need_cmd curl; then
  fetch() {
    curl -fsSL "$1" -o "$2"
  }
elif need_cmd wget; then
  fetch() {
    wget -qO "$2" "$1"
  }
else
  die "curl or wget is required"
fi

progress 25 "Creating temporary workspace"
tmp_dir=$(mktemp -d "${TMPDIR:-/tmp}/btx-install.XXXXXX") || die "mktemp failed"
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

progress 40 "Downloading script"
fetch "$BTX_BASE_URL/btx" "$tmp_dir/btx"
fetch "$BTX_BASE_URL/_btx" "$tmp_dir/_btx"
fetch "$BTX_BASE_URL/btx-completion.bash" "$tmp_dir/btx-completion.bash"

# Guard against GitHub HTML error pages / empty downloads
if ! head -n 1 "$tmp_dir/btx" | grep -q '^#!.*bash'; then
  die "downloaded btx looks invalid (expected bash shebang)"
fi
[ -s "$tmp_dir/_btx" ] || die "downloaded _btx is empty"
[ -s "$tmp_dir/btx-completion.bash" ] || die "downloaded btx-completion.bash is empty"

progress 70 "Installing btx"
mkdir -p "$INSTALL_DIR"
if need_cmd install; then
  install -m 755 "$tmp_dir/btx" "$INSTALL_DIR/btx"
else
  cp "$tmp_dir/btx" "$INSTALL_DIR/btx"
  chmod 755 "$INSTALL_DIR/btx"
fi

shell_name=$(basename "${SHELL:-}")

case "$shell_name" in
  bash)
    progress 80 "Installing bash completion"
    bash_dir="$HOME/.bash_completion.d"
    mkdir -p "$bash_dir"
    cp "$tmp_dir/btx-completion.bash" "$bash_dir/btx"
    ;;
  zsh)
    progress 80 "Installing zsh completion"
    zsh_dir="$HOME/.zsh/completions"
    mkdir -p "$zsh_dir"
    cp "$tmp_dir/_btx" "$zsh_dir/_btx"
    ;;
  *)
    # Unknown/other login shells (fish, dash, ksh, …): PATH via ~/.profile only
    progress 80 "Skipping completion install (shell: ${shell_name:-unknown})"
    ;;
esac

progress 90 "Updating shell configuration"
path_rc=""
bash_restart_mode="interactive"
case "$shell_name" in
  zsh)
    path_rc="$HOME/.zshrc"
    ;;
  bash)
    if [ "$os" = "Darwin" ] && [ -f "$HOME/.bash_profile" ]; then
      path_rc="$HOME/.bash_profile"
      bash_restart_mode="login"
    else
      path_rc="$HOME/.bashrc"
    fi
    ;;
  *)
    path_rc="$HOME/.profile"
    ;;
esac

ensure_rc_file "$path_rc"
if ! grep -F "$INSTALL_DIR" "$path_rc" >/dev/null 2>&1; then
  {
    printf '\n# btx installer\n'
    printf 'export PATH="%s:$PATH"\n' "$INSTALL_DIR"
  } >> "$path_rc"
fi
export PATH="$INSTALL_DIR:$PATH"

case "$shell_name" in
  bash)
    bash_rc="$HOME/.bashrc"
    if [ "$os" = "Darwin" ] && [ -f "$HOME/.bash_profile" ]; then
      bash_rc="$HOME/.bash_profile"
    fi
    ensure_rc_file "$bash_rc"
    if ! grep -F ".bash_completion.d/btx" "$bash_rc" >/dev/null 2>&1; then
      {
        printf '\n# btx completion\n'
        printf '[ -f "$HOME/.bash_completion.d/btx" ] && . "$HOME/.bash_completion.d/btx"\n'
      } >> "$bash_rc"
    fi
    ;;
  zsh)
    zsh_rc="$HOME/.zshrc"
    ensure_rc_file "$zsh_rc"
    if ! grep -F ".zsh/completions" "$zsh_rc" >/dev/null 2>&1; then
      {
        printf '\n# btx completion\n'
        printf 'fpath=(~/.zsh/completions $fpath)\n'
        printf 'autoload -Uz compinit && compinit\n'
      } >> "$zsh_rc"
    fi
    ;;
esac

progress 100 "Finishing up"
printf 'Detected OS: %s (%s)\n' "$os" "$arch"
if [ "$action" = "update" ]; then
  printf 'Updated btx in: %s\n' "$INSTALL_DIR/btx"
else
  printf 'Installed btx to: %s\n' "$INSTALL_DIR/btx"
fi

try_install_rar || true

should_restart_shell() {
  [ -n "${CI:-}" ] && return 1
  [ -t 1 ] || return 1
  [ -r /dev/tty ] || return 1
  return 0
}

if should_restart_shell; then
  printf 'Launching a new shell to load PATH and completions.\n'
  case "$shell_name" in
    bash)
      if [ "$bash_restart_mode" = "login" ]; then
        exec </dev/tty >/dev/tty 2>&1 bash -l
      else
        exec </dev/tty >/dev/tty 2>&1 bash -i
      fi
      ;;
    zsh)
      exec </dev/tty >/dev/tty 2>&1 zsh -i
      ;;
    *)
      if [ -n "${SHELL:-}" ]; then
        exec </dev/tty >/dev/tty 2>&1 "$SHELL"
      fi
      ;;
  esac
fi

printf 'Restart your shell to load PATH and completions.\n'
