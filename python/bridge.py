"""Read a single JSON request on stdin. Never pass credentials in argv."""

import json
import signal
import sys
from pathlib import Path

# Python runs in isolated mode. Only allow imports from the installed helper.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from prophet_http import Client, Failure
from prophet_webdav import WebDAV


def dispatch(message):
    client = Client(message["config"])
    args = message["params"]
    op = message["op"]
    dav = WebDAV(client)
    if op == "list":
        return dav.listing(args["path"])
    if op == "read":
        return dav.read(args["path"])
    if op == "clean_log":
        return dav.clean_log(args["path"], args.get("etag"))
    raise Failure("operation")


def cancel(*_):
    raise Failure("cancelled")


def main():
    signal.signal(signal.SIGTERM, cancel)
    try:
        data = dispatch(json.load(sys.stdin.buffer))
        output = {"ok": True, "data": data}
    except Failure as error:
        output = {"ok": False, "error": error.public()}
    except (AttributeError, KeyError, TypeError, ValueError, OSError, OverflowError):
        output = {"ok": False, "error": {"reason": "invalid"}}
    print(json.dumps(output, ensure_ascii=True))


if __name__ == "__main__":
    main()
