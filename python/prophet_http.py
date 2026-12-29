"""Shared HTTPS client for the optional SFCC helpers."""

import base64
import re
import ssl
from dataclasses import dataclass
from http.client import HTTPException, HTTPSConnection

MAX_BODY = 12 * 1024 * 1024


class Failure(Exception):
    """Only these fields cross the process boundary. Never return response bodies."""

    def __init__(self, reason, status=None, transient=False):
        super().__init__(reason)
        self.reason = reason
        self.status = status
        self.transient = transient

    def public(self):
        result = {"reason": self.reason, "transient": self.transient}
        if self.status:
            result["status"] = self.status
        return result


@dataclass
class Response:
    status: int
    body: bytes
    etag: str = ""


class Client:
    def __init__(self, config):
        self.hostname = config["hostname"]
        user = config["username"]
        password = config["password"]
        self.timeout = config.get("timeout", 30)
        if not 0 < self.timeout <= 300 or not user or ":" in user or not password:
            raise Failure("config")
        if len(self.hostname) > 253 or not all(
            re.fullmatch(r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?", part)
            for part in self.hostname.split(".")
        ):
            raise Failure("config")
        self.context = ssl.create_default_context()
        token = base64.b64encode(f"{user}:{password}".encode()).decode("ascii")
        self._auth = "Basic " + token

    def request(
        self, method, path, body=None, headers=None, *, allowed=(), limit=MAX_BODY
    ):
        if (
            not path.startswith("/")
            or path.startswith("//")
            or "\r" in path
            or "\n" in path
        ):
            raise Failure("path")
        connection = HTTPSConnection(
            self.hostname, timeout=self.timeout, context=self.context
        )
        headers = dict(headers or {})
        headers["Authorization"] = self._auth
        headers["User-Agent"] = "prophet.nvim"
        try:
            connection.request(method, path, body=body, headers=headers)
            response = connection.getresponse()
            if response.status not in allowed and not 200 <= response.status < 300:
                raise Failure("http", status=response.status)
            data = response.read(limit + 1)
            if len(data) > limit:
                raise Failure("oversize")
            return Response(response.status, data, response.getheader("ETag") or "")
        except ssl.SSLError:
            raise Failure("tls") from None
        except (OSError, HTTPException):
            raise Failure("network", transient=True) from None
        finally:
            connection.close()
