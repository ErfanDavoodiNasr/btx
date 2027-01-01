# btx (Build Tool Extended)

A lightweight Bash wrapper around Maven CLIs to simplify building, running, testing, and installing single-project or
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

Pin a release tag for reproducibility (recommended over mutable `master`):

```sh
curl -fsSL https://raw.githubusercontent.com/ErfanDavoodiNasr/btx/master/install.sh | BTX_VERSION=v1.3.0 bash
```

What this script does:

- Detects the OS (macOS or Linux).
- Uses curl or wget to download installer files.
- Downloads `btx`, `_btx`, and `btx-completion.bash` from a GitHub ref (latest release tag when discoverable, else `master`; override with `BTX_VERSION` / `BTX_REF`).
- Installs `btx` into `~/.local/bin` (or `BTX_INSTALL_DIR`) via an atomic-ish replace (`btx.new.$$` → `btx`).
- Updates your shell rc file inside a managed `# >>> btx >>>` … `# <<< btx <<<` block (idempotent; safe to re-run).
- Enables bash and zsh completion for the active login shell.
- Does **not** auto-exec a new shell unless you set `BTX_RESTART_SHELL=1`.

Update from the terminal to the latest GitHub release:

```sh
btx update
```

Remove btx, its installed completions, and installer-managed shell configuration:

```sh
btx remove
# or
btx uninstall
```

`remove` prints a short goodbye after cleanup. It keeps unrelated files in the install directory and other shell configuration intact.

Supply-chain note: `curl | bash` trusts GitHub HTTPS. Pinning a tag improves reproducibility. Fetching a checksum from the same mutable origin is not an independent trust anchor.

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
   btx --version
   btx doctor
   ```

## Usage

```
btx <command> [options] [args]
```

Run `btx -h` or `btx --help` for the same summary when you forget the supported commands.

### Commands

| Command     | Description |
|-------------|-------------|
| `build`     | `mvn clean package`; packages the main artifact after running tests (unless `-st`). |
| `run`       | Run the application. By default btx packages and runs an executable JAR; Spring Boot with no app args uses `spring-boot:run` when there is one main class. Use `--main` to select a Java source file. |
| `test`      | `mvn clean test`; useful when you only want the verification phase. |
| `install`   | `mvn clean install`; installs artifacts into your local Maven repository. |
| `clean`     | `mvn clean`; removes `target/` (and other build output) to free disk space. |
| `doctor`    | Print btx/Bash/OS and tool availability (Maven, Java, tar, zip, rar). |
| `update`    | Run the official installer and update the current user-local installation from the latest GitHub release. |
| `remove`    | Remove btx, its installed completions, and installer-managed shell rc blocks; prints a goodbye. Alias: `uninstall`. |

### Options

| Option                     | Description |
|----------------------------|-------------|
| `-st`, `--skip-tests`      | Skip tests for `build`, `run`, and `install` via `-DskipTests` (tests still compile; not valid for `test` or `clean`). |
| `-g`, `--group`            | Run the command on every Maven project under the given directories (positional args; default: current directory). Works with `build`, `run`, `test`, `install`, and `clean`. Duplicate physical projects (overlapping roots/symlinks) are deduplicated. |
| `-t`, `--target-dir <dir>` | Look for built JARs in `<dir>` (default: `target/`). |
| `--main <file.java>`       | Run the Java main class declared by this source file. btx finds the nearest `pom.xml`, builds that project, and launches the selected class with Maven runtime dependencies. |
| `-p`, `--port <port>`      | Pass `--server.port=<port>` to the application for this run (valid range: 1–65535). Spring Boot uses it to override configured ports without editing config files. Not available with group mode. |
| `-o`, `--out <dir>`        | Move the built JAR into `<dir>`. Single-project mode overwrites same-named files. **Group mode refuses collisions** (same basename from two projects). Fails if only auxiliary artifacts exist or if multiple primary JARs are ambiguous. |
| `--tar`                    | Produce a `.tar` archive; stored in the JAR directory (default `target/`) unless `--out` is provided (the JAR stays where it was built). |
| `--tar-gz`                 | Produce a `.tar.gz` archive; stored in the JAR directory (default `target/`) unless `--out` is provided. |
| `--zip`                    | Produce a `.zip` archive; stored in the JAR directory (default `target/`) unless `--out` is provided. |
| `--rar`                    | Produce a `.rar` archive; stored in the JAR directory (default `target/`) unless `--out` is provided. |
| `-j`, `--jobs <n>`         | Run group mode in parallel with up to `<n>` jobs (requires `-g`; implies `--skip-tests` except for `test`/`clean`). |
| `-h`, `--help`             | Show help text and exit. |
| `-V`, `--version`          | Show btx version and exit. |
| `--`                       | Marks the end of option parsing; any following arguments are passed directly to the command's argument list. |

### Behavior notes

- Build, test, install, and normal run invocations start with `clean` (`mvn clean …`). Runtime dependency lookup for `run --main` uses a separate Maven goal. There is no `--no-clean` mode.
- Commands that target a single project require a `pom.xml` in the current directory. `run --main` finds the nearest `pom.xml` above the supplied Java file and builds that reactor module with its dependencies when applicable.
- `run` passes trailing arguments to the launched application (use `--` when your args start with `-`). In group mode (`-g`), positional args are directory roots — application args are not forwarded.
- `run --port 1010` and `run -p 1010` pass `--server.port=1010` as the final Spring Boot application argument. The project’s properties/YAML files are not modified. Do not combine this option with an application `--server.port` argument.
- `run --main src/main/java/com/example/App.java` selects that source's package and class name, then runs the compiled class with the project's runtime dependencies. This works when several Java files define a `main()` method.
- Spring Boot is detected via `<artifactId>spring-boot-maven-plugin</artifactId>` or `<artifactId>spring-boot-starter-parent</artifactId>` (comments alone do not count).
- `-g` / `--group` reuses the chosen command for every directory containing a `pom.xml` that `find` discovers (`target/` and `.git/` pruned). In multi-module roots this does **not** preserve Maven reactor order — prefer `btx build` from the reactor root for coordinated builds.
- `--jobs` requires `-g` and automatically skips tests (except when the command is `test` or `clean`). Interrupted group runs attempt to stop tracked jobs (`SIGINT`/`SIGTERM`).
- Artifact selection ignores `*-sources`, `*-javadoc`, `*-tests`, `*-test`, `*-original`, and `*-plain` JARs. If more than one primary candidate remains, btx fails instead of guessing.
- `--tar` / `--tar-gz` / `--zip` / `--rar` only work when a primary JAR exists in `target/` (or `--target-dir`).
- With `--out` and an archive option together, the archive is written into `<dir>`; without `--out`, it stays in the JAR directory.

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

- Select a Java entry point in a project with several application classes:

  ```sh
  btx run --main src/main/java/com/example/Main.java -st -- --profile=dev
  ```

- Run a Spring Boot app on a one-off port without changing its properties/YAML files:

  ```sh
  btx run --port 1010
  # or: btx run -p 1010
  ```

- Pass arguments to the JAR (use `--` before flags):

  ```sh
  btx run -- --spring.profiles.active=dev --server.port=8081
  ```

- Handle directory names that start with `-` by stopping option parsing:

  ```sh
  btx build -g -st -- ./-legacy ./-experimental --out ./release --tar-gz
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

- Diagnose the local toolchain:

  ```sh
  btx doctor
  ```

## Development / tests

```sh
bash tests/run.sh          # hermetic suite (fake mvn/java/tar/zip/rar)
bash tests/run.sh parallel # run one case by name filter
```

CI runs ShellCheck, hermetic tests on Ubuntu + macOS, Bash 3.2 via `bash:3.2`, real Maven fixtures, a live Spring Boot port override check, and hermetic `update`/`remove` command tests.
