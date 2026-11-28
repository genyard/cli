#!/bin/sh
# Installs the Genyard CLI (geny) for the user who runs it:
#   curl -fsSL https://genyard.ai/install.sh | sh
#
# The options are environment variables, because a script that comes through a pipe gets no arguments:
#   GENYARD_INSTALL_VERSION=0.1.0     install this CLI version, not the newest one
#   GENYARD_INSTALL_DIR=/abs/path     install geny in this directory, not in $HOME/.local/bin
#   GENYARD_INSTALL_NO_MODIFY_PATH=1  change no start file of the shell
#
# The file holds only functions, and its last line calls main. Thus a download that stops before the end runs no step.

say() {
  printf '%s\n' "$@"
}

warn() {
  printf '%s\n' "$@" >&2
}

fail() {
  if [ "$#" -gt 0 ]; then
    warn "$@"
  fi
  if [ -n "${target:-}" ] && [ -e "$target" ]; then
    warn "The installed geny did not change."
  else
    warn "geny was not installed."
  fi
  warn "Help: https://github.com/genyard/cli"
  exit 1
}

cleanup() {
  if [ -n "${staged:-}" ]; then
    rm -f "$staged"
  fi
  if [ -n "${work:-}" ]; then
    rm -rf "$work"
  fi
  # A failed run leaves the machine as it was, so the directories that the run made go also.
  if [ -z "${installed:-}" ] && [ -n "${made_dir:-}" ]; then
    remove_made_dirs
  fi
}

remove_made_dirs() {
  made=$dir
  while rmdir "$made" 2>/dev/null && [ "$made" != "$made_dir" ]; do
    made=${made%/*}
  done
}

is_version() {
  case $1 in
    '' | *[!0-9.]* | .* | *. | *..*) return 1 ;;
  esac
  [ "$(printf '%s' "$1" | tr -cd .)" = .. ]
}

read_variables() {
  dir=${GENYARD_INSTALL_DIR:-}
  default_dir=
  if [ -z "$dir" ]; then
    if [ -z "${HOME:-}" ]; then
      fail "HOME has no value. Set GENYARD_INSTALL_DIR to an absolute path."
    fi
    dir=$HOME/.local/bin
    default_dir=1
  else
    case $dir in
      /*) ;;
      *) fail "GENYARD_INSTALL_DIR must be an absolute path. Its value is \"$dir\"." ;;
    esac
    if [ "$dir" != / ]; then
      dir=${dir%/}
    fi
    # The rollback removes the directories that the run made, and finds them by name. A . or .. part names a directory that existed before.
    case $dir in
      */. | */./* | */.. | */../*) fail "GENYARD_INSTALL_DIR must not hold a . or .. part. Its value is \"$dir\"." ;;
    esac
  fi
  case $dir in
    *:*) fail "The install directory must not hold a colon, because the PATH separates its directories with colons. The directory is \"$dir\". Set GENYARD_INSTALL_DIR to a different directory." ;;
  esac

  # The target comes before the other checks, so that their failure text tells a user with an installed geny that it did not change.
  target=${dir%/}/geny

  version=${GENYARD_INSTALL_VERSION:-}
  if [ -n "$version" ]; then
    version=${version#v}
    if ! is_version "$version"; then
      fail "GENYARD_INSTALL_VERSION must be a CLI version with three numbers, for example 0.1.0. Its value is \"$GENYARD_INSTALL_VERSION\"."
    fi
  fi

  case ${GENYARD_INSTALL_NO_MODIFY_PATH:-} in
    '' | 1) ;;
    *) fail "GENYARD_INSTALL_NO_MODIFY_PATH must be 1 or empty. Its value is \"$GENYARD_INSTALL_NO_MODIFY_PATH\"." ;;
  esac

  # Only the tests set this variable. They serve the files of a CLI version from a server on the local machine.
  base=${GENYARD_INSTALL_BASE_URL:-https://github.com/genyard/cli/releases}
  base=${base%/}
}

check_tools() {
  for tool in curl gzip uname mktemp; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      fail "The install needs $tool. Install it and run the command again."
    fi
  done
  if command -v sha256sum >/dev/null 2>&1; then
    sha_tool=sha256sum
  elif command -v shasum >/dev/null 2>&1; then
    sha_tool=shasum
  else
    fail "The install needs sha256sum or shasum. Install it and run the command again."
  fi
}

no_binary() {
  fail "geny has no binary for this system ($1 $2). It runs on Linux, macOS, and Windows, with an x64 or an arm64 CPU."
}

# The binaries for glibc do not start on musl. A system that has the loader of glibc also (for example gcompat) gets the glibc binary.
is_musl() {
  if [ ! -e "$1/lib/ld-musl-$2.so.1" ]; then
    return 1
  fi
  for loader in "$1"/lib/ld-linux-*; do
    if [ -e "$loader" ]; then
      return 1
    fi
  done
}

has_musl_libraries() {
  for library in libstdc++.so.6 libgcc_s.so.1; do
    if [ ! -e "$1/usr/lib/$library" ] && [ ! -e "$1/lib/$library" ]; then
      return 1
    fi
  done
}

# The arguments are the output of `uname -s` and `uname -m`, and the root of the file system, so that a test can give other values.
select_file() {
  case $1 in
    Linux) os=linux ;;
    Darwin) os=darwin ;;
    MINGW* | MSYS* | CYGWIN*)
      fail "This script does not install on Windows. Run this command:" \
        '  powershell -NoProfile -Command "irm https://genyard.ai/install.ps1 | iex"'
      ;;
    *) no_binary "$1" "$2" ;;
  esac

  case $2 in
    x86_64 | amd64)
      cpu=x64
      loader_cpu=x86_64
      ;;
    aarch64 | arm64)
      cpu=arm64
      loader_cpu=aarch64
      ;;
    *) no_binary "$1" "$2" ;;
  esac

  # A shell below Rosetta sees x86_64 on an Apple CPU. The arm64 binary is faster there.
  if [ "$os" = darwin ] && [ "$cpu" = x64 ] && [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = 1 ]; then
    cpu=arm64
  fi

  file=geny-$os-$cpu
  if [ "$os" = linux ] && is_musl "$3" "$loader_cpu"; then
    if ! has_musl_libraries "$3"; then
      fail "geny needs libgcc and libstdc++. Run this command and then the install again:" \
        "  apk add libgcc libstdc++"
    fi
    file=$file-musl
  fi
  file=$file.gz
}

# Each curl call starts with -q, so a .curlrc of the user (for example one that follows redirects) does not change the requests.
# The redirect of latest names the tag. The two downloads then use that tag, so SHA256SUMS and the binary come from the same CLI version.
find_version() {
  if [ -n "$version" ]; then
    return
  fi
  url=$base/latest
  if ! location=$(curl -q -sSf -o /dev/null -w '%{redirect_url}' "$url"); then
    fail "The download of $url failed."
  fi
  tag=${location##*/}
  version=${tag#v}
  if [ "$tag" = "$version" ] || ! is_version "$version"; then
    warn "The redirect goes to \"$location\", which names no CLI version."
    fail "The download of $url failed."
  fi
}

download_sums() {
  url=$base/download/v$version/SHA256SUMS
  if ! status=$(curl -q -sSfL -o "$work/SHA256SUMS" -w '%{http_code}' "$url" 2>"$work/error"); then
    if [ "$status" = 404 ]; then
      fail "geny $version does not exist. The list is at https://github.com/genyard/cli/releases"
    fi
    cat "$work/error" >&2
    fail "The download of $url failed."
  fi
}

download_binary() {
  url=$base/download/v$version/$file
  if [ -t 2 ]; then
    progress=--progress-bar
  else
    progress=-sS
  fi
  if ! curl -q -fL "$progress" -o "$work/$file" "$url"; then
    fail "The download of $url failed."
  fi
}

check_sum() {
  expected=
  while read -r sum name || [ -n "$sum" ]; do
    if [ "${name#\*}" = "$file" ]; then
      expected=$sum
    fi
  done <"$work/SHA256SUMS"

  if [ "$sha_tool" = sha256sum ]; then
    got=$(sha256sum <"$work/$file") || fail "sha256sum could not read $file."
  else
    got=$(shasum -a 256 <"$work/$file") || fail "shasum could not read $file."
  fi
  got=${got%% *}

  if [ "$expected" != "$got" ]; then
    rm -f "$work/$file"
    fail "The sha256 of $file is wrong." \
      "  expected: ${expected:-no line for $file in SHA256SUMS}" \
      "  got:      $got"
  fi
}

install_binary() {
  made_dir=
  parent=$dir
  while [ -n "$parent" ] && [ ! -d "$parent" ]; do
    made_dir=$parent
    parent=${parent%/*}
  done
  if [ -d "$target" ]; then
    fail "$target is a directory. Remove it, or set GENYARD_INSTALL_DIR to a different directory."
  fi
  mkdir -p "$dir" || fail
  staged=$(mktemp "$dir/.geny.XXXXXX") || fail
  gzip -dc "$work/$file" >"$staged" || fail
  chmod 755 "$staged" || fail
  # The shell runs an empty file as an empty script, which exits with 0. Thus --version alone does not find an empty binary.
  if [ ! -s "$staged" ]; then
    fail "geny $version does not start on this machine. Its binary is empty."
  fi

  status=0
  output=$("$staged" --version 2>&1) || status=$?
  if [ "$status" -ne 0 ]; then
    warn "geny $version does not start on this machine."
    if [ -n "$output" ]; then
      warn "$output"
    fi
    fail "Exit status: $status"
  fi

  mv -f "$staged" "$target" || fail
  staged=
  installed=1
}

# A start file that cannot be written is not a failure: geny is installed, and the text tells the user what to add.
add_path_line() {
  if [ -f "$1" ] && grep -Fqx "$path_line" "$1"; then
    return 0
  fi
  separator=
  if [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ]; then
    separator='\n'
  fi
  printf '%b# genyard\n%s\n' "$separator" "$path_line" 2>/dev/null >>"$1"
}

update_path() {
  search_path=$PATH
  case ":$PATH:" in
    *":$dir:"*) return ;;
  esac

  if [ -n "$default_dir" ]; then
    path_line="export PATH=\"\$HOME/.local/bin:\$PATH\""
  else
    case $dir in
      # A shell expands these characters in double quotes, so the start file would get a different directory.
      *[\"\$\`\\]*) path_line="export PATH='$(printf '%s' "$dir" | sed "s/'/'\\\\''/g")':\"\$PATH\"" ;;
      *) path_line="export PATH=\"$dir:\$PATH\"" ;;
    esac
  fi

  start_file=
  if [ "${GENYARD_INSTALL_NO_MODIFY_PATH:-}" != 1 ] && [ -n "${HOME:-}" ]; then
    shell=${SHELL:-}
    case ${shell##*/} in
      zsh) start_file=${ZDOTDIR:-$HOME}/.zshrc ;;
      bash)
        if [ "$os" = darwin ]; then
          start_file=$HOME/.bash_profile
        else
          start_file=$HOME/.bashrc
        fi
        ;;
    esac
  fi

  if [ -n "$start_file" ] && add_path_line "$start_file"; then
    search_path=$dir:$PATH
    say "Added $dir to the PATH in $start_file. Open a new terminal, or run this line now:" "  $path_line"
  else
    say "$dir is not in the PATH. Add this line to the start file of your shell:" "  $path_line"
  fi
}

# The search uses the PATH of the next shell, so a start file that the run changed gives no warning.
check_other_geny() {
  found=$(
    PATH=$search_path
    command -v geny
  ) || return 0
  if [ -z "$found" ] || [ "$found" = "$target" ]; then
    return 0
  fi
  # shellcheck disable=SC3013 # dash, busybox ash, bash, and zsh all have -ef, and a link to the installed geny must get no warning.
  if [ "$found" -ef "$target" ]; then
    return 0
  fi
  warn "Warning: a different geny comes first in the PATH: $found. Your shell runs that file. Remove it, or put $dir before it in the PATH."
}

main() {
  set -eu
  # The cleanup removes only the paths of this run, so a variable with the same name in the environment must not reach it.
  work=''
  staged=''
  made_dir=''
  installed=''
  target=''
  trap cleanup EXIT
  trap 'exit 1' HUP INT TERM

  read_variables
  check_tools
  select_file "$(uname -s)" "$(uname -m)" ""
  find_version
  work=$(mktemp -d) || fail
  download_sums
  download_binary
  check_sum
  install_binary

  say "geny $version is installed: $target"
  update_path
  check_other_geny
  say "" \
    "Next steps:" \
    "  geny login           Sign in to Genyard." \
    "  geny skill install   Give the Genyard skill to your agent."
}

main
