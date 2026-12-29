"""WebDAV operations restricted to SFCC sandbox collections."""

from email.utils import parsedate_to_datetime
from urllib.parse import quote, unquote, urlsplit
from xml.etree import ElementTree as XML

from prophet_http import Failure

SITES = "/on/demandware.servlet/webdav/Sites/"
FOLDERS = ("Impex", "Temp", "Realmdata", "Static", "Logs")


def segment(name):
    if (
        not name
        or name in (".", "..")
        or any(char in "/\\:" or ord(char) < 32 or ord(char) == 127 for char in name)
    ):
        raise Failure("path")
    return quote(name, safe="")


def url(path):
    parts = path.split("/")
    if parts[0] not in FOLDERS:
        raise Failure("path")
    return SITES + "/".join(segment(part) for part in parts)


def modified(text):
    try:
        return int(parsedate_to_datetime(text).timestamp())
    except (TypeError, ValueError, OverflowError, OSError):
        return 0


def parse_entries(body, hostname, folder):
    try:
        xml = body.decode("utf-8-sig")
        if "<!DOCTYPE" in xml.upper() or "<!ENTITY" in xml.upper() or "\0" in xml:
            raise Failure("xml")
        root = XML.fromstring(xml)
    except (XML.ParseError, UnicodeError):
        raise Failure("xml") from None
    if root.tag.rpartition("}")[2] != "multistatus":
        raise Failure("xml")
    seen = set()
    result = []
    for node in root.findall("{*}response"):
        try:
            href = urlsplit(node.findtext("{*}href", ""))
            if href.netloc and href.netloc.lower() != hostname.lower():
                continue
            if href.scheme not in ("", "https") or href.query or href.fragment:
                continue
            parent, _, leaf = href.path.rstrip("/").rpartition("/")
            if unquote(parent, errors="strict") != SITES + folder:
                continue
            name = unquote(leaf, errors="strict")
            segment(name)
            if name in seen:
                continue
        except (ValueError, Failure):
            continue
        props = None
        for stat in node.findall("{*}propstat"):
            status = stat.findtext("{*}status", "")
            if not status or " 200 " in status:
                props = stat.find("{*}prop")
                if props is not None:
                    break
        if props is None:
            continue
        seen.add(name)
        size = props.findtext("{*}getcontentlength", "")
        result.append(
            {
                "name": name,
                "size": int(size)
                if size.isascii() and size.isdigit() and len(size) < 18
                else 0,
                "mtime": modified(props.findtext("{*}getlastmodified", "")),
                "directory": props.find("{*}resourcetype/{*}collection") is not None,
            }
        )
    return result


class WebDAV:
    def __init__(self, client):
        self.client = client

    def listing(self, path):
        response = self.client.request(
            "PROPFIND", url(path) + "/", headers={"Depth": "1"}
        )
        return parse_entries(response.body, self.client.hostname, path)

    def read(self, path):
        response = self.client.request("GET", url(path))
        try:
            text = response.body.decode("utf-8")
        except UnicodeError:
            raise Failure("binary") from None
        if "\0" in text:
            raise Failure("binary")
        return {"text": text, "etag": response.etag}

    def clean_log(self, path, etag):
        if (
            path.count("/") != 1
            or not path.startswith("Logs/")
            or not path.endswith(".log")
        ):
            raise Failure("path")
        headers = {"Content-Type": "text/plain; charset=utf-8", "If-Match": etag or "*"}
        self.client.request("PUT", url(path), b"Log cleared by prophet.nvim\n", headers)
        return {}
