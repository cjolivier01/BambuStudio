#!/bin/bash
set -e
set -x
# Just in case, here's some other things that might help:
#  Force the container's hostname to be the same as your workstation
#  -h $HOSTNAME \
#  If there's problems with the X display, try this
#  -v /tmp/.X11-unix:/tmp/.X11-unix \
#  or 
#  -v $HOME/.Xauthority:/root/.Xauthority \
#  You also need to run "xhost +" on your host system
# Bambu Studio also require the parent directory for the configuration directory to be present to start
#  to prevent your local machines's bambu studio config passed to docker container when you map your home directory, add:
# -v :SHOME/.config/BambuStudio

# Install a host-side desktop entry so the desktop shell can associate the X11
# window created by the container with Bambu Studio's icon. Files installed in
# the container are not visible to the host shell, which owns the task bar.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
HOST_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}"
HOST_APPLICATIONS_DIR="$HOST_DATA_DIR/applications"
HOST_ICON_DIR="$HOST_DATA_DIR/icons/hicolor/192x192/apps"
HOST_ICON_PATH="$HOST_ICON_DIR/BambuStudio.png"
HOST_DESKTOP_FILE="$HOST_APPLICATIONS_DIR/BambuStudio.desktop"

mkdir -p "$HOST_APPLICATIONS_DIR" "$HOST_ICON_DIR"
install -m 0644 "$SCRIPT_DIR/resources/images/BambuStudio_192px.png" "$HOST_ICON_PATH"

# The desktop Exec grammar requires these characters to be escaped inside a
# quoted argument. This keeps the generated launcher valid if the checkout path
# contains spaces or shell metacharacters.
DESKTOP_EXEC_PATH=${SCRIPT_DIR//\\/\\\\}
DESKTOP_EXEC_PATH=${DESKTOP_EXEC_PATH//\"/\\\"}
DESKTOP_EXEC_PATH=${DESKTOP_EXEC_PATH//\`/\\\`}
DESKTOP_EXEC_PATH=${DESKTOP_EXEC_PATH//\$/\\$}

printf '%s\n' \
  '[Desktop Entry]' \
  'Name=BambuStudio' \
  'GenericName=3D Printing Software' \
  "Icon=$HOST_ICON_PATH" \
  "Exec=\"$DESKTOP_EXEC_PATH/DockerRun.sh\" %U" \
  'Terminal=false' \
  'Type=Application' \
  'MimeType=model/stl;model/3mf;application/vnd.ms-3mfdocument;application/prs.wavefront-obj;application/x-amf;x-scheme-handler/bambustudio;' \
  'Categories=Graphics;3DGraphics;Engineering;' \
  'Keywords=3D;Printing;Slicer;slice;printer;convert;gcode;stl;obj;amf;SLA;' \
  'StartupNotify=false' \
  'StartupWMClass=bambu-studio' \
  'X-BambuStudio-Docker=true' \
  > "$HOST_DESKTOP_FILE"

DOCKER_TTY_ARGS=()
if [ -t 0 ] && [ -t 1 ]; then
  DOCKER_TTY_ARGS=(-ti)
fi

HOST_DISPLAY="${DISPLAY:-}"
if [ -z "$HOST_DISPLAY" ]; then
  if [ -S /tmp/.X11-unix/X0 ]; then
    HOST_DISPLAY=":0"
    echo "DISPLAY is unset; defaulting to $HOST_DISPLAY" >&2
  else
    echo "DISPLAY is unset and /tmp/.X11-unix/X0 is unavailable." >&2
    echo "Run this from a graphical session, or export DISPLAY manually." >&2
    exit 1
  fi
fi

XAUTH_FILE="${XAUTHORITY:-$HOME/.Xauthority}"
XAUTH_ARGS=()
if [ -f "$XAUTH_FILE" ]; then
  XAUTH_ARGS=(-v "$XAUTH_FILE:/tmp/.Xauthority:ro" -e XAUTHORITY=/tmp/.Xauthority)
else
  echo "Warning: Xauthority file '$XAUTH_FILE' was not found; X11 authentication may fail." >&2
fi

docker run \
  `# Use the hosts networking.  Printer wifi and also dbus communication` \
  --net=host \
  `# Some X installs will not have permissions to talk to sockets for shared memory` \
  --ipc host \
  `# Bind mount your home directory into the container for loading/saving files` \
  -v "$HOME:$HOME" \
  `# Pass some X Auth file to allow x11 to connect to your host x instance` \
  "${XAUTH_ARGS[@]}" \
  -v /tmp/.X11-unix:/tmp/.X11-unix \
  `# Pass the X display number to the container` \
  -e DISPLAY="$HOST_DISPLAY" \
  `# It seems that libGL and dbus things need privileged mode` \
  --privileged=true \
  `# Use bash as entrypoint so this runner also works with previously built images` \
  --entrypoint /bin/bash \
  `# Attach tty for running bambu with command line things` \
  "${DOCKER_TTY_ARGS[@]}" \
  `# Remove container when it is finished` \
  --rm \
  `# Launch Bambu Studio with explicit runtime library path` \
  bambustudio -lc 'export LD_LIBRARY_PATH="/BambuStudio/build/package/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}";
                   export SSL_CERT_FILE="/etc/ssl/certs/ca-certificates.crt";
                   exec /BambuStudio/build/package/bin/bambu-studio "$@"' \
  _ "$@"
