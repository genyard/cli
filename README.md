# Genyard CLI

`geny` is the command-line tool of [Genyard](https://genyard.ai). It generates images, video, and speech from your terminal, your scripts, and your agent.

To use `geny`, you need a Genyard account.

## Install

Linux and macOS:

```sh
curl -fsSL https://genyard.ai/install.sh | sh
```

Windows, in PowerShell:

```powershell
irm https://genyard.ai/install.ps1 | iex
```

Windows, in a different shell such as `cmd` or Git Bash:

```sh
powershell -NoProfile -Command "irm https://genyard.ai/install.ps1 | iex"
```

The script installs one file, and it needs no administrator rights:

- Linux and macOS: `~/.local/bin/geny`
- Windows: `%USERPROFILE%\.local\bin\geny.exe`

`geny` is one binary. It needs no runtime such as Node. The script checks the SHA-256 of the download before it installs the file.

The script adds the directory to your `PATH`: in the start file of zsh or bash, or in the user `PATH` on Windows. For a different shell, the script prints the line to add. Open a new terminal, and make sure that `geny` starts:

```sh
geny --version
```

You can read each script before you run it: [`install.sh`](install.sh) and [`install.ps1`](install.ps1).

## Systems

| System | CPU |
| --- | --- |
| Linux, with glibc or musl | x64, arm64 |
| macOS | x64 (Intel), arm64 (Apple silicon) |
| Windows | x64, arm64 |

- Linux and macOS: the script needs `curl`, `gzip`, and `sha256sum` or `shasum`.
- Alpine Linux: run `apk add curl libgcc libstdc++` first.
- Windows: the script needs Windows PowerShell 5.1 or PowerShell 7. A 32-bit Windows has no binary.
- WSL is Linux. Use the command for Linux.

## Install options

The scripts read three variables. Each one is optional.

| Variable | Effect |
| --- | --- |
| `GENYARD_INSTALL_VERSION` | Install this CLI version, for example `0.1.0`. Default: the newest CLI version. |
| `GENYARD_INSTALL_DIR` | Install `geny` in this directory. Give an absolute path. |
| `GENYARD_INSTALL_NO_MODIFY_PATH` | With the value `1`, the script does not change your `PATH`. |

Linux and macOS:

```sh
curl -fsSL https://genyard.ai/install.sh | GENYARD_INSTALL_VERSION=0.1.0 sh
```

Windows:

```powershell
$env:GENYARD_INSTALL_VERSION = '0.1.0'; irm https://genyard.ai/install.ps1 | iex
```

The list of the CLI versions, with the changes of each one: https://github.com/genyard/cli/releases

## Verify a download

The install script and `geny upgrade` compare the SHA-256 of the download with the file `SHA256SUMS`. This finds a damaged download. But `SHA256SUMS` is in the same GitHub Release as the binaries, so it does not prove where a file comes from.

`geny upgrade` also checks a signature. Each binary and `SHA256SUMS` has a file `<file>.sig` in the GitHub Release. Our key signs these files, and each `geny` holds the public part of the key. When the signature is not there or not correct, `geny upgrade` does not change your `geny`. The install script does not check the signature.

GitHub signs each GitHub Release of this repo with a release attestation. The attestation holds the tag and the SHA-256 of each file that we publish: the 8 binaries, `install.sh`, `install.ps1`, `SHA256SUMS`, and the signature files. The source code archives that GitHub adds to each GitHub Release are not in the attestation, so they do not verify. The GitHub Releases of this repo are immutable: after a GitHub Release is public, nobody can change its files or move its tag.

To verify a file, you need the GitHub CLI (`gh`) version 2.93.0 or later, signed in with a GitHub account. An older version can send your GitHub token to a different server. `gh --version` shows the version. Download the file, and then verify it with its CLI version:

```sh
gh release download v0.3.7 -R genyard/cli -p geny-linux-x64.gz
gh release verify-asset v0.3.7 geny-linux-x64.gz -R genyard/cli
```

The command prints `Verification succeeded!` and exits with 0, or it exits with 1. The same command verifies `install.sh`, `install.ps1`, and `SHA256SUMS`. Verify the `.gz` or `.exe.gz` file before you unpack it. The installed `geny` is the unpacked file, so the command cannot verify it.

A pass proves that the content of the file is equal to one of the files of the GitHub Release `v<CLI version>` of `genyard/cli`. When the content is equal to none of these files, for example a changed copy from a mirror, a cache, or a different site, the command fails. The command does not compare the file name, so make sure that the file is the binary for your system. A pass does not prove which build made the file, or that the file is safe.

## Sign in

```sh
geny login
```

`geny login` prints the address of a page and a code. Open the page in your browser and confirm the code. There you sign in and select your Organization. Then `geny whoami` shows the Member and the Organization of the session.

A system with no browser, such as a server or a CI job, uses an API key. Make an API key on the API keys page of your Organization in the [Studio](https://studio.genyard.ai), and set it as `GENYARD_API_KEY`.

## Commands

This README lists no command. `geny` holds the reference of its own CLI version:

| Command | What it shows |
| --- | --- |
| `geny --help` | The commands, the flags, the variables, and the exit codes |
| `geny <command> --help` | The commands of one group |
| `geny schema --help` | How to print the JSON Schema of a document |
| `geny models --help` | How to show the Models and their tasks, and the Inputs and the Settings of a Model |

## Use `geny` from an agent

```sh
geny skill install
```

The command writes the Genyard skill, which teaches an agent to use `geny`. It writes two copies:

- `~/.agents/skills/genyard`, for Codex, Cursor, Gemini CLI, and other agent harnesses
- `~/.claude/skills/genyard`, for Claude Code

The command needs no sign-in and no network. It replaces a Genyard skill that is in these directories, together with each change that you made to it. Each CLI version holds its own skill, so run the command after each upgrade.

## Upgrade

```sh
geny upgrade
geny skill install
```

`geny upgrade` replaces `geny` with the newest CLI version. It checks the signature and the SHA-256 of the download, and it needs no sign-in.

- `geny` does not look for a new CLI version, and it prints no notice about one.
- Each CLI version is `0.x`. A new CLI version can change a command, a flag, or an output format.
- When the Genyard API no longer accepts your CLI version, `geny` stops with a message that names `geny upgrade`.
- To install a given CLI version, also an older one, use the install command with `GENYARD_INSTALL_VERSION`.
- When `geny upgrade` fails, the installed `geny` does not change. The install command repairs each such failure. On Windows, if the command cannot put the old `geny.exe` back, its message gives the path of the old file. Rename that file to `geny.exe`.
- On Windows, the file `geny.exe.old` stays beside `geny.exe` until the next upgrade. You can delete it. When a `geny` that runs keeps that file open, the next file is `geny.exe.1.old`, then `geny.exe.2.old`.

## Remove

`geny` has no command that removes it. Do these steps:

1. Run `geny logout`. It ends the session.
2. Delete the binary: `~/.local/bin/geny`. On Windows, delete `geny.exe` and each `geny.exe.old` and `geny.exe.<number>.old` file in `%USERPROFILE%\.local\bin`. If you installed with `GENYARD_INSTALL_DIR`, the files are in that directory.
3. Delete the session and the cache: `~/.config/genyard` and `~/.cache/genyard`. On Windows, delete `%LOCALAPPDATA%\genyard`. If you set `XDG_CONFIG_HOME` or `XDG_CACHE_HOME`, the directory `genyard` is in those directories.
4. Delete the skill: `~/.claude/skills/genyard` and `~/.agents/skills/genyard`.
5. Optional, when no other program uses the install directory: remove the line `# genyard` and the `export PATH` line below it from the start file of your shell (`~/.zshrc`, `~/.bashrc`, or `~/.bash_profile`; if you set `ZDOTDIR`, `$ZDOTDIR/.zshrc`). On Windows, remove the directory from the user `PATH`.

## If the install fails

A failure prints its cause. Its last lines are `geny was not installed.` or `The installed geny did not change.`, and then the address of this page. A second run of the install command is always safe: it installs `geny` from the start, so it also repairs a damaged install.

Known causes:

- **Alpine Linux, and a library is missing.** Run `apk add libgcc libstdc++`, and then the install command.
- **Git Bash on Windows.** `install.sh` installs nothing there. Use the command for a different shell from [Install](#install).
- **No binary for your system.** `geny` runs on Linux, macOS, and Windows, with an x64 or an arm64 CPU.
- **An x64 CPU that has no AVX.** Such a CPU can stop `geny`. No binary exists for it.
- **The system stops `geny`.** The binaries of `geny` have no Apple notarization and no Windows code-signing certificate, so Windows Smart App Control, an antivirus, or a rule of a managed machine can stop `geny`. If this occurs, send us the message that the system shows: see [Help](#help).
- **macOS, and you downloaded the binary with a browser.** macOS holds a file that comes from a browser. Use the install command. As an alternative, run `xattr -d com.apple.quarantine <path of geny>` before the first start.

## Data

The install scripts and `geny` send no usage data and no failure report. Each request to the Genyard API holds the CLI version.

## Help

Send an email to hello@genyard.ai. Give:

- The full output of the command that failed. `geny` and the scripts write no log file, so the output is the only record.
- Your system and its CPU.
- The output of `geny --version`, when `geny` starts.

Remove each API key from the text before you send it.

This repo accepts no issues and no pull requests.

## Licence

[MIT](LICENSE)
