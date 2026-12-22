"""What search plugins fetch pages and torrent files with."""
import gzip
import html
import os
import re
import socket
import struct
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request

user_agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:128.0) Gecko/20100101 Firefox/128.0"
headers = {"User-Agent": user_agent}


def htmlentitydecode(text):
    return html.unescape(text)


def _open(url, extra=None, data=None, context=None):
    parts = urllib.parse.urlsplit(url)
    if parts.scheme not in ("http", "https"):
        raise ValueError("not a web address")
    # Plugins pass addresses with spaces and accents in them.
    url = urllib.parse.quote(url, safe="%/:=&?~#+!$,;'@()*[]")
    request = urllib.request.Request(url, data, {**headers, **(extra or {})})
    return urllib.request.urlopen(request, timeout=30, context=context)


def _body(response):
    data = response.read()
    return gzip.decompress(data) if data[:2] == b"\x1f\x8b" else data


def retrieve_url(url, custom_headers=None, request_data=None, ssl_context=None, unescape_html_entities=True):
    try:
        response = _open(url, custom_headers, request_data, ssl_context)
    except urllib.error.URLError as error:
        print(f"Connection error: {error.reason}", file=sys.stderr)
        return ""
    charset = response.headers.get_content_charset() or "utf-8"
    text = _body(response).decode(charset, "replace")
    return html.unescape(text) if unescape_html_entities else text


def download_file(url, referer=None, ssl_context=None):
    """Saves a torrent file and returns 'path address'."""
    response = _open(url, {"referer": referer} if referer else None, None, ssl_context)
    data = _body(response)
    handle, path = tempfile.mkstemp(suffix=".torrent")
    with os.fdopen(handle, "wb") as file:
        file.write(data)
    return f"{path} {url}"


# --- SOCKS ---------------------------------------------------------------
# Python's own library speaks to HTTP proxies only.

def use_proxy_from_environment():
    address = os.environ.get("SEARCH_SOCKS_PROXY")
    if address:
        enable_socks_proxy(address)


def _receive(connection, count):
    data = b""
    while len(data) < count:
        part = connection.recv(count - len(data))
        if not part:
            raise OSError("the proxy closed the connection")
        data += part
    return data


def enable_socks_proxy(address):
    proxy = urllib.parse.urlsplit(address)
    user = urllib.parse.unquote(proxy.username or "").encode()
    password = urllib.parse.unquote(proxy.password or "").encode()
    direct = socket.create_connection

    def connect(target, timeout=30, source_address=None, **_):
        connection = direct((proxy.hostname, proxy.port or 1080), timeout, source_address)
        try:
            connection.sendall(b"\x05\x02\x00\x02" if user else b"\x05\x01\x00")
            method = _receive(connection, 2)[1]
            if method == 2:
                connection.sendall(b"\x01" + bytes([len(user)]) + user + bytes([len(password)]) + password)
                if _receive(connection, 2)[1] != 0:
                    raise OSError("the proxy refused the password")
            elif method != 0:
                raise OSError("the proxy wants another way to sign in")
            # The name itself is sent, so it isn't looked up outside the proxy.
            host = target[0].encode("idna")
            connection.sendall(b"\x05\x01\x00\x03" + bytes([len(host)]) + host + struct.pack(">H", target[1]))
            answer = _receive(connection, 4)
            if answer[1] != 0:
                raise OSError("the proxy couldn't connect")
            length = {1: 4, 4: 16}.get(answer[3]) or _receive(connection, 1)[0]
            _receive(connection, length + 2)
            return connection
        except Exception:
            connection.close()
            raise

    socket.create_connection = connect
