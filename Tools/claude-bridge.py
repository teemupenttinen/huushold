#!/usr/bin/env python3
"""Lets a Debug build of Huushold use Claude on this Mac instead of OpenAI.

Huushold's assistant speaks the OpenAI Responses API. This bridge answers the two
calls it makes (GET /v1/models and POST /v1/responses) by running the `claude`
command line on this Mac, so it uses whatever account `claude` is signed in to.

Each request becomes one `claude -p` run with no built-in tools, except that a web
search gets WebSearch and WebFetch and nothing about the household. The app's tools
are described in the system prompt and Claude answers with structured output:
the tool calls to make now, or the reply. The app runs the calls on its board
and sends the results back in the next request, exactly as with OpenAI.

    python3 Tools/claude-bridge.py                 # http://127.0.0.1:8787
    python3 Tools/claude-bridge.py --model opus    # a different model
    python3 Tools/claude-bridge.py --host 0.0.0.0  # reachable from an iPhone on the same Wi-Fi

Then turn on Settings → Developer → "Use Claude on this Mac" in the app.

It also shows the HTML version of the app (html/) at http://127.0.0.1:8787, where Ask can use Claude the same way.

The home's own computer
-----------------------

    python3 Tools/claude-bridge.py --home          # answers the home, and shows the code to pair with in a terminal
    python3 Tools/claude-bridge.py --home --code   # only shows the code, when the bridge already runs in the background

With --home it listens on the home's network and answers only the devices of the home that was paired with the code
(Household → The home's AI in the app). Every request needs the code, which is made once and kept in a file only you can
read. --new-code makes a new one, and the old stops working. The HTML version and files are never served then.
Use it only on a network you trust: the questions travel as plain HTTP inside your home.
"""

import argparse
import base64
import hashlib
import hmac
import ipaddress
import json
import mimetypes
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import uuid
from email.utils import formatdate
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import quote, unquote, urlsplit

ARGS = None
# What the devices of the home know, with --home. None means the ordinary bridge, for this computer only.
TOKEN = None
# A question with its photos is a few megabytes at most.
LARGEST = 40 * 1024 * 1024
# Photos sent with a question are written here, in a folder of their own, so Claude can look at them with Read.
PHOTOS = Path(tempfile.mkdtemp(prefix="huushold-bridge-"))
# Claude runs from an empty folder so no project instructions or settings leak in.
WORKDIR = Path(tempfile.mkdtemp(prefix="huushold-bridge-cwd-"))
# Only the HTML version and its fonts are served, nothing else from the project.
PROJECT = Path(__file__).resolve().parent.parent
HTML = PROJECT / "html"
FONTS = PROJECT / "Huushold" / "Resources"

TOOL_RULES = """

## How to answer

You act through the app's tools, listed below as JSON schemas. You can't call them directly:
answer only with the structured output.

- To act, put the calls to make now in `tool_calls`, in order, each with the tool `name` and an
  `arguments` object that matches that tool's parameters. Leave `reply` empty. The app runs them
  and sends you the results in the next turn, so you can use refs from the results then.
- When everything is done, or nothing needs doing, leave `tool_calls` empty and put your answer
  to the person in `reply`. Show refs like t3 or l2.5 in `reply` only inside double brackets, like [[t3]],
  and only if the instructions above describe that.

## Tools

"""


def log(*parts):
    print(time.strftime("%H:%M:%S"), *parts, flush=True)


def private(text):
    """What was said, for the log. At home it isn't written down: others may see the computer, and logs stay."""
    return "" if TOKEN else text[:160]


def transcript(items, photos, folder=PHOTOS):
    """The Responses `input` as plain text, one turn per block."""
    if isinstance(items, str):
        return "USER:\n" + items
    blocks = []
    for item in items:
        kind = item.get("type") or "message"
        if kind == "message":
            role = item.get("role", "user")
            content = item.get("content", "")
            text = []
            if isinstance(content, str):
                text.append(content)
            else:
                for part in content:
                    if part.get("type") in ("input_text", "output_text", "text"):
                        text.append(part.get("text", ""))
                    elif part.get("type") == "input_image":
                        path = save_photo(part.get("image_url", ""), folder)
                        if path:
                            photos.append(path)
                            text.append(f"[Photo attached: {path} — look at it with the Read tool]")
            who = "YOU (earlier)" if role == "assistant" else role.upper()
            blocks.append(f"{who}:\n" + "\n".join(text))
        elif kind == "function_call":
            blocks.append(f"YOU CALLED {item.get('name')} {item.get('arguments', '{}')}")
        elif kind == "function_call_output":
            blocks.append(f"RESULT:\n{item.get('output', '')}")
    return "\n\n".join(blocks)


def save_photo(url, folder):
    prefix = "data:image/jpeg;base64,"
    if not url.startswith(prefix):
        return None
    folder.mkdir(exist_ok=True)
    path = folder / f"{uuid.uuid4()}.jpg"
    path.write_bytes(base64.b64decode(url[len(prefix):]))
    return str(path)


def call_schema(tools):
    """One `tool_calls` entry per tool, so the arguments are checked against that tool."""
    options = [
        {
            "type": "object",
            "properties": {"name": {"const": tool["name"]}, "arguments": tool.get("parameters", {"type": "object"})},
            "required": ["name", "arguments"],
            "additionalProperties": False,
        }
        for tool in tools
        if tool.get("type") == "function"
    ]
    return {
        "type": "object",
        "properties": {"tool_calls": {"type": "array", "items": {"anyOf": options}}, "reply": {"type": "string"}},
        "required": ["tool_calls", "reply"],
        "additionalProperties": False,
    }


def run_claude(system, prompt, schema, photos, web=False):
    """Runs claude without a shell. What was asked goes in through stdin."""
    folder = WORKDIR
    command = [
        ARGS.claude, "-p", "--output-format", "json", "--no-session-persistence",
        "--strict-mcp-config", "--setting-sources", "", "--model", ARGS.model,
    ]
    if TOKEN:
        # It names the household, and other users of the computer can see a command's arguments.
        written = PHOTOS / f"{uuid.uuid4()}.txt"
        written.write_text(system, encoding="utf-8")
        command += ["--system-prompt-file", str(written)]
    else:
        written = None
        command += ["--system-prompt", system]
    if web:
        command += ["--tools", "WebSearch,WebFetch", "--allowedTools", "WebSearch,WebFetch"]
    elif photos:
        # Claude may read its working folder without asking, so that's the folder of these photos.
        # Anything else on the computer would need a permission that nobody is here to give.
        command += ["--tools", "Read"]
        folder = Path(photos[0]).parent
    else:
        command += ["--tools", ""]
    if schema is not None:
        command += ["--json-schema", json.dumps(schema)]
    try:
        done = subprocess.run(command, input=prompt, capture_output=True, text=True, encoding="utf-8", cwd=folder,
                              timeout=max(ARGS.timeout, 190) if web else ARGS.timeout)
    finally:
        if written:
            written.unlink(missing_ok=True)
    try:
        result = json.loads(done.stdout)
    except json.JSONDecodeError:
        raise RuntimeError((done.stderr or done.stdout or "claude printed nothing").strip()[:500])
    if result.get("is_error"):
        raise RuntimeError(str(result.get("result") or result.get("subtype"))[:500])
    return result


def message(text):
    return {
        "type": "message", "id": f"msg_{uuid.uuid4().hex}", "role": "assistant", "status": "completed",
        "content": [{"type": "output_text", "text": text, "annotations": []}],
    }


def respond(body):
    folder = PHOTOS / uuid.uuid4().hex
    try:
        return answer_body(body, folder)
    finally:
        shutil.rmtree(folder, ignore_errors=True)


def answer_body(body, folder):
    photos = []
    system = body.get("instructions") or "You are a helpful assistant."
    prompt = transcript(body.get("input", []), photos, folder)
    tools = [tool for tool in body.get("tools") or [] if tool.get("type") == "function"]
    web = not tools and any(tool.get("type") == "web_search" for tool in body.get("tools") or [])
    fmt = (body.get("text") or {}).get("format") or {}

    if tools:
        system += TOOL_RULES + json.dumps(tools, indent=1)
        result = run_claude(system, prompt, call_schema(tools), photos)
        answer = result.get("structured_output") or json.loads(result.get("result") or "{}")
        calls = answer.get("tool_calls") or []
        if calls:
            for call in calls:
                log("  →", call["name"], private(json.dumps(call.get("arguments", {}), ensure_ascii=False)))
            output = [
                {
                    "type": "function_call", "id": f"fc_{uuid.uuid4().hex}", "call_id": f"call_{uuid.uuid4().hex}",
                    "name": call["name"], "arguments": json.dumps(call.get("arguments", {})), "status": "completed",
                }
                for call in calls
            ]
        else:
            log("  ✓", private(answer.get("reply") or ""))
            output = [message(answer.get("reply") or "")]
    elif fmt.get("type") == "json_schema":
        result = run_claude(system, prompt, fmt.get("schema"), photos, web)
        structured = result.get("structured_output")
        output = [message(json.dumps(structured) if structured is not None else result.get("result", ""))]
        log("  ✓ structured", fmt.get("name", ""))
    else:
        result = run_claude(system, prompt, None, photos)
        output = [message(result.get("result", ""))]
        log("  ✓ text")

    return {
        "id": f"resp_{uuid.uuid4().hex}", "object": "response", "created_at": int(time.time()),
        "status": "completed", "model": f"claude-{ARGS.model}", "output": output,
    }


def page_file(path):
    """The file for a web address, or None when it isn't part of the HTML version."""
    try:
        file = (PROJECT / unquote(path).lstrip("/")).resolve()
        if file.is_dir():
            file = file / "index.html"
        allowed = file.is_relative_to(HTML) or (file.parent == FONTS and file.match("DMSans*.ttf"))
        return file if allowed and file.is_file() else None
    except (OSError, ValueError):
        return None


def is_local(host):
    """Whether a Host header names this computer. Another name could be a web page's own, pointed here."""
    name = urlsplit("//" + host).hostname or ""
    if name == "localhost" or name.endswith(".local"):
        return True
    try:
        ipaddress.ip_address(name)
        return True
    except ValueError:
        return False


class Handler(BaseHTTPRequestHandler):
    def from_elsewhere(self):
        """True for a request some other web page makes. The app sends no Origin, the HTML version sends this address."""
        origin = self.headers.get("Origin")
        if origin is None:
            return False
        host = self.headers.get("Host", "")
        return origin != f"http://{host}" or not is_local(host)

    def send_page(self, body=True):
        path = urlsplit(self.path).path
        if path == "/":
            self.send_response(302)
            self.send_header("Location", "/html/")
            self.send_header("Content-Length", "0")
            return self.end_headers()
        file = page_file(path)
        if file is None:
            return self.send_json(404, {"error": {"message": "Not found."}})
        data = file.read_bytes()
        kind = mimetypes.guess_type(file.name)[0] or "application/octet-stream"
        self.send_response(200)
        self.send_header("Content-Type", kind + ("; charset=utf-8" if kind.startswith("text/") else ""))
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Last-Modified", formatdate(file.stat().st_mtime, usegmt=True))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        if body:
            self.wfile.write(data)

    def do_HEAD(self):
        self.send_page(body=False)

    def send_json(self, status, payload):
        data = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path.rstrip("/").endswith("/models"):
            self.send_json(200, {"object": "list", "data": [{"id": f"claude-{ARGS.model}", "object": "model"}]})
        elif self.path.startswith("/v1"):
            self.send_json(200, {"ok": True, "model": ARGS.model})
        else:
            self.send_page()

    def do_POST(self):
        if self.from_elsewhere():
            log("  ✗ refused a request from", self.headers.get("Origin"))
            return self.send_json(403, {"error": {"message": "Only Huushold can use this bridge."}})
        if not self.path.rstrip("/").endswith("/responses"):
            return self.send_json(404, {"error": {"message": "Only /v1/responses is bridged."}})
        size = self.headers.get("Content-Length", "0")
        if not size.isdecimal() or int(size) > LARGEST:
            return self.send_json(413, {"error": {"message": "The request is too large."}})
        try:
            body = json.loads(self.rfile.read(int(size)) or b"{}")
            assert isinstance(body, dict)
        except (ValueError, AssertionError):
            return self.send_json(400, {"error": {"message": "The request isn't JSON."}})
        started = time.time()
        log("request", f"{len(body.get('input') or [])} input items,", f"{len(body.get('tools') or [])} tools")
        try:
            payload = respond(body)
        except subprocess.TimeoutExpired:
            log("  ✗ timed out")
            return self.send_json(504, {"error": {"message": "Claude took too long."}})
        except Exception as error:  # Report any failure to the app instead of dropping the connection.
            log("  ✗", error)
            return self.send_json(502, {"error": {"message": f"Claude bridge: {error}"}})
        log(f"  {time.time() - started:.1f}s")
        self.send_json(200, payload)

    def log_message(self, *_):
        pass


# The home's own computer


class HomeHandler(Handler):
    """Answers only the devices of the home. Without its code there's nothing here, not even the HTML version."""

    timeout = 60
    server_version = "Huushold"
    sys_version = ""

    def allowed(self):
        kind, _, given = self.headers.get("Authorization", "").partition(" ")
        if kind == "Bearer" and hmac.compare_digest(given.encode(), TOKEN.encode()) and self.headers.get("Origin") is None:
            return True
        self.refuse()
        return False

    def refuse(self):
        self.send_json(401, {"error": {"message": "Pair this phone's home with the computer first."}})

    def say_hello(self):
        """Both sides show that they know the code before the phone sends it: see HomeSetup.Bridge.proof in the app."""
        given = re.fullmatch(r"Proof ([0-9A-Za-z-]{16,64}) ([0-9a-f]{64})", self.headers.get("Authorization", ""))
        if not given or not hmac.compare_digest(given[2], proof("phone", given[1])):
            return self.refuse()
        self.send_json(200, {"proof": proof("computer", given[1])})

    def do_HEAD(self):
        self.refuse()

    def do_GET(self):
        if self.path == "/v1/hello":
            return self.say_hello()
        if not self.allowed():
            return
        if self.path == "/v1/models":
            return super().do_GET()
        self.send_json(404, {"error": {"message": "Not found."}})

    def do_POST(self):
        if self.allowed():
            super().do_POST()


class HomeServer(ThreadingHTTPServer):
    daemon_threads = True

    def verify_request(self, request, client_address):
        """Only the local network, also if the router or a cloud machine lets others in."""
        caller = ipaddress.ip_address(client_address[0])
        return caller.is_loopback or caller.is_private or caller.is_link_local


def proof(who, nonce):
    return hmac.new(TOKEN.encode(), f"{who} {nonce}".encode(), hashlib.sha256).hexdigest()


def home_token(new=False):
    """The code of this computer, made once. Without letters that look like numbers, 80 bits."""
    folder = Path(os.environ["APPDATA"]) / "Huushold" if os.name == "nt" else Path.home() / ".config" / "huushold"
    file = folder / "home-code"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    if new:
        file.unlink(missing_ok=True)
    if not file.exists():
        with open(os.open(file, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as out:
            out.write("".join(secrets.choice("0123456789ABCDEFGHJKMNPQRSTVWXYZ") for _ in range(16)))
    file.chmod(0o600)
    token = file.read_text().strip()
    if not re.fullmatch("[0-9A-HJKMNP-TV-Z]{16,64}", token):
        sys.exit(f"The code in {file} is broken. Make a new one with --new-code.")
    return token


def home_name():
    """The computer's name on the local network."""
    if sys.platform == "darwin":
        try:
            found = subprocess.run(["scutil", "--get", "LocalHostName"], capture_output=True, text=True, timeout=5)
            if found.stdout.strip():
                return found.stdout.strip()
        except (OSError, subprocess.TimeoutExpired):
            pass
    return socket.gethostname().split(".")[0]


def home_address():
    """`name.local` when it leads here, so a new address from the router doesn't matter. Otherwise the address."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        try:
            probe.connect(("192.0.2.1", 9))  # Nothing is sent. It only tells which network would be used.
            here = probe.getsockname()[0]
        except OSError:
            here = "127.0.0.1"
    name = home_name().lower() + ".local"
    try:
        if here in {found[4][0] for found in socket.getaddrinfo(name, None, socket.AF_INET)}:
            return name
    except (OSError, UnicodeError):
        pass
    return here


def show_code():
    address = f"{ARGS.address or home_address()}:{ARGS.port}"
    link = f"huushold://pair?name={quote(home_name()[:40])}&address={quote(address)}&token={TOKEN}"
    print("\nIn Huushold, open Household → The home's AI → Pair a computer, and point the camera at this:\n")
    print(qr_text(link))
    print(f"\nOr type this there:  {address} {'-'.join(TOKEN[i:i + 4] for i in range(0, len(TOKEN), 4))}\n")
    print("Anyone with the code can ask Claude on this computer. Don't share a picture of it.\n", flush=True)


# A QR code: byte mode, the lowest error correction, versions 1 to 9. (error bytes, blocks, data bytes of each)
QR_SIZES = [(7, 1, 19), (10, 1, 34), (15, 1, 55), (20, 1, 80), (26, 1, 108), (18, 2, 68), (20, 2, 78), (24, 2, 97), (30, 2, 116)]
QR_MARKS = [[], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46]]
QR_MASKS = [
    lambda r, c: (r + c) % 2, lambda r, c: r % 2, lambda r, c: c % 3, lambda r, c: (r + c) % 3,
    lambda r, c: (r // 2 + c // 3) % 2, lambda r, c: r * c % 2 + r * c % 3,
    lambda r, c: (r * c % 2 + r * c % 3) % 2, lambda r, c: ((r + c) % 2 + r * c % 3) % 2,
]


def qr_remainder(value, generator, bits):
    """`value` with the check bits that a BCH code adds."""
    rest = value << bits
    while rest.bit_length() > bits:
        rest ^= generator << (rest.bit_length() - bits - 1)
    return value << bits | rest


def qr_errors(data, count):
    """Reed-Solomon check bytes."""
    def times(a, b):
        product = 0
        while b:
            product ^= a if b & 1 else 0
            a = a << 1 ^ (0x11D if a & 0x80 else 0)
            b >>= 1
        return product

    generator, root = [1], 1
    for _ in range(count):
        generator = [a ^ times(b, root) for a, b in zip(generator + [0], [0] + generator)]
        root = times(root, 2)
    rest = list(data) + [0] * count
    for i in range(len(data)):
        for j, factor in enumerate(generator):
            if j:
                rest[i + j] ^= times(factor, rest[i])
    return rest[len(data):]


def qr_code(text):
    """Rows of True for dark."""
    data = text.encode()
    version = next((v for v, (_, n, size) in enumerate(QR_SIZES, 1) if len(data) + 2 <= n * size), None)
    if version is None:
        raise ValueError("Too long for a QR code.")
    errors, blocks, size = QR_SIZES[version - 1]
    bits = f"0100{len(data):08b}" + "".join(f"{byte:08b}" for byte in data) + "0000"
    words = [int(bits[i:i + 8], 2) for i in range(0, len(bits), 8)]
    words += [(0xEC, 0x11)[i % 2] for i in range(blocks * size - len(words))]
    parts = [words[i * size:(i + 1) * size] for i in range(blocks)]
    checks = [qr_errors(part, errors) for part in parts]
    stream = "".join(f"{word:08b}" for group in (parts, checks) for column in zip(*group) for word in column)

    side = 17 + 4 * version
    grid = [[None] * side for _ in range(side)]

    def square(row, col, reach, dark):
        for r in range(max(0, row - reach), min(side, row + reach + 1)):
            for c in range(max(0, col - reach), min(side, col + reach + 1)):
                grid[r][c] = dark(max(abs(r - row), abs(c - col)))

    for row, col in ((3, 3), (3, side - 4), (side - 4, 3)):
        square(row, col, 4, lambda ring: ring not in (2, 4))
    marks = QR_MARKS[version - 1]
    for row in marks:
        for col in marks:
            if grid[row][col] is None:
                square(row, col, 2, lambda ring: ring != 1)
    for i in range(8, side - 8):
        grid[6][i] = grid[i][6] = i % 2 == 0
    if version > 6:
        about = qr_remainder(version, 0x1F25, 12)
        for i in range(18):
            grid[i // 3][side - 11 + i % 3] = grid[side - 11 + i % 3][i // 3] = bool(about >> i & 1)

    def finish(mask):
        """The grid with one mask, and how hard it is to read."""
        code = [row[:] for row in grid]
        form = qr_remainder(0b01 << 3 | mask, 0x537, 10) ^ 0x5412
        for i in range(15):
            dark = bool(form >> i & 1)
            code[i if i < 6 else i + 1 if i < 8 else side - 15 + i][8] = dark
            code[8][side - 1 - i if i < 8 else 7 if i == 8 else 14 - i] = dark
        code[side - 8][8] = True
        rest, up, col = iter(stream), True, side - 1
        while col > 0:
            col -= col == 6
            for row in range(side - 1, -1, -1) if up else range(side):
                for c in (col, col - 1):
                    if code[row][c] is None:
                        code[row][c] = (next(rest, "0") == "1") != (QR_MASKS[mask](row, c) == 0)
            up, col = not up, col - 2
        lines = ["".join("#" if dark else "." for dark in line) for line in (*code, *zip(*code))]
        cost = sum(len(run[0]) - 2 for line in lines for run in re.finditer(r"#{5,}|\.{5,}", line))
        cost += 40 * sum(line.count("#.###.#....") + line.count("....#.###.#") for line in lines)
        cost += 3 * sum(len({code[r][c], code[r + 1][c], code[r][c + 1], code[r + 1][c + 1]}) == 1
                        for r in range(side - 1) for c in range(side - 1))
        cost += 10 * int(abs(sum(map(sum, code)) * 20 / side ** 2 - 10))
        return cost, code

    return min((finish(mask) for mask in range(8)), key=lambda made: made[0])[1]


def qr_text(text):
    """The code for a terminal, two rows to a line, black on white whatever the terminal's colours are."""
    code = qr_code(text)
    wide = len(code) + 8
    rows = [[False] * wide] * 4 + [[False] * 4 + row + [False] * 4 for row in code] + [[False] * wide] * 5
    return "\n".join(
        "  \033[38;5;16;48;5;231m" + "".join(" ▄▀█"[2 * above + below] for above, below in zip(rows[i], rows[i + 1])) + "\033[0m"
        for i in range(0, len(rows) - 1, 2))


def serve_home():
    global TOKEN
    if os.name == "nt" and Path(shutil.which(ARGS.claude) or ARGS.claude).suffix.lower() in (".cmd", ".bat"):
        # Windows runs these through its command prompt, where an argument could turn into a command.
        sys.exit("With --home, claude has to be claude.exe, not a .cmd file. Install Claude Code with its own installer, or pass --claude.")
    TOKEN = home_token(ARGS.new_code)
    if ARGS.code:
        return show_code()
    try:
        server = HomeServer((ARGS.host or "0.0.0.0", ARGS.port), HomeHandler)
    except OSError as error:
        sys.exit(f"Can't listen on port {ARGS.port}: {error.strerror}. If the bridge already runs, --home --code shows its code.")
    if sys.stdout and sys.stdout.isatty():
        show_code()
    log(f"Claude answers this home on port {ARGS.port} using {ARGS.model}. Keep the computer awake. Ctrl-C to stop.")
    return server


def main():
    global ARGS
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--host", help="The address to listen on (default: 127.0.0.1, or every network with --home).")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--model", default="sonnet", help="A claude model alias or name (default: sonnet).")
    parser.add_argument("--timeout", type=int, default=120, help="Seconds to wait for one claude run.")
    parser.add_argument("--claude", default=shutil.which("claude") or "claude", help="Path to the claude command.")
    home = parser.add_argument_group("the home's own computer")
    home.add_argument("--home", action="store_true", help="Answer the phones of the home that is paired with the code.")
    home.add_argument("--code", action="store_true", help="With --home: only show the code to pair with.")
    home.add_argument("--new-code", action="store_true", help="With --home: make a new code. Restart the bridge and pair the home again after it.")
    home.add_argument("--address", help="With --home: the name or address the phones use, when the one found doesn't work.")
    ARGS = parser.parse_args()
    if not Path(ARGS.claude).exists() and not shutil.which(ARGS.claude):
        sys.exit("Couldn't find the claude command. Install Claude Code or pass --claude /path/to/claude.")
    if ARGS.home:
        server = serve_home()
    else:
        ARGS.host = ARGS.host or "127.0.0.1"
        server = ThreadingHTTPServer((ARGS.host, ARGS.port), Handler)
        log(f"Huushold ↔ Claude bridge on http://{ARGS.host}:{ARGS.port}/v1 using {ARGS.model}. Ctrl-C to stop.")
        log(f"Huushold in HTML: http://{'127.0.0.1' if ARGS.host == '0.0.0.0' else ARGS.host}:{ARGS.port}")
    try:
        if server:
            server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        shutil.rmtree(PHOTOS, ignore_errors=True)
        shutil.rmtree(WORKDIR, ignore_errors=True)


if __name__ == "__main__":
    main()
