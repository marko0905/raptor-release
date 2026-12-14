# Raptor

Raptor is a small inference engine for local large language models on Macs with Apple silicon. It serves a model
through an OpenAI-compatible API (chat completions, streaming, structured outputs, tool calls) to agentic tools,
and it has a web UI. It streams the experts of a mixture-of-experts model from the SSD, so a 35B model runs on a
Mac with 16 GB of memory.

This repository holds only the releases, the installer (`install.sh`) and this file. The source code is not public.

Status: pre-release. Versions before 0.5.0 are test versions. They can change in ways that are not compatible.

## Platforms

| OS | CPU | Release file |
|---|---|---|
| macOS 14 or later | Apple silicon (arm64) | `raptor-aarch64-macos.zip` (`Raptor.app`) |

Intel Macs, Linux and Windows are not supported (Raptor uses Metal).

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/marko0905/raptor-release/main/install.sh | sh
```

The installer:

1. Finds the newest release in this repository.
2. Downloads `raptor-aarch64-macos.zip`, `SHA256SUMS` and `SHA256SUMS.sig`.
3. Checks the signature of `SHA256SUMS` with `ssh-keygen` and the Raptor release key (see below).
   A bad or missing signature stops the installation.
4. Checks the SHA-256 of the zip.
5. Unpacks `Raptor.app` and checks its code signature and its version.
6. Puts `Raptor.app` into `/Applications` (or `~/Applications` when you cannot write `/Applications`).
   An old `Raptor.app` is replaced only when the new one is complete.
7. Links the `raptor` command: `~/.local/bin/raptor` → `Raptor.app/Contents/MacOS/raptor`.
   It does not use `sudo`.
8. If `~/.local/bin` is not on your `PATH`, it adds this line to the start file of your login shell:
   `export PATH="$HOME/.local/bin:$PATH"`. The file is `~/.zshrc` for zsh, `~/.bash_profile` for bash
   (or `~/.bash_login` / `~/.profile` when one of them exists and `~/.bash_profile` does not),
   `~/.config/fish/conf.d/raptor.fish` for fish, and `~/.profile` for other shells. A comment line above it
   says that the installer added it. A second install does not add it again.

The installer does not run as root. Options (environment variables):

| Variable | Effect |
|---|---|
| `RAPTOR_VERSION=0.1.0` | Install this version, not the newest |
| `RAPTOR_APP_DIR=/path` | Put `Raptor.app` into this dir |
| `RAPTOR_INSTALL_DIR=/path/bin` | Put the `raptor` link into this dir, not `~/.local/bin` |
| `RAPTOR_NO_MODIFY_PATH=1` | Change no shell start file; only print the line to add |

Install only with the installer or `raptor update`. The app has an ad-hoc code signature and is not notarized:
macOS blocks a copy that a browser downloaded.

## First start

Start Raptor from Spotlight or from the Applications folder. Its icon shows in the menu bar; the menu starts
and stops the server, loads a model and opens the web dashboard (`http://127.0.0.1:8080/`). If the icon does
not show, allow Raptor in System Settings → Menu Bar. In a terminal, `raptor serve` starts the server and
`raptor help` lists the commands.

Models are not part of the release. Put them into `~/.raptor/models/`.

## Update

```sh
raptor update --check   # is there a newer release?
raptor update           # download, check and install it
```

`raptor update` does the same checks as `install.sh` (signature with the Raptor release key built into the
app, SHA-256, code signature, version) and then replaces `Raptor.app` in its folder. On any error the old app
stays. If the app's folder is not writable for you, it prints the `install.sh` command instead.

The menu-bar app checks for a new release once at start and then once a day. When there is one, the menu
shows **Update to X.Y.Z…**. Raptor never downloads or installs an update by itself: click the item to download
and check it, then **Restart to Update**. A running app keeps the old version until it starts again.

## Uninstall

```sh
rm -rf /Applications/Raptor.app     # or ~/Applications/Raptor.app
rm ~/.local/bin/raptor              # the link (or $RAPTOR_INSTALL_DIR/raptor)
rm -rf ~/.raptor                    # models, settings and logs: only if you want to delete the models too
```

If the installer added the `PATH` line, remove it and the comment line above it from your shell start file.

## Check a download by hand

Each release has `raptor-aarch64-macos.zip`, `SHA256SUMS` and `SHA256SUMS.sig`. The signature is an SSH signature
(`ssh-keygen -Y sign`, namespace `raptor-release`) of `SHA256SUMS`.

The Raptor release key:

```
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHWJEz3Op+hSoRw1cm8OG4p3SnodsDO4KgOWkX35PEa1 raptor-release
```

Fingerprint: `SHA256:VjGuUF3UqKuUo4fPetfi2L9UfTZ4ULunHSKNgsDBJOk`

In the dir with the downloaded files:

```sh
echo 'raptor-release namespaces="raptor-release" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHWJEz3Op+hSoRw1cm8OG4p3SnodsDO4KgOWkX35PEa1' > allowed_signers
ssh-keygen -Y verify -f allowed_signers -I raptor-release -n raptor-release -s SHA256SUMS.sig < SHA256SUMS
grep ' raptor-aarch64-macos.zip$' SHA256SUMS | shasum -a 256 -c -
```

The first command must print `Good "raptor-release" signature`. The second must print `OK`.
