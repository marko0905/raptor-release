# Raptor

Raptor is an inference engine for local large language models on Macs with Apple silicon, written in Zig and Metal.
It serves one model through an OpenAI-compatible API (chat completions with streaming, structured outputs and tool
calls) to coding agents such as Merlin, OpenCode and Pi, and it has a web dashboard and a menu-bar app.

Raptor runs mixture-of-experts (MoE) models that are larger than the Mac's memory. Only the dense weights, the KV
cache and an expert cache stay in RAM; the other experts are read from the SSD when the router picks them. With
the default 10 GB memory budget, Qwen3.6-35B-A3B (20.4 GB of 4-bit weights) runs on a Mac with 16 GB of memory.

This repository holds only the releases, the installer (`install.sh`) and this file. The source code is not public.

Status: pre-release. Versions before 0.5.0 are test versions. They can change in ways that are not compatible.

## Requirements

| Item | Requirement |
|---|---|
| OS | macOS 14 or later |
| CPU | Apple silicon (arm64). Intel Macs, Linux and Windows are not supported (Raptor uses Metal). |
| Memory | 16 GB or more. Raptor uses at most the `--mem` budget (default 10 GB). |
| Disk | Per model: the download + the repacked experts (see Models), plus 2 GB free. An SSD is required; the expert reads come from it at run time. |
| Release file | `raptor-aarch64-macos.zip` (`Raptor.app`, ad-hoc code signature, not notarized) |

## Models

Raptor runs the models of its built-in recipes. The dashboard lists the ones that are not on the Mac and
downloads them.

| Model | Hugging Face repo | Download | Repacked experts | Decode (measured) |
|---|---|---|---|---|
| Qwen3.6-35B-A3B-4bit (default) | `mlx-community/Qwen3.6-35B-A3B-4bit` + drafter `incoai/Qwen3.6-35B-A3B-DFlash2` | 21.5 GB | 19.5 GB | 21–25 tok/s, warm agent turn TTFT 2.3 s, peak 8.4 GB |
| Inkling-2-Mini-4bit | `mlx-community/Inkling-2-Mini-4bit` | 17.3 GB | 16.7 GB | 8.4–12.5 tok/s, peak 8.5 GB |

Measured on a Mac mini M1 with 16 GB, 10 GB budget, 32K context. A Mac with more memory bandwidth decodes faster.
On a MacBook Pro M2 Pro with 16 GB (same settings), Qwen decodes at 28.4–34.6 tok/s (Raptor 0.2.2,
medians of 3 prompts). With Raptor 0.2.0, the prefill of an 8K-token prompt runs at 668 tok/s, and the warm agent turn TTFT is 2.2–2.9 s (median). Inkling is not measured on the
M2 Pro yet.

Raptor detects the chip and uses a built-in profile for the M1 and the M2 Pro. On other chips, run `raptor tune` once
(see Commands); without it, Raptor uses the M1 values.
Formats: MLX safetensors, 4-bit (Qwen affine, Inkling NVFP4 + MXFP8 experts). Other models do not load.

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
macOS blocks a copy that a browser downloaded (quarantine). The installer downloads with curl, which sets no
quarantine flag.

## First start

Start Raptor from Spotlight or from the Applications folder. Raptor has no Dock icon: it lives in the menu bar. If
the icon does not show, allow Raptor in System Settings → Menu Bar. The server starts with the app on
`http://127.0.0.1:8080`.

| Menu item | Use |
|---|---|
| Status line | Green: running; light blue: starting or loading; red: failed. |
| Start Server / Stop Server | Start or stop the server in the app. |
| Models | Per model: Load / Unload, Model Settings… (dashboard), Copy name. |
| System Stats | Chip, RAM, Raptor memory, free disk in the models folder. |
| Serving Stats | Requests, last answer tok/s, prefill speed, time to first token. |
| Open Web Dashboard / Chat with Raptor / Settings… | Open the dashboard on that page. |
| Check for Updates… | See Update. |

The web dashboard (`http://127.0.0.1:8080/`) has four tabs: Dashboard (memory, requests, speed), Models, Chat, Logs.
Models has two tabs: **Manager** (model folders, load settings, load and stop) and **Download** (one card per
supported model).

## Download a model

Dashboard → Models → **Download** → **Download** on the card of a model. The card shows the Hugging Face repo, the
download size, the disk size after the repack and the measured decode speed for this Mac's chip (or for the M1 when
this chip is not measured). During the download it shows the percent, the bytes and a Cancel button; a model that is
on this Mac shows "Downloaded on this Mac". When the download is done, select the model in **Manager**. The job:

1. Reads the file lists of the model and its drafter from the Hugging Face API.
2. Checks the free space: the missing bytes + the repacked experts + 2 GB. Not enough: it stops before the first file.
3. Downloads each file with `/usr/bin/curl` (https only) into `<file>.part`, then checks the size and the hash
   (SHA-256 for LFS files, git blob SHA-1 for the others) and renames it. A wrong file is deleted.
4. Runs `raptor repack` (about 45 s for Qwen on an M1).

Cancel or quit keeps the `.part` file: **Resume** (or the next start of Raptor) continues from it. A folder whose
download is not complete has the marker file `.raptor-download` and cannot load. One download runs at a time.

From the terminal: `raptor download mlx-community/Qwen3.6-35B-A3B-4bit`, then
`raptor repack ~/.raptor/models/Qwen3.6-35B-A3B-4bit`. Only public repos (no Hugging Face token).

## Run the server from the terminal

```sh
raptor serve                                              # no model loaded; load from the dashboard
raptor serve ~/.raptor/models/Qwen3.6-35B-A3B-4bit        # load at start
raptor serve ~/.raptor/models/Qwen3.6-35B-A3B-4bit --ctx 65536 --host 192.168.1.20 --api-key "$KEY"
```

| Endpoint | Use |
|---|---|
| `POST /v1/chat/completions` | OpenAI chat completions: `stream`, `tools` (`tool_choice: "none"` drops them), `response_format` (`json_object`, `json_schema`), `max_tokens`, `temperature`, `top_p`, `seed`, `chat_template_kwargs.enable_thinking`. The thinking text comes in `reasoning_content`. |
| `GET /v1/models` | The loaded model. Its id is the model folder name. |
| `GET /health` | Version and commit (no API key needed). |
| `GET /api/status`, `/api/stats`, `/api/logs` | Dashboard data: model and load state, last 100 requests, server log. |

One generation runs at a time; other requests wait. The prefix cache keeps the session of an agent, so a new turn
only prefills the new tokens.

## Connect a client

Base URL `http://127.0.0.1:8080/v1`, model id = the model folder name (`Qwen3.6-35B-A3B-4bit`), context 32768
(the `serve` default; set the same size in the client). API key: empty, or the `--api-key` value.

### Merlin

`/connect` in Merlin, or `~/.config/merlin/connections.json`:

```json
{"connections": [
  {"name": "raptor", "kind": "openai", "baseUrl": "http://127.0.0.1:8080/v1",
   "model": "Qwen3.6-35B-A3B-4bit", "contextWindow": 32768}
]}
```

Then: `merlin -c raptor`.

### OpenCode

`~/.config/opencode/opencode.json`:

```json
{"$schema": "https://opencode.ai/config.json",
 "provider": {"raptor": {
   "npm": "@ai-sdk/openai-compatible", "name": "Raptor (local)",
   "options": {"baseURL": "http://127.0.0.1:8080/v1", "apiKey": "none"},
   "models": {"Qwen3.6-35B-A3B-4bit": {"limit": {"context": 32768, "output": 8192}}}}}}
```

Then: `opencode`, and pick the model with `/models`.

### Pi

`~/.pi/agent/models.json`:

```json
{"providers": {"raptor": {
  "name": "Raptor (local)", "baseUrl": "http://127.0.0.1:8080/v1", "api": "openai-completions", "apiKey": "none",
  "compat": {"thinkingFormat": "qwen-chat-template", "supportsDeveloperRole": false, "maxTokensField": "max_tokens"},
  "models": [{"id": "Qwen3.6-35B-A3B-4bit", "reasoning": true, "contextWindow": 32768, "maxTokens": 8192}]
}}}
```

Then: `pi --model raptor/Qwen3.6-35B-A3B-4bit`.

### curl

```sh
curl -s http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model": "Qwen3.6-35B-A3B-4bit", "messages": [{"role": "user", "content": "Hello"}]}'
```

## Flags

`raptor help` prints the command list. `raptor serve <model-dir> --print-config` prints every setting, its final
value and where the value came from.

### Commands

| Command | Use |
|---|---|
| `raptor` (no arguments, from Finder, Spotlight or a Login Item) | The menu-bar app (`raptor app`). From a terminal with no arguments: the help. |
| `raptor app [serve flags]` | Menu-bar app: status item + the `raptor serve` server in the same process. Takes the `serve` flags. Server output goes to `~/.raptor/app.log`. |
| `raptor serve [<model-dir>] [flags]` | OpenAI-compatible server + web dashboard. Without `<model-dir>`: no model loaded; load one from the dashboard or the API. |
| `raptor download <owner/name> [--dir DIR]` | Download a Hugging Face model repo into `~/.raptor/models/<name>` (or `DIR`), with resume and a hash check per file. Run it again after a stop: it continues. Exit 0 done, 1 error, 2 usage. |
| `raptor repack <model-dir> [--verify-only]` | Write `raptor-dense.bin` + `raptor-experts.bin` (the expert layout that Raptor streams from the SSD) and compare every byte with the safetensors. The dashboard download runs it for you. `--verify-only`: only compare. |
| `raptor run <model-dir> -p "prompt" [flags]` | One greedy generation in the terminal; prints the answer, tok/s and memory. |
| `raptor tune <model-dir>` | Measure this Mac (SSD rate, AMX share, GPU clock hold) and store its best settings in `~/.raptor/chip-tune.json`. For chips without a built-in profile (built-in: M1, M2 Pro); `run` and `serve` use the file from the next model load. Qwen3.6 only, on AC power; 4.5 minutes on a Mac mini M1, 2.5 on a MacBook Pro M2 Pro. |
| `raptor update [--check]` | Install the newest release (signature, SHA-256, code signature and version checked). `--check`: only print whether a newer release exists. |
| `raptor version` (`--version`) | Print the version and the git commit. |
| `raptor recipe list` / `raptor recipe dump <name\|model-dir>` | List the built-in recipes (settings per model) / print one as JSON. |
| `raptor tokenize <model-dir> <text>` | Print the token ids of a text. |
| `raptor help` | Print the command list. |

### Settings flags (`serve`, `app`, `run`)

Settings come in layers; each layer replaces the one before it: built-in → chip profile → model (`generation_config.json`)
→ recipe → command-line flag → request (API). Each flag has a recipe key with the same name in a recipe file.

| Flag | Default | Use |
|---|---|---|
| `--recipe <file.json>` | built-in recipe of the model | Use this recipe file. Without it: `<model-dir>/raptor-recipe.json`, else the built-in recipe of the model folder name. |
| `--print-config` | off | Print every setting, its value, its layer and its flag, then continue. |
| `--mem <size\|auto>` | `10G` | Total memory budget. The expert cache gets what is left after the dense weights, the KV cache and the snapshots. `auto` = min(Metal working-set limit, RAM − 4 GB). At load the budget is cut to the room under the kernel wire limit (`vm.global_user_wire_limit`); the load line shows the result. |
| `--wire-fit <on\|off>` | `on` | `off` = use the `--mem` budget with no cut under the kernel wire limit. Above the limit, decode can be up to 3.5× slower. |
| `--cache <size\|auto>` | `auto` | Fixed expert cache size (for example `6G`) instead of the size from `--mem`. With a fixed size, routing is exact. |
| `--route-cache <mode>` | `auto` | Cache-aware expert routing (lossy, faster). `auto` = `cp:0.1:2` with a requested budget ≥ 10 GB and ≥ 9 GB after the wire-limit cut, else exact. `off` = exact routing. `cp:A[:J]` = bonus A for experts in the cache, ranks 0..J−1 kept. |
| `--io-threads <n>` | 4 (Inkling 2) | Threads that read experts from the SSD (1..32). |
| `--miss-split <n>` | 4 | A cache miss is read in N parallel parts (1..64). |
| `--no-prefetch` | prefetch on | Turn off the prefetch of the next layer's experts. |
| `--prefetch-width <n>` | 0 (= 8) | Qwen: the decode prefetches the N best expert guesses for the next layer (1..64). 7 is faster on the M2 Pro but changes the text with the default routing. |
| `--page-cache` | off | Read experts through the macOS page cache (default: `F_NOCACHE`, Raptor's own cache). |
| `--ctx <tokens>` | `serve` 32768, `run` 4096 | Context length (KV cache size). Above 262144, YaRN RoPE is on. A longer context leaves less memory for the expert cache. |
| `--kv <auto\|f16\|f32\|q8\|q8v4>` | `auto` | KV cache type. `auto` = f16 below 16K context, q8 from 16K. `q8v4` = 8-bit K + 4-bit V (lossy). `f32` = exact. |
| `--yarn <auto\|1..4>` | `auto` | YaRN RoPE factor. `auto` = on only above 262144 tokens. `1` = off. |
| `--sparse-attn` | off | Sparse decode attention for long contexts (lossy, q8 KV only). |
| `--sparse-budget <tokens>` | 49152 | Tokens per KV head that sparse attention reads (multiple of 64). |
| `--sparse-min <tokens>` | 65536 | Dense attention below this many keys. |
| `--prefill-chunk <tokens>` | 8192 (Inkling 2048) | Tokens per prefill chunk. These values are also the maximum. |
| `--amx <share>` | 0.35 (Inkling 0.25) | CPU (Accelerate / AMX) share of the large prefill matrix multiplications, run at the same time as the GPU. `0` = off. |
| `--spec <off\|dflash2>` | `off` | DFlash 2 speculative decoding with the drafter (Qwen; `run` only today). |
| `--draft <dir\|name>` | `Qwen3.6-35B-A3B-DFlash2` | Drafter folder; a bare name is looked up next to the model folder. |
| `--spec-k <auto\|2..8>` | `auto` | Draft tokens per cycle. |
| `--no-think` | thinking on | Default thinking mode off. A request can still turn it on (`chat_template_kwargs.enable_thinking`). |
| `--reasoning-effort <0..0.99>` | 0.9 | Inkling only: thinking effort written into the prompt. |
| `--thinking-budget <tokens>` | 0 = none (Inkling 4096) | `serve`: when the thinking part reaches this size, the server ends it and the model answers. |
| `--thinking-reserve <tokens>` | 0 (Inkling 1024) | `serve`: tokens kept for the answer at the end of `max_tokens`. |
| `--no-preserve-thinking` | on | Do not keep the thinking text of earlier turns in the prompt (fewer prefix-cache hits). |
| `--no-format-hint` | on | `serve`: do not add the JSON / JSON Schema instruction to a request with `response_format`. |
| `--snaps <n>` | 4 | State snapshots of the live session for the prefix cache (66 MB each, from the expert-cache budget). |
| `--park <tokens>` | 8192 (Inkling 4096) | `serve`: room for a parked second session (a side request does not throw away the agent session). `0` = off. |
| `--disk-cache <auto\|off\|dir>` | `auto` | SSD prefix cache: the state at the end of the system message is saved to a file and restored for a later cold prompt with the same system message, also after a restart. `auto` = `~/Library/Caches/raptor/prefix`. |
| `--disk-cache-size <size>` | `2G` | Size limit of the SSD prefix cache folder (least recently used files are deleted). |
| `--temp <t>` | from the model (Qwen 1.0) | `serve`: sampling temperature; `0` = greedy. A request value replaces it. |
| `--top-p <p>` | from the model (Qwen 0.95) | `serve`: top-p. |
| `--top-k <k>` | 20 | `serve`: top-k (≤ 64). |

### Server flags (`serve`, `app`)

| Flag | Default | Use |
|---|---|---|
| `--host <addr>` | `127.0.0.1` | Listen address. [!] Without `--api-key` there is no authentication: do not listen on a public address. |
| `--port <n>` | 8080 | Listen port. |
| `--api-key <key>` | none (env `RAPTOR_API_KEY`) | `/v1/*` and `/api/*` need `Authorization: Bearer <key>`. `/health` and the dashboard page stay open. |
| `--models-dir <path>` | `~/.raptor/models` | Folder with model folders. The dashboard can add more folders for the session. |
| `--cors <origin>` | none | Send CORS headers for this one origin (for a browser page on another origin). |
| `-n <tokens>` | none | Default `max_tokens` when a request has none. |
| `-v`, `--verbose` | off | More log lines per request. |
| `--clock-hold [auto\|on\|off]` | `off`; Qwen on the M2 Pro: `auto` | Keep the GPU clock up during decode with a spin kernel. `auto` = only on AC power and not in Low Power Mode. M2 Pro: +17 to +20% decode, about 1.9× energy per token. No gain on the M1. |

Fixed server limits: 16 connections (the 17th gets `503`), one generation at a time, 5 min keep-alive, 60 s socket
time-out, 256 MiB request memory.

### `run` flags

| Flag | Default | Use |
|---|---|---|
| `-p "<prompt>"` | `Hello!` | Prompt (the chat template is applied). |
| `-n <tokens>` | 64 | Tokens to generate. |
| `--raw` | off | No chat template: special-token text becomes control tokens. |
| `--ids <file>` / `--out-ids <file>` | — | Read the prompt token ids from a file / write the generated ids to a file. |
| `--stats` | off | Print prefill statistics (chunks, GPU and I/O time, expert reads). |

### Environment variables

| Variable | Use |
|---|---|
| `RAPTOR_API_KEY` | Same as `--api-key`. |
| `RAPTOR_CHIP_PROFILE=none` | Ignore the built-in chip profiles: use the `raptor tune` result or the built-in values. |
| `HF_ENDPOINT` | Another Hugging Face host for `download` and the dashboard download (a mirror). Default `https://huggingface.co`. Plain `http://` only for `127.0.0.1` / `localhost`. |
| `RAPTOR_VERSION`, `RAPTOR_APP_DIR`, `RAPTOR_INSTALL_DIR`, `RAPTOR_NO_MODIFY_PATH` | `install.sh` options (see Install). |

The binary also has developer commands (`bench-*`, `ref-check`, `tok-check`, `schema-check`, `replay`,
`predictor-*`, `capture-refs`, `dspark-check`). They need test data from the source repository and are not for
normal use.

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

## Files and folders

| Path | Content |
|---|---|
| `/Applications/Raptor.app` (or `~/Applications`) | The app; `Contents/MacOS/raptor` is the `raptor` command. |
| `~/.local/bin/raptor` | Link to the command in the app. |
| `~/.raptor/models/` | Models (default `--models-dir`). |
| `~/.raptor/app.log` | Server output of the menu-bar app (new file at each start). |
| `~/.raptor/chip-tune.json` | Result of `raptor tune` (only for chips without a built-in profile). |
| `~/Library/Caches/raptor/prefix/` | SSD prefix cache (at most 2 GB, `--disk-cache-size`). |

## Uninstall

```sh
rm -rf /Applications/Raptor.app          # or ~/Applications/Raptor.app
rm ~/.local/bin/raptor                   # the link (or $RAPTOR_INSTALL_DIR/raptor)
rm -rf ~/Library/Caches/raptor           # SSD prefix cache
rm -rf ~/.raptor                         # models and the log: only if you want to delete the models too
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

## License

Copyright (c) 2026. All rights reserved.

You may download, install and use the Raptor binaries from this repository free of charge. You may not
sell them, change them, or give them to other people as your own product. The source code is not part of
this license.

The software is provided "as is", without a warranty of any kind, express or implied. The author is not
liable for any claim, damage or other liability that comes from the software or from its use.
