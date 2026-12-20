# PicoRuby/FemtoRuby IDE for ESP32 / Raspberry Pi Pico

This is PicoRuby/FemtoRuby development environment for ESP32 and Raspberry Pi Pico
(R2P2-ESP32 / R2P2).
This IDE can do as following

- Edit source codes(.c .h .rb) for mrbgem as a project
- Build image
- Install image to your device

## Setup

The app itself runs natively on your machine (Ruby). Docker is only used to run
the firmware builds, so you need Docker installed and running.

```bash
gem install picoride   # or: bundle install (when working from a clone)
```

The builder images are published on Docker Hub, one per target family and
toolchain version:

| Target (Settings dialog)                | Image                                                  |
|-----------------------------------------|--------------------------------------------------------|
| `esp32*`                                | `youchan/picoride-builder-esp32:idf-<ESP-IDF version>` |
| `pico` / `pico_w` / `pico2` / `pico2_w` | `youchan/picoride-builder-pico:sdk-<pico-sdk version>` |

The tag is not tied to the picoride gem version. Each project gets its own
checkout of R2P2-ESP32 (ESP32) or picoruby (Pico), and that checkout decides
which toolchain it needs. On every build, picoride reads the required version
from the checkout and uses the matching image:

- ESP32: `ARG ESP_IDF_DOCKER_TAG=...` in R2P2-ESP32's `docker/Dockerfile`
- Pico: `PICO_SDK_TAG = "..."` in picoruby's `mrbgems/picoruby-r2p2/r2p2_config.rb`

If it can't read the version, it falls back to `DEFAULT_VERSIONS` in
`lib/picoride/builder_image.rb`. The first line of the build log says which
image was picked and why. You don't need to do anything up front: if the image
isn't on your machine, the build pulls it automatically (progress shows up in
the build log; it's a few GB).

To use a locally built image instead, set `PICORIDE_ESP32_BUILDER_IMAGE` /
`PICORIDE_PICO_BUILDER_IMAGE` to its name. If the pull fails (offline, or no
image has been published for that toolchain version yet), the build log prints
the `docker build --build-arg ...` command to build it yourself; the
Dockerfiles live in `docker/esp32` and `docker/pico` (also inside the installed
gem).

### Publishing the builder images (maintainers)

`.github/workflows/docker.yml` runs every day. It runs `rake docker:missing`
to look up the versions upstream (R2P2-ESP32 / picoruby default branches)
requires right now, and builds and pushes (`linux/amd64` and `linux/arm64`)
any that aren't on Docker Hub yet. So when upstream bumps ESP-IDF or pico-sdk,
the image usually shows up within a day, with no picoride release needed. It
can also be run by hand from the Actions tab, optionally with a family and
version to rebuild one image. It needs the repository secrets
`DOCKERHUB_USERNAME` and `DOCKERHUB_TOKEN` (a Docker Hub access token with
Read & Write).

From your own machine:

```bash
rake docker:required                 # what upstream requires now, and whether it's published
docker login
rake "docker:push[pico,2.4.0]"       # build multi-arch and push one image
rake docker:push                     # both families at DEFAULT_VERSIONS
rake "docker:build[esp32,v5.5.4]"    # local build only (current architecture)
```

These tasks live in `rakelib/docker.rake`, which is not shipped in the gem.
The image name prefix (`youchan/picoride-builder`) is `Picoride::BUILDER_IMAGE_PREFIX`
in `lib/picoride/version.rb`; `IMAGE_PREFIX=...` overrides it for publishing
(e.g. from a fork).

### Raspberry Pi Pico notes

- A Pico build produces a `.uf2`. Use "UF2をダウンロード" in the menu bar, then
  hold BOOTSEL while plugging in the Pico and copy the file to the drive that
  appears (`RPI-RP2` / `RP2350`).
- Unlike ESP32, `home/` and `lib/` are not baked into the firmware. Transfer
  them with "home/ と lib/ をアップロード" on the Terminal tab.
- `pico` / `pico_w` (RP2040) support only FemtoRuby (mruby/c);
  `pico2` / `pico2_w` support both FemtoRuby and PicoRuby (mruby).

## Project layout

```
my_project/
  home/            # -> /home on the device. /home/app.rb runs at boot
    app.rb
  lib/             # -> /lib on the device. On $LOAD_PATH, so `require 'foo'` finds lib/foo.rb
  mrbgems/         # every gem in here is built into the firmware
  build_config.rb  # extra build settings (e.g. conf.gems.reject! ...)
```

On ESP32, `home/` and `lib/` are written into the storage partition at build
time. On Raspberry Pi Pico, send them with the Terminal tab's upload button.

## Run

```bash
./bin/server
```

Open http://localhost:4567 . On first load, open a project via File > Open
Project (or the dropdown in the menu bar) and browse to, or create, a
directory on disk — an empty directory gets `home/app.rb`, `lib/` and
`build_config.rb` automatically.
Opened projects are remembered in `~/.picoride/project.toml`, so the last one
you had open reopens automatically on the next server start.

## Troubleshooting

### `Failed to execute 'open' on 'SerialPort': Failed to open serial port.`

This happens when connecting to the device from the Terminal tab (Web Serial
API). On Linux, check `chrome://device-log` right after the failed attempt to
see the actual OS-level error:

- **`FILE_ERROR_ACCESS_DENIED`**: your user isn't (yet) in the `dialout` group
  with an active session, so the browser process can't open `/dev/ttyACM*` /
  `/dev/ttyUSB*`.
  ```bash
  sudo usermod -aG dialout $USER
  ```
  Adding yourself to the group is not enough by itself — an already-running
  login session (and any browser already open in it) still has the old group
  list. **Log out and back in (or reboot)** so the new group membership takes
  effect, then try connecting again.
- If the port isn't held by anything and permissions look right but it still
  fails, check whether another process/service is holding the port open:
  `sudo lsof /dev/ttyACM0` (or `/dev/ttyUSB0`), and whether `ModemManager` or
  `brltty` is running and probing it (`systemctl status ModemManager brltty`).

