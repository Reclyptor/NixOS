"""org.freedesktop.FileManager1 on the session bus, answered with yazi.

Browsers, Discord and Steam call ShowItems for "Show in folder" and
ShowFolders for "Open folder". Each call opens one yazi window with every
path as a tab; yazi hovers a path that is a file, which is the whole point of
ShowItems over a plain xdg-open of the parent directory.
"""

import asyncio
import subprocess
import sys
from urllib.parse import unquote, urlparse

from dbus_fast import BusType, RequestNameReply
from dbus_fast.aio import MessageBus
from dbus_fast.service import ServiceInterface, method

BUS_NAME = "org.freedesktop.FileManager1"
OBJECT_PATH = "/org/freedesktop/FileManager1"
YAZI_WINDOW = sys.argv[1]


def to_paths(uris):
    """Local paths for the file:// URIs; anything else cannot be shown."""
    paths = []
    for uri in uris:
        parsed = urlparse(uri)
        if parsed.scheme == "file":
            paths.append(unquote(parsed.path))
        else:
            print(f"ignoring non-local URI: {uri}", file=sys.stderr)
    return paths


def open_window(uris):
    paths = to_paths(uris)
    if not paths:
        return
    # A transient unit of its own, so the window is not this service's child:
    # restarting or stopping the shim must never close an open file manager.
    result = subprocess.run(
        ["systemd-run", "--user", "--quiet", "--collect", "--", YAZI_WINDOW, *paths],
        check=False,
    )
    if result.returncode != 0:
        print(f"systemd-run exited {result.returncode} for {paths}", file=sys.stderr)


# dbus-fast reads each D-Bus signature from the parameter annotations, which
# is why they are strings like "as" rather than Python types.
class FileManager1(ServiceInterface):
    def __init__(self):
        super().__init__(BUS_NAME)

    @method()
    def ShowFolders(self, uris: "as", startup_id: "s"):  # noqa: N802
        open_window(uris)

    @method()
    def ShowItems(self, uris: "as", startup_id: "s"):  # noqa: N802
        open_window(uris)

    @method()
    def ShowItemProperties(self, uris: "as", startup_id: "s"):  # noqa: N802
        open_window(uris)


async def main():
    bus = await MessageBus(bus_type=BusType.SESSION).connect()
    bus.export(OBJECT_PATH, FileManager1())
    reply = await bus.request_name(BUS_NAME)
    if reply != RequestNameReply.PRIMARY_OWNER:
        sys.exit(f"could not own {BUS_NAME}: {reply.name}")
    await bus.wait_for_disconnect()


asyncio.run(main())
