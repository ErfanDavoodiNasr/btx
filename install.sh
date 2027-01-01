#!/usr/bin/env bash
# btx installer — user-local install/update/uninstall.
# Downloads from GitHub; default ref is the latest release tag when discoverable,
# otherwise master. Override with BTX_VERSION=vX.Y.Z or --version / --ref.
set -euo pipefail

BTX_REPO_RAW_ROOT="https://raw.githubusercontent.com/ErfanDavoodiNasr/btx"
BTX_REPO_API="https://api.github.com/repos/ErfanDavoodiNasr/btx/releases/latest"
MARKER_START='# >>> btx >>>'
MARKER_END='# <<< btx <<<'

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

usage_install() {
  cat <<'USAGE'
Usage: install.sh [--version <tag>|--ref <ref>] [--uninstall] [--help]

  --version <tag>  Install a release tag (e.g. v1.3.0). Alias: BTX_VERSION.
  --ref <ref>      Install an explicit git ref (branch, tag, or commit).
  --uninstall      Remove user-local btx files and managed shell rc blocks.
  --help           Show this help.

Environment:
  BTX_INSTALL_DIR  Install directory (default: ~/.local/bin)
  BTX_VERSION      Same as --version
  BTX_REF          Same as --ref (wins over BTX_VERSION when both set via env)
  BTX_BASE_URL     Full raw base URL override (advanced / offline mirrors)
  BTX_NO_RESTART   If set, never exec a replacement shell
  BTX_RESTART_SHELL If set to 1, exec a new shell after interactive install
  CI               Non-empty disables prompts and shell restart

Threat model note: curl|bash installs trust GitHub HTTPS content. Pinning a
release tag (BTX_VERSION=vX.Y.Z) improves reproducibility versus mutable master.
Checksum verification against the same mutable origin is not a separate trust
anchor; prefer reviewing tags/releases when you need stronger assurance.
USAGE
}

DO_UNINSTALL=0
CLI_REF=
CLI_VERSION=

while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help)
      usage_install
      exit 0
      ;;
    --uninstall)
      DO_UNINSTALL=1
      ;;
    --version)
      shift
      [ $# -gt 0 ] || die "missing argument for --version"
      CLI_VERSION=$1
      ;;
    --ref)
      shift
      [ $# -gt 0 ] || die "missing argument for --ref"
      CLI_REF=$1
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
  shift
done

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

INSTALL_DIR=${BTX_INSTALL_DIR:-$HOME/.local/bin}
# Resolve relative install dirs against the caller's cwd for predictability.
case "$INSTALL_DIR" in
  /*) ;;
  *) INSTALL_DIR=$(pwd)/$INSTALL_DIR ;;
esac

shell_escape() {
  # Produce a single-quoted shell literal safe for embedding in rc files.
  # POSIX-style quote escaping ('' inside '').
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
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

write_managed_block() {
  # Replace or append a delimited managed block in an rc file.
  # Body is read from a temp file so multi-line content stays intact (awk -v
  # cannot carry newlines portably).
  local rc_file=$1
  local body=$2
  local tmp body_file
  ensure_rc_file "$rc_file"
  tmp=$(mktemp "${TMPDIR:-/tmp}/btx-rc.XXXXXX") || die "mktemp failed"
  body_file=$(mktemp "${TMPDIR:-/tmp}/btx-rc-body.XXXXXX") || die "mktemp failed"
  printf '%s\n' "$body" > "$body_file"
  if grep -Fq "$MARKER_START" "$rc_file" 2>/dev/null; then
    awk -v s="$MARKER_START" -v e="$MARKER_END" -v bf="$body_file" '
      BEGIN { printed=0 }
      $0 == s {
        print s
        while ((getline line < bf) > 0) print line
        close(bf)
        print e
        printed=1
        skip=1
        next
      }
      $0 == e { skip=0; next }
      !skip { print }
      END {
        if (!printed) {
          print ""
          print s
          while ((getline line < bf) > 0) print line
          close(bf)
          print e
        }
      }
    ' "$rc_file" > "$tmp"
  else
    cat "$rc_file" > "$tmp"
    {
      printf '\n%s\n' "$MARKER_START"
      cat "$body_file"
      printf '%s\n' "$MARKER_END"
    } >> "$tmp"
  fi
  cat "$tmp" > "$rc_file"
  rm -f "$tmp" "$body_file"
}

strip_managed_block() {
  local rc_file=$1
  local tmp
  [ -f "$rc_file" ] || return 0
  grep -Fq "$MARKER_START" "$rc_file" 2>/dev/null || return 0
  tmp=$(mktemp "${TMPDIR:-/tmp}/btx-rc.XXXXXX") || die "mktemp failed"
  awk -v s="$MARKER_START" -v e="$MARKER_END" '
    $0 == s { skip=1; next }
    $0 == e { skip=0; next }
    !skip { print }
  ' "$rc_file" > "$tmp"
  cat "$tmp" > "$rc_file"
  rm -f "$tmp"
}

do_uninstall() {
  printf 'btx-install: uninstalling from %s\n' "$INSTALL_DIR"
  rm -f "$INSTALL_DIR/btx"
  rm -f "$HOME/.bash_completion.d/btx"
  rm -f "$HOME/.zsh/completions/_btx"

  strip_managed_block "$HOME/.bashrc"
  strip_managed_block "$HOME/.bash_profile"
  strip_managed_block "$HOME/.zshrc"
  strip_managed_block "$HOME/.profile"

  printf 'btx-install: uninstall complete\n'
  exit 0
}

if [ "$DO_UNINSTALL" -eq 1 ]; then
  do_uninstall
fi

resolve_ref() {
  local ref
  if [ -n "${BTX_BASE_URL:-}" ]; then
    # Full override — caller supplies complete raw root including ref.
    printf '%s\n' ""
    return
  fi
  if [ -n "$CLI_REF" ]; then
    printf '%s\n' "$CLI_REF"
    return
  fi
  if [ -n "${BTX_REF:-}" ]; then
    printf '%s\n' "$BTX_REF"
    return
  fi
  if [ -n "$CLI_VERSION" ]; then
    printf '%s\n' "$CLI_VERSION"
    return
  fi
  if [ -n "${BTX_VERSION:-}" ]; then
    printf '%s\n' "$BTX_VERSION"
    return
  fi
  # Prefer latest GitHub release tag when the API is reachable; else master.
  if need_cmd curl; then
    ref=$(curl -fsSL "$BTX_REPO_API" 2>/dev/null | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)
    if [ -n "$ref" ]; then
      printf '%s\n' "$ref"
      return
    fi
  elif need_cmd wget; then
    ref=$(wget -qO- "$BTX_REPO_API" 2>/dev/null | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)
    if [ -n "$ref" ]; then
      printf '%s\n' "$ref"
      return
    fi
  fi
  printf '%s\n' "master"
}

REF=$(resolve_ref)
if [ -n "${BTX_BASE_URL:-}" ]; then
  BASE_URL=$BTX_BASE_URL
else
  BASE_URL="$BTX_REPO_RAW_ROOT/$REF"
fi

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
    y|Y|yes|Yes|YES) ;;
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

progress 15 "Preparing download (ref: ${REF:-custom})"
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
fetch "$BASE_URL/btx" "$tmp_dir/btx"
fetch "$BASE_URL/_btx" "$tmp_dir/_btx"
fetch "$BASE_URL/btx-completion.bash" "$tmp_dir/btx-completion.bash"

# Guard against GitHub HTML error pages / empty downloads
first_line=$(head -n 1 "$tmp_dir/btx")
case "$first_line" in
  '#!'*bash*) ;;
  *) die "downloaded btx looks invalid (expected bash shebang)" ;;
esac
bash -n "$tmp_dir/btx" 2>/dev/null || die "downloaded btx failed bash syntax check"
[ -s "$tmp_dir/_btx" ] || die "downloaded _btx is empty"
[ -s "$tmp_dir/btx-completion.bash" ] || die "downloaded btx-completion.bash is empty"
chmod 755 "$tmp_dir/btx"

progress 70 "Installing btx"
mkdir -p "$INSTALL_DIR"
# Atomic-ish replace: write sibling temp then mv so a failed update keeps the old binary.
stage="$INSTALL_DIR/btx.new.$$"
cp "$tmp_dir/btx" "$stage"
chmod 755 "$stage"
mv -f "$stage" "$INSTALL_DIR/btx"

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

install_dir_q=$(shell_escape "$INSTALL_DIR")
# Keep $PATH literal so it expands in the user's shell rc file.
# shellcheck disable=SC2016
path_body=$(printf 'export PATH=%s:"$PATH"' "$install_dir_q")
write_managed_block "$path_rc" "$path_body"
export PATH="$INSTALL_DIR:$PATH"

case "$shell_name" in
  bash)
    bash_rc="$HOME/.bashrc"
    if [ "$os" = "Darwin" ] && [ -f "$HOME/.bash_profile" ]; then
      bash_rc="$HOME/.bash_profile"
    fi
    # shellcheck disable=SC2016
    write_managed_block "$bash_rc" "$(printf '%s\n%s' "$path_body" '[ -f "$HOME/.bash_completion.d/btx" ] && . "$HOME/.bash_completion.d/btx"')"
    ;;
  zsh)
    zsh_rc="$HOME/.zshrc"
    # shellcheck disable=SC2016
    write_managed_block "$zsh_rc" "$(printf '%s\n%s\n%s' "$path_body" 'fpath=(~/.zsh/completions $fpath)' 'autoload -Uz compinit && compinit')"
    ;;
esac

progress 100 "Finishing up"
printf 'Detected OS: %s (%s)\n' "$os" "$arch"
printf 'Source ref: %s\n' "${REF:-custom BTX_BASE_URL}"
if [ "$action" = "update" ]; then
  printf 'Updated btx in: %s\n' "$INSTALL_DIR/btx"
else
  printf 'Installed btx to: %s\n' "$INSTALL_DIR/btx"
fi
if [ -x "$INSTALL_DIR/btx" ]; then
  "$INSTALL_DIR/btx" --version 2>/dev/null || true
fi

try_install_rar || true

should_restart_shell() {
  [ -n "${CI:-}" ] && return 1
  [ -n "${BTX_NO_RESTART:-}" ] && return 1
  [ "${BTX_RESTART_SHELL:-0}" = "1" ] || return 1
  [ -t 1 ] || return 1
  [ -r /dev/tty ] || return 1
  return 0
}

if should_restart_shell; then
  printf 'Launching a new shell to load PATH and completions (BTX_RESTART_SHELL=1).\n'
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

# Keep $PATH literal so it expands in the user's shell.
# shellcheck disable=SC2016
printf 'Restart your shell (or: export PATH=%s:"$PATH") to load PATH and completions.\n' "$install_dir_q"
printf 'Tip: set BTX_RESTART_SHELL=1 to auto-launch a shell after install.\n'
printf 'Remove btx later with: btx remove (or: %s --uninstall)\n' "$0"
