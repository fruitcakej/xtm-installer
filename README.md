# xtm-installer
One-command Bash installer for the Filigran XTM suite: OpenCTI (threat intelligence), OpenAEV (exposure validation), OpenCRQ (cyber risk quantification) and XTM One, on Docker Compose. Linux, WSL and macOS (Colima).

https://github.com/user-attachments/assets/2437aaa6-fc5f-4539-9bd4-4c1a30a48cf3

> Community project. The stack itself comes from Filigran's official [FiligranHQ/xtm-docker](https://github.com/FiligranHQ/xtm-docker) repository. This installer downloads it, prepares `.env` and starts it for you.

## Contents

- [What the installer does](#what-the-installer-does)
- [Requirements](#requirements)
- [1. Install the prerequisites](#1-install-the-prerequisites)
  - [Linux (Ubuntu)](#linux-ubuntu)
  - [Windows (WSL)](#windows-wsl)
  - [macOS (Apple Silicon, Colima)](#macos-apple-silicon-colima)
- [2. Run the installer](#2-run-the-installer)
- [3. Sign in](#3-sign-in)
- [Everyday commands](#everyday-commands)
- [Running the installer again](#running-the-installer-again)
- [Upgrading an older stack](#upgrading-an-older-stack)
- [Start over (deletes all data)](#start-over-deletes-all-data)
- [Troubleshooting](#troubleshooting)
- [License](#license)

## What the installer does

1. Checks that `curl` and Docker are installed and that Docker is running.
2. Stops if Docker volumes of an earlier stack exist but `.env` is missing, so your data is never paired with new passwords.
3. Downloads the latest stack files from `FiligranHQ/xtm-docker` (`main` branch).
4. Creates `.env` (readable only by you) and fills in every password, key and token. It never overwrites a value that is already there.
5. Asks you for **one admin password** (minimum 8 characters, or press Enter to generate one). It is used for all 4 apps.
6. Warns you about any `ChangeMe` value left in `.env` (the SMTP and IMAP mail settings are skipped on purpose).
7. Starts the stack, waits for each app to report healthy, then opens the apps in your browser.

## Requirements

| | Minimum | Notes |
|---|---|---|
| RAM | **32 GB** | Upstream minimum. 64 GB for production. |
| CPU | **4 cores**, 8 recommended | Upstream does not state a CPU count. These figures are this project's own recommendation. |
| Disk | **50 GB free** | Upstream minimum. Elasticsearch stops writing above about 90% disk use. |
| OS | Ubuntu 22.04 / 24.04 / 26.04 (x86_64), Windows 10/11 with WSL 2, or macOS on Apple Silicon | |

> XTM One is published for **amd64 (x86_64) only**. On Apple Silicon it runs through Rosetta emulation, which the macOS steps below turn on.

You also need:
- **Git**, to download this installer.
- **Docker Engine** with the **Docker Compose v2** plugin (version 2.20.2 or later). Docker Desktop is **not** required.
- **macOS only:** [Homebrew](https://brew.sh).

## 1. Install the prerequisites

### Linux (Ubuntu)

All commands run in a terminal on the Linux machine. Docker changes its install steps from time to time, so this section links to Docker's official guides instead of copying them.

**1. Install Git and curl**

```bash
sudo apt update
sudo apt install -y git curl ca-certificates
```

**2. Install Docker Engine and the Compose plugin**

Follow Docker's guide [Install Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/), section [Install using the `apt` repository](https://docs.docker.com/engine/install/ubuntu/#install-using-the-repository).

> If you installed Docker from Ubuntu's own packages before (`docker.io`, `docker-compose`, `podman-docker`...), remove them first: see [Uninstall old versions](https://docs.docker.com/engine/install/ubuntu/#uninstall-old-versions).

**3. Check the Docker service**

```bash
sudo systemctl status docker --no-pager
```

The status should say `active (running)`. If not: `sudo systemctl start docker`.

**4. Run Docker without `sudo`** (from Docker's [Linux post-installation steps](https://docs.docker.com/engine/install/linux-postinstall/#manage-docker-as-a-non-root-user))

```bash
sudo groupadd docker          # "already exists" is fine
sudo usermod -aG docker $USER
```

Log out and log back in (on a virtual machine, you may need to restart it), then check:

```bash
docker run --rm hello-world
docker compose version
```

> The `docker` group gives root-level rights on this machine. See Docker's [security note](https://docs.docker.com/engine/security/#docker-daemon-attack-surface).

**5. Raise `vm.max_map_count` for Elasticsearch**

Elasticsearch needs `vm.max_map_count` at 1048576 or more ([Elastic's explanation](https://www.elastic.co/docs/deploy-manage/deploy/self-managed/vm-max-map-count)). Check it:

```bash
sysctl vm.max_map_count
```

If it is lower, set it now and keep it after a reboot:

```bash
sudo sysctl -w vm.max_map_count=1048576
echo 'vm.max_map_count = 1048576' | sudo tee /etc/sysctl.d/90-xtm-elasticsearch.conf
```

Then go to [2. Run the installer](#2-run-the-installer).

### Windows (WSL)

The stack runs in Docker Engine **inside** Ubuntu on WSL 2. Docker Desktop is not needed.

**1. Install Ubuntu on WSL** (PowerShell, as administrator)

```powershell
wsl --install -d Ubuntu-26.04
```

Restart Windows if asked, then open **Ubuntu** from the Start menu and create your Linux user. Details: Microsoft's [Install WSL](https://learn.microsoft.com/windows/wsl/install).

> To see which Ubuntu versions are available: `wsl --list --online`.

**2. Give WSL enough memory** (PowerShell)

By default, WSL uses only part of your PC's memory. Create or edit `%UserProfile%\.wslconfig` ([Microsoft's `.wslconfig` reference](https://learn.microsoft.com/windows/wsl/wsl-config#wslconfig)):

```ini
[wsl2]
memory=24GB
```

Use a value that leaves enough memory for Windows. Then restart WSL:

```powershell
wsl --shutdown
```

**3. Check that systemd is on** (Ubuntu terminal)

```bash
ps -p 1 -o comm=
```

It should print `systemd`. If not, add these lines ([Microsoft's systemd guide](https://learn.microsoft.com/windows/wsl/systemd)) to `/etc/wsl.conf` with `sudo nano /etc/wsl.conf`, then run `wsl --shutdown` in PowerShell and reopen Ubuntu:

```ini
[boot]
systemd=true
```

**4. Follow every step of [Linux (Ubuntu)](#linux-ubuntu)** in the Ubuntu terminal. To apply the `docker` group in step 4, close Ubuntu, run `wsl --shutdown` in PowerShell, and reopen Ubuntu.

> Keep the installer inside the Linux file system (for example `~/xtm-installer`), not under `/mnt/c/`. It is faster and keeps the Linux file permissions on `.env`.

### macOS (Apple Silicon, Colima)

This installer does not use Docker Desktop. It uses [Colima](https://github.com/abiosoft/colima), a free, open-source tool that runs the Docker engine in a small Linux virtual machine on your Mac. All commands run in the **macOS Terminal** (zsh).

**1. Install Homebrew** (skip if `brew --version` already works)

Follow the install command on [brew.sh](https://brew.sh). At the end, Homebrew prints **Next steps** with 2 commands that add `brew` to your PATH. Run them, then check with `brew --version`.

**2. Install Git, Colima, the Docker CLI and Docker Compose**

```zsh
brew install git colima docker docker-compose
```

**3. Let Docker find the Compose plugin**

Only if `ls ~/.docker/config.json` says "No such file":

```zsh
mkdir -p ~/.docker
printf '{\n  "cliPluginsExtraDirs": ["/opt/homebrew/lib/docker/cli-plugins"]\n}\n' > ~/.docker/config.json
```

Check: `docker compose version`.

**4. Start the Docker engine**

```zsh
colima start --cpu 4 --memory 12 --disk 100 --vm-type vz --vz-rosetta
```

- `--memory 12`: the stack needs much more than Colima's default of 2 GiB. Stay below your Mac's total RAM.
- `--vz-rosetta`: runs the amd64-only images (XTM One) on Apple Silicon.

The first start takes a few minutes. Check: `docker run --rm hello-world`.

> On macOS you do **not** add your user to a `docker` group. That step is for Linux only.

**Optional: start Colima at login.** Only **after** step 4:

```zsh
brew services start colima
```

> Do not run this before step 4: the service starts Colima with its defaults (2 GiB, no Rosetta), and some settings cannot be changed afterwards. If that happened: `brew services stop colima`, `colima delete`, then repeat step 4.

> **Tested on a 16 GB Mac** with Colima at 12 GiB and a 2 GB Elasticsearch heap (`ELASTIC_MEMORY_SIZE=2G` in `.env`). That is below the upstream minimum: fine to try the suite, not for real use.

## 2. Run the installer

Same commands on Linux, WSL and macOS:

```bash
git clone https://github.com/fruitcakej/xtm-installer.git
cd xtm-installer
chmod +x install.sh
./install.sh
```

Do **not** run it with `sudo`.

The first start downloads several GB of images and takes a while. The installer prints each app as it becomes healthy, and opens the apps in your browser at the end. If an app is not healthy after about 10 minutes, the installer prints a yellow warning and carries on: see [Troubleshooting](#troubleshooting).

## 3. Sign in

| App | URL | Email | Password |
|---|---|---|---|
| OpenCTI | http://localhost:8080 | `XTM_ADMIN_EMAIL` in `.env` | the admin password you chose |
| OpenAEV | http://localhost:8081 | `XTM_ADMIN_EMAIL` in `.env` | the admin password you chose |
| OpenCRQ | http://localhost:8082 | sign in through XTM One | |
| XTM One | http://localhost:8090 | `XTM_ADMIN_EMAIL` in `.env` | the admin password you chose |

To see the email:

```bash
grep '^XTM_ADMIN_EMAIL=' .env
```

> **OpenCRQ and Safari:** OpenCRQ shows a blank page in Safari. Use Firefox or a Chromium-based browser.

## Everyday commands

Run these in the `xtm-installer` folder:

```bash
docker compose ps                  # state and health of every service
docker compose logs -f opencti     # follow one app's logs (openaev, opencrq, xtm-one...)
docker compose stop                # stop the stack, data kept
docker compose up -d               # start it again
```

**macOS:** after a reboot, run `colima start` first (unless you set up `brew services`), then `docker compose up -d`.

## Running the installer again

You can run `./install.sh` again at any time. It keeps every value already in `.env` and only adds keys that are missing, so your passwords and data stay as they are.

Keep a backup copy of `.env` somewhere safe. It holds the passwords to the data inside the Docker volumes, and without it that data cannot be used.

## Upgrading an older stack

Stacks created before the first upstream release (generation 0) need a one-time conversion of `.env` and the volumes. Use upstream's own tool and instructions: [Upgrade a stack of generation 0](https://github.com/FiligranHQ/xtm-docker#upgrade-a-stack-of-generation-0), in the [`upgrade/`](https://github.com/FiligranHQ/xtm-docker/tree/main/upgrade) folder of `FiligranHQ/xtm-docker`.

Back up first, as upstream's [Back up before an upgrade](https://github.com/FiligranHQ/xtm-docker#back-up-before-an-upgrade) explains.

## Start over (deletes all data)

> **WARNING:** this deletes every container, network and volume of the stack, including ALL your data.

With `.env` still present:

```bash
docker compose down -v
```

Without `.env` (the installer's guard message gives the same commands):

```bash
docker rm -f $(docker ps -aq --filter label=com.docker.compose.project=xtm)
docker network rm $(docker network ls -q --filter label=com.docker.compose.project=xtm)
docker volume ls -q | grep '^xtm_'        # check what will be deleted
docker volume rm $(docker volume ls -q | grep '^xtm_')
```

Then delete `.env` (if any) and run `./install.sh` again.

## Troubleshooting

**An app did not become healthy.** Check its state and its last log lines:

```bash
docker compose ps
docker compose logs --tail 50 opencti
```

**The machine is slow, or apps restart.** Usually memory. Check:

```bash
docker stats --no-stream
```

On WSL, raise `memory=` in `.wslconfig`. On macOS, recreate Colima with more `--memory`. You can also lower `ELASTIC_MEMORY_SIZE` in `.env`, then run `docker compose up -d`.

**Elasticsearch stops, or data stops being indexed.** Usually disk space:

```bash
df -h /
docker system df
```

Elasticsearch stops placing data above about 90% disk use. Free some space. If the disk filled up completely, you may have to [start over](#start-over-deletes-all-data).

**Elasticsearch fails to start on Linux or WSL.** Check `vm.max_map_count` ([step 5](#linux-ubuntu)).

**`permission denied` on the Docker socket.** Your user is not in the `docker` group yet: log out and back in (WSL: `wsl --shutdown`).

**The installer stops with "The .env file is missing but docker volumes currently exist".** Restore `.env` from your backup, or [start over](#start-over-deletes-all-data).

For anything about the stack itself, see upstream's [Troubleshooting](https://github.com/FiligranHQ/xtm-docker#troubleshooting) and [issues](https://github.com/FiligranHQ/xtm-docker/issues).

## License

[Apache 2.0](LICENSE).
