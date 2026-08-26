# btx (Build Tool Extended)

A lightweight wrapper around Maven CLIs to simplify building, running, testing, and installing single-project or
multi-directory collections of Java artifacts.

## Why use `btx`?

- Thin wrapper that always runs `mvn clean …`, with optional test skipping and artifact collection/archiving.
- Works across single-project directories and sets of directories (`-g` / `--group`), including parallel jobs, without
  shell loops.
- Provides convenient predefined options while still respecting Maven conventions and artifacts.

## Requirements

- `mvn` (Apache Maven) or Maven Wrapper (`./mvnw`, set `BTX_MVN=./mvnw`)
- `java` (required only when running the produced JAR via `btx run`)
- `tar` (required only when creating `.tar` or `.tar.gz` archives)
- `zip` (required only when creating `.zip` archives)
- `rar` (required only when creating `.rar` archives)
- Bash 3.2+ (macOS ships 3.2; Linux distributions usually ship newer)

`btx` itself is a Bash script (`#!/usr/bin/env bash`). You can invoke it from zsh, sh, fish, or any other login shell;
the shebang still runs it under Bash. Auto-completion is provided for Bash and zsh.

Make sure each executable is available on your `PATH` before installing `btx`.
Tested on Linux and macOS.
Note: `rar` is not installed by default on many systems; install it via your package manager if you want `--rar`.

## Configuration (optional)

Override tool paths when needed (useful for `./mvnw` or custom Java installs):

| Variable   | Purpose                        |
|------------|--------------------------------|
| `BTX_MVN`  | Maven command or absolute path |
| `BTX_JAVA` | Java command or absolute path  |
| `BTX_TAR`  | Tar command or absolute path   |
| `BTX_ZIP`  | Zip command or absolute path   |
| `BTX_RAR`  | Rar command or absolute path   |

Example:

```sh
BTX_MVN=./mvnw btx build
```

## Installation

### Quick install

```sh
curl -fsSL https://raw.githubusercontent.com/ErfanDavoodiNasr/btx/master/install.sh | bash
```

What this script does:

- Detects the OS (macOS or Linux).
- Uses curl or wget to download installer files.
- Downloads `btx`, `_btx`, and `btx-completion.bash` from GitHub.
- Installs `btx` into `~/.local/bin` (or `BTX_INSTALL_DIR`).
- Updates your shell rc file to include the install dir on `PATH`.
- Enables bash and zsh completion.

When run interactively, the installer launches a new shell so PATH and completion changes take effect right away.

### Manual installation (from this repo)

1. Make the script executable:

   ```sh
   chmod +x btx
   ```

2. Move it onto a directory that sits on your `PATH`, for example:

   ```sh
   sudo install -m 755 btx /usr/local/bin/btx
   ```

   On Apple Silicon macOS, Homebrew typically uses `/opt/homebrew/bin`:

   ```sh
   sudo install -m 755 btx /opt/homebrew/bin/btx
   ```

   Or install to a user-local bin directory:

   ```sh
   mkdir -p ~/bin
   install -m 755 btx ~/bin/btx
   ```

3. Verify installation:

   ```sh
   which btx
   btx -h
   ```

   The help summary should now print the command list and options (see below).

## Usage

```
btx <command> [options] [args]
```

Run `btx -h` or `btx --help` for the same summary when you forget the supported commands.

### Commands

| Command   | Description                                                                           |
|-----------|---------------------------------------------------------------------------------------|
| `build`   | `mvn clean package`; packages the main artifact after running tests (unless `-st`).   |
| `run`     | `mvn clean package` then `java -jar <artifact>`; extra args are forwarded to the JAR. |
| `test`    | `mvn clean test`; useful when you only want the verification phase.                   |
| `install` | `mvn clean install`; installs artifacts into your local Maven repository.             |
| `clean`   | `mvn clean`; removes `target/` (and other build output) to free disk space.           |

### Options

| Option                     | Description                                                                                                                                                                                                                                                       |
|----------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `-st`, `--skip-tests`      | Skip tests for `build`, `run`, and `install` (not valid for `test` or `clean`).                                                                                                                                                                                   |
| `-g`, `--group`            | Run the command on every Maven project under the given directories (positional args; default: current directory). Works with `build`, `run`, `test`, `install`, and `clean`.                                                                                      |
| `-t`, `--target-dir <dir>` | Look for built JARs in `<dir>` (default: `target/`).                                                                                                                                                                                                              |
| `-o`, `--out <dir>`        | Move the built JAR (first non-test, non-sources artifact found in `target/` or the directory set with `--target-dir`) into `<dir>`, overwriting any existing file with the same name; fails if only auxiliary artifacts exist; directories are created as needed. |
| `--tar`                    | Produce a `.tar` archive; stored in the JAR directory (default `target/`) unless `--out` is provided (the JAR stays where it was built).                                                                                                                          |
| `--tar-gz`                 | Produce a `.tar.gz` archive; stored in the JAR directory (default `target/`) unless `--out` is provided (the JAR stays where it was built).                                                                                                                       |
| `--zip`                    | Produce a `.zip` archive; stored in the JAR directory (default `target/`) unless `--out` is provided (the JAR stays where it was built).                                                                                                                          |
| `--rar`                    | Produce a `.rar` archive; stored in the JAR directory (default `target/`) unless `--out` is provided (the JAR stays where it was built).                                                                                                                          |
| `-j`, `--jobs <n>`         | Run group mode in parallel with up to `<n>` jobs (requires `-g`; implies `--skip-tests` except for `test`/`clean`).                                                                                                                                               |
| `-h`, `--help`             | Show help text and exit.                                                                                                                                                                                                                                          |
| `--`                       | Marks the end of option parsing; any following arguments are passed directly to the command's argument list.                                                                                                                                                      |

### Behavior notes

- Every Maven invocation starts with `clean` (`mvn clean …`). There is no `--no-clean` mode.
- Commands that target a single project require a `pom.xml` in the current directory.
- `run` passes any trailing arguments to the `java -jar` invocation (use `--` when your args start with `-`). In group
  mode (`-g`), positional args are directory roots — JAR args are not forwarded.
- `-g` / `--group` reuses the chosen command for every directory containing a `pom.xml` that `find` discovers; in
  multi-module roots this may skip the reactor order, so prefer `btx build` from the root for multi-module coordination.
- `--jobs` requires `-g` and automatically skips tests (except when the command is `test` or `clean`).
- `--tar`, `--tar-gz`, `--zip`, and `--rar` only work when the build outputs a JAR in `target/` (or the directory set
  with `--target-dir`); `pom` packaging or artifact-less modules will simply fail to produce a file.
- `--tar` creates `<artifact-name>.tar`, `--tar-gz` creates `<artifact-name>.tar.gz`, `--zip` creates
  `<artifact-name>.zip`, and `--rar` creates `<artifact-name>.rar` using the JAR basename (includes the version).
- With `--out` and an archive option together, the archive is written into `<dir>`; without `--out`, it stays in the
  JAR directory (default `target/`).

## Auto-completion (optional but helpful)

If you used the quick installer, completion is already configured. Use the steps below only if you are installing
manually.

### Bash

```sh
# Temporarily enable completion
source /path/to/btx-completion.bash

# System-wide (requires root)
sudo cp btx-completion.bash /etc/bash_completion.d/btx
```

On macOS with Homebrew bash-completion:

```sh
# Intel macOS
sudo cp btx-completion.bash /usr/local/etc/bash_completion.d/btx

# Apple Silicon macOS
sudo cp btx-completion.bash /opt/homebrew/etc/bash_completion.d/btx
```

### Zsh

```sh
mkdir -p ~/.zsh/completions
cp _btx ~/.zsh/completions/

# Add to ~/.zshrc if not already present
fpath=(~/.zsh/completions $fpath)
autoload -Uz compinit && compinit
```

Restart or reload your shell for completion scripts to take effect.

## Examples

- Build and move the JAR into a shared `dist` folder:

  ```sh
  btx build -o ./dist
  ```

- Build and create `target/<artifact>.tar`:

  ```sh
  btx build --tar
  ```

- Build and create `target/<artifact>.tar.gz`:

  ```sh
  btx build --tar-gz
  ```

- Build and create `./release/<artifact>.tar.gz`:

  ```sh
  btx build --out ./release --tar-gz
  ```

- Use a custom JAR output directory (e.g., `output/`) instead of `target/`:

  ```sh
  btx build --target-dir ./output --zip
  ```

- Build several roots into `./release`:

  ```sh
  btx build -g ./services ./libs --out ./release --tar-gz
  ```

- Test every project under `./services`:

  ```sh
  btx test -g ./services
  ```

- Wipe build output for every project under `./services` (frees disk space):

  ```sh
  btx clean -g ./services
  ```

- Install every project under `./libs` with 4 parallel jobs:

  ```sh
  btx install -g ./libs -j 4
  ```

- Run a billing microservice without running tests:

  ```sh
  cd ./services/billing
  btx run -st
  ```

- Pass arguments to the JAR (use `--` before flags):

  ```sh
  btx run -- --spring.profiles.active=dev --server.port=8081
  ```

- Handle directory names that start with `-` by stopping option parsing:

  ```sh
  btx build -g -- ./-legacy ./-experimental --out ./release --tar-gz
  ```

- Build a multi-module reactor root once instead of scanning every module:

  ```sh
  cd ./platform
  btx build
  ```

- Use Maven Wrapper if the project provides it:

  ```sh
  BTX_MVN=./mvnw btx build
  ```

- Build and create a zip archive:

  ```sh
  btx build --zip
  ```

- Build and create a rar archive into a release folder:

  ```sh
  btx build --out ./release --rar
  ```
