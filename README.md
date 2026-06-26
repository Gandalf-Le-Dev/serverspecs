# serverspecs

A single self-contained shell script that reports a host's full specs — CPU, memory, disk, OS, kernel, network, and uptime. **No dependencies**: pure shell plus standard utilities. Works on **Linux and macOS**.

## Usage

```bash
./serverspecs.sh            # pretty, human-readable report (color auto-disables when piped)
./serverspecs.sh --json     # machine-readable JSON for scripts / monitoring
./serverspecs.sh --no-color # plain text
./serverspecs.sh --help
```

## Run on a remote server

Copy it once and keep it there:

```bash
scp serverspecs.sh user@host:
ssh user@host 'bash serverspecs.sh'
```

## Run straight from GitHub (nothing local)

Pipe the script's raw text from the repo into a remote shell — no clone, no `scp`, nothing stored on the box:

```bash
ssh user@host 'bash -s' < <(curl -fsSL https://raw.githubusercontent.com/Gandalf-Le-Dev/serverspecs/main/serverspecs.sh)
```

Pass flags after `-s`:

```bash
ssh user@host 'bash -s -- --json' < <(curl -fsSL https://raw.githubusercontent.com/Gandalf-Le-Dev/serverspecs/main/serverspecs.sh)
```

## What it reports

- **System** — hostname, primary IP, OS/distro, kernel, architecture, hardware model, uptime, load average
- **CPU** — model, physical core and logical thread counts
- **Memory** — total and available
- **Disk** — total / used / free for the root filesystem `/`

## Notes

- Cross-platform detection: macOS uses `sysctl` / `sw_vers` / `vm_stat`; Linux reads `/proc`, `/etc/os-release`, and DMI, with fallbacks (e.g. Raspberry Pi device-tree model, `hostname -I` when `ip` is unavailable).
- Memory "Available" reflects usable-now memory (`MemAvailable` on Linux, free + inactive pages on macOS), not raw free.
- Disk reports the root filesystem only.
- The IP shown is the local/primary interface — no outbound calls to external services.

## License

MIT
