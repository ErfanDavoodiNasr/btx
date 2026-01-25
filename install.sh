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

BTX_BASE_URL=https://raw.githubusercontent.com/ErfanDavoodiNasr/btx/master
INSTALL_DIR=${BTX_INSTALL_DIR:-$HOME/.local/bin}
action="install"
if [ -f "$INSTALL_DIR/btx" ]; then
  action="update"
fi

need_cmd() {
  command -v "$1" >/dev/null 2>&1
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
tmp_dir=$(mktemp -d)
cleanup() {
  rm -rf "$tmp_dir"
}
trap cleanup EXIT

progress 40 "Downloading script"
fetch "$BTX_BASE_URL/btx" "$tmp_dir/btx"
fetch "$BTX_BASE_URL/_btx" "$tmp_dir/_btx"
fetch "$BTX_BASE_URL/btx-completion.bash" "$tmp_dir/btx-completion.bash"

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
    progress 80 "Skipping completion install (shell not detected)"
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
