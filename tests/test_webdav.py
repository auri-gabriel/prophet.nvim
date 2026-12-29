import base64
import json
import subprocess
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

PYTHON = Path(__file__).resolve().parents[1] / "python"
sys.path.insert(0, str(PYTHON))

from prophet_http import Client, Failure, Response
from prophet_webdav import SITES, WebDAV

CONFIG = {
    "hostname": "test.invalid",
    "username": "mock-user",
    "password": "mock-secret",
    "timeout": 10,
    "version": "version_1",
}


class FakeClient:
    hostname = "test.invalid"

    def __init__(self, responses=None):
        self.responses = list(responses or [])
        self.calls = []

    def request(self, method, path, body=None, headers=None, **kwargs):
        if hasattr(body, "read"):
            body = body.read()
        self.calls.append((method, path, body, headers or {}))
        response = self.responses.pop(0) if self.responses else Response(200, b"")
        if isinstance(response, Exception):
            raise response
        return response


class TransportTests(unittest.TestCase):
    @patch("prophet_http.HTTPSConnection")
    def test_authentication_and_error_redaction(self, connection):
        client = Client(CONFIG)
        http = connection.return_value
        for status in (301, 401, 404, 500):
            http.getresponse.return_value.status = status
            http.getresponse.return_value.read.return_value = b"mock-secret"
            with self.assertRaises(Failure) as catch:
                client.request("GET", "/resource")
            self.assertEqual(status, catch.exception.status)
            self.assertNotIn("mock-secret", str(catch.exception))
        self.assertEqual(4, http.close.call_count)
        self.assertEqual(4, http.request.call_count)
        headers = http.request.call_args.kwargs["headers"]
        self.assertEqual(
            "Basic " + base64.b64encode(b"mock-user:mock-secret").decode(),
            headers["Authorization"],
        )
        self.assertTrue(connection.call_args.kwargs["context"].check_hostname)

    @patch("prophet_http.HTTPSConnection")
    def test_size_limits_and_network_failure(self, connection):
        client = Client(CONFIG)
        http = connection.return_value
        http.getresponse.return_value.status = 200
        http.getresponse.return_value.read.return_value = b"12345"
        with self.assertRaises(Failure) as catch:
            client.request("GET", "/resource", limit=4)
        self.assertEqual("oversize", catch.exception.reason)
        http.request.side_effect = TimeoutError("mock-secret")
        with self.assertRaises(Failure) as catch:
            client.request("GET", "/resource")
        self.assertTrue(catch.exception.transient)
        self.assertNotIn("mock-secret", str(catch.exception))

    def test_input_rejection_and_no_secrets_in_process_output(self):
        for host in (
            "http://host",
            "host:443",
            "user@example.org",
            "host/logs",
            "host\r\nx",
            "..",
            "",
        ):
            with self.assertRaises(Failure):
                Client(dict(CONFIG, hostname=host))
        result = subprocess.run(
            [sys.executable, "-I", "-B", "-S", str(PYTHON / "bridge.py")],
            input=json.dumps(
                {"config": CONFIG, "op": "invalid", "params": {"path": "mock-secret"}}
            ),
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertFalse(json.loads(result.stdout)["ok"])
        self.assertNotIn("mock-secret", result.stdout + result.stderr)


class WebDAVTests(unittest.TestCase):
    def test_direct_children_only(self):
        xml = f"""<d:multistatus xmlns:d="DAV:">
        <d:response><d:href>{SITES}Logs/</d:href></d:response>
        <d:response><d:href>{SITES}Logs/a%20file.log</d:href>
        <d:propstat><d:prop><d:getlastmodified>Wed, 21 Oct 2015 07:28:00 GMT</d:getlastmodified>
        <d:getcontentlength>64</d:getcontentlength></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
        <d:response><d:href>https://test.invalid{SITES}Logs/sub/</d:href><d:propstat>
        <d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
        <d:response><d:href>{SITES}Logs/%2E%2E/path.log</d:href></d:response>
        <d:response><d:href>{SITES}Logs/sub%2Fother.log</d:href></d:response>
        <d:response><d:href>https://other.invalid{SITES}Logs/foreign.log</d:href></d:response>
        <d:response><d:href>{SITES}Impex/outside.log</d:href></d:response>
        </d:multistatus>"""
        client = FakeClient([Response(207, xml.encode())])
        entries = WebDAV(client).listing("Logs")
        self.assertEqual(["a file.log", "sub"], [entry["name"] for entry in entries])
        self.assertEqual(64, entries[0]["size"])
        self.assertEqual(1445412480, entries[0]["mtime"])
        self.assertTrue(entries[1]["directory"])
        self.assertEqual(("PROPFIND", SITES + "Logs/"), client.calls[0][:2])
        self.assertEqual("1", client.calls[0][3]["Depth"])

    def test_text_paths_and_clean_log(self):
        client = FakeClient([Response(200, "Olá".encode(), '"etag"')])
        dav = WebDAV(client)
        self.assertEqual({"text": "Olá", "etag": '"etag"'}, dav.read("Logs/a file.log"))
        self.assertEqual(SITES + "Logs/a%20file.log", client.calls[0][1])
        dav.clean_log("Logs/a file.log", '"etag"')
        self.assertEqual("PUT", client.calls[-1][0])
        self.assertEqual('"etag"', client.calls[-1][3]["If-Match"])
        for value in (
            "Logs/..",
            "Logs/a/../../b",
            "Logs/a\\foo",
            "Logs//file",
            "Temp/../file",
            "Cartridges/ver/source",
            "/Logs/name",
            "Logs/abc\n",
            "logs/file",
        ):
            with self.assertRaises(Failure, msg=value):
                dav.read(value)
        for path in ("Impex/file.log", "Logs/path/file.log", "Logs/txt", "Logs"):
            with self.assertRaises(Failure):
                dav.clean_log(path, None)
        self.assertEqual(2, len(client.calls))

    def test_invalid_response(self):
        for content in (b"broken", b"<!DOCTYPE test><multistatus/>", b"<xml/>"):
            with self.assertRaises(Failure):
                WebDAV(FakeClient([Response(207, content)])).listing("Logs")
        with self.assertRaises(Failure):
            WebDAV(FakeClient([Response(200, b"a\0b")])).read("Temp/data.bin")
