"""What search plugins report their results with."""
import json
import re
import sys
import threading

_lock = threading.Lock()
_UNITS = {"": 0, "K": 1, "M": 2, "G": 3, "T": 4, "P": 5, "E": 6}


def anySizeToBytes(size):
    """'1.5 GB' or 1610612736 as a number of bytes; -1 when it makes no sense."""
    if isinstance(size, (int, float)):
        return int(size)
    match = re.match(r"^\s*([\d.,\s]*\d)\s*([KMGTPE]?)i?(?:B|bytes?)?\s*$", str(size), re.IGNORECASE)
    if not match:
        return -1
    number = match.group(1).replace(" ", "")
    # A comma is a decimal point only when it is the last separator with one or two digits after it.
    number = re.sub(r",(\d{1,2})$", r".\1", number) if "." not in number else number
    try:
        return int(float(number.replace(",", "")) * 1024 ** _UNITS[match.group(2).upper()])
    except ValueError:
        return -1


def _number(value):
    try:
        return int(str(value).replace(",", "").strip())
    except ValueError:
        return -1


def prettyPrinter(result):
    line = json.dumps({
        "link": str(result.get("link", "")),
        "name": " ".join(str(result.get("name", "")).split()),
        "size": anySizeToBytes(result.get("size", -1)),
        "seeds": _number(result.get("seeds", -1)),
        "leech": _number(result.get("leech", -1)),
        "page": str(result.get("desc_link", "")),
        "date": _number(result.get("pub_date", -1)),
    })
    with _lock:
        sys.stdout.write(line + "\n")
        sys.stdout.flush()
