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
Notes on its canvas can ask Claude about the code and have it change both html/ and the app. When the app's Swift code is
edited, html/ is brought in step after a minute without changes. --no-sync leaves that to a button. See canvas_jobs.py.
The notes are saved as Markdown files in canvas-notes/.
"""

import argparse
import base64
import ipaddress
import json
import mimetypes
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from email.utils import formatdate
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlsplit

sys.dont_write_bytecode = True
from canvas_jobs import Canvas  # noqa: E402
from canvas_merge import Merge  # noqa: E402

ARGS = None
CANVAS = None
# Photos sent with a question are written here so Claude can look at them with Read.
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


def transcript(items, photos):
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
                        path = save_photo(part.get("image_url", ""))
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


def save_photo(url):
    prefix = "data:image/jpeg;base64,"
    if not url.startswith(prefix):
        return None
    path = PHOTOS / f"{uuid.uuid4()}.jpg"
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
    command = [
        ARGS.claude, "-p", "--output-format", "json", "--no-session-persistence",
        "--strict-mcp-config", "--setting-sources", "", "--model", ARGS.model,
        "--system-prompt", system,
    ]
    if web:
        command += ["--tools", "WebSearch,WebFetch", "--allowedTools", "WebSearch,WebFetch"]
    elif photos:
        command += ["--tools", "Read", "--allowedTools", "Read", "--add-dir", str(PHOTOS)]
    else:
        command += ["--tools", ""]
    if schema is not None:
        command += ["--json-schema", json.dumps(schema)]
    done = subprocess.run(command, input=prompt, capture_output=True, text=True, cwd=WORKDIR,
                          timeout=max(ARGS.timeout, 190) if web else ARGS.timeout)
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
    photos = []
    system = body.get("instructions") or "You are a helpful assistant."
    prompt = transcript(body.get("input", []), photos)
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
                log("  →", call["name"], json.dumps(call.get("arguments", {}), ensure_ascii=False)[:160])
            output = [
                {
                    "type": "function_call", "id": f"fc_{uuid.uuid4().hex}", "call_id": f"call_{uuid.uuid4().hex}",
                    "name": call["name"], "arguments": json.dumps(call.get("arguments", {})), "status": "completed",
                }
                for call in calls
            ]
        else:
            log("  ✓", (answer.get("reply") or "")[:160])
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

    for path in photos:
        Path(path).unlink(missing_ok=True)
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

    def on_this_computer(self):
        """Notes read and change the project, so they work only here, also with --host 0.0.0.0."""
        name = urlsplit("//" + self.headers.get("Host", "")).hostname or ""
        return ipaddress.ip_address(self.client_address[0]).is_loopback and name in ("localhost", "127.0.0.1", "::1")

    def canvas(self, body):
        if not self.on_this_computer() or self.headers.get("Origin") is None:
            return self.send_json(403, {"error": {"message": "Notes can use Claude only on the computer that runs the bridge."}})
        what, id = body.get("do"), body.get("id")
        if what in ("ask", "preview", "change", "sync"):
            return self.send_json(200, {"id": CANVAS.start(what, body.get("input"))})
        if what in ("branches", "merge-plan", "merge", "merge-undo"):
            try:
                return self.send_json(200, CANVAS.merging(what, body))
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                return self.send_json(409, {"error": {"message": str(error)}})
        if what == "notes":
            return self.send_json(200, {"notes": CANVAS.notes()})
        if what == "note":
            try:
                return self.send_json(200, CANVAS.save_note(id, body.get("text"), body.get("was")))
            except (OSError, ValueError) as error:
                return self.send_json(400, {"error": {"message": str(error)}})
        if what == "stop":
            CANVAS.stop(id)
        elif what == "undo":
            problem = CANVAS.undo(id)
            if problem:
                return self.send_json(409, {"error": {"message": problem}})
        else:
            return self.send_json(400, {"error": {"message": "Unknown request."}})
        self.send_json(200, {"ok": True})

    def send_page(self, body=True):
        path = urlsplit(self.path).path
        if path == "/":
            self.send_response(302)
            self.send_header("Location", "/html/")
            self.send_header("Content-Length", "0")
            return self.end_headers()
        earlier = None
        if path.startswith("/before/") and self.on_this_computer():
            # The page as it was before a change, for Compare on the canvas.
            _, _, job, path = path.split("/", 3) if path.count("/") > 2 else (*path.split("/"), "")
            path = "/" + path
            earlier = CANVAS.before(job, unquote(path).lstrip("/"))
        if path.startswith("/merge/") and self.on_this_computer() and path.count("/") > 3:
            # The page with one version of each merge conflict.
            _, _, key, picks, path = path.split("/", 4)
            try:
                earlier = CANVAS.merge.page(key, picks, unquote(path))
            except ValueError:
                return self.send_json(404, {"error": {"message": "Not found."}})
            path = "/" + path
        file = page_file(path)
        if file is None and earlier is not None:
            file = HTML / "index.html" if path.endswith("/") else PROJECT / unquote(path).lstrip("/")
        if file is None:
            return self.send_json(404, {"error": {"message": "Not found."}})
        data = Merge.readable(file.read_bytes()) if earlier is None else earlier
        kind = mimetypes.guess_type(file.name)[0] or "application/octet-stream"
        self.send_response(200)
        self.send_header("Content-Type", kind + ("; charset=utf-8" if kind.startswith("text/") else ""))
        self.send_header("Content-Length", str(len(data)))
        if file.exists():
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
        elif self.path == "/v1/canvas":
            self.send_json(200, CANVAS.state() if self.on_this_computer() else {"elsewhere": True})
        elif self.path.startswith("/v1"):
            self.send_json(200, {"ok": True, "model": ARGS.model})
        else:
            self.send_page()

    def do_POST(self):
        if self.from_elsewhere():
            log("  ✗ refused a request from", self.headers.get("Origin"))
            return self.send_json(403, {"error": {"message": "Only Huushold can use this bridge."}})
        if self.path == "/v1/canvas":
            return self.canvas(json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}"))
        if not self.path.rstrip("/").endswith("/responses"):
            return self.send_json(404, {"error": {"message": "Only /v1/responses is bridged."}})
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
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


def main():
    global ARGS, CANVAS
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--model", default="sonnet", help="A claude model alias or name (default: sonnet).")
    parser.add_argument("--timeout", type=int, default=120, help="Seconds to wait for one claude run.")
    parser.add_argument("--claude", default=shutil.which("claude") or "claude", help="Path to the claude command.")
    parser.add_argument("--no-sync", action="store_true", help="Don't update html/ by itself when the app's Swift code changes.")
    ARGS = parser.parse_args()
    if not Path(ARGS.claude).exists() and not shutil.which(ARGS.claude):
        sys.exit("Couldn't find the claude command. Install Claude Code or pass --claude /path/to/claude.")
    CANVAS = Canvas(ARGS, transcript, log, auto=not ARGS.no_sync)
    threading.Thread(target=CANVAS.watch, daemon=True).start()
    server = ThreadingHTTPServer((ARGS.host, ARGS.port), Handler)
    log(f"Huushold ↔ Claude bridge on http://{ARGS.host}:{ARGS.port}/v1 using {ARGS.model}. Ctrl-C to stop.")
    log(f"Huushold in HTML: http://{'127.0.0.1' if ARGS.host == '0.0.0.0' else ARGS.host}:{ARGS.port}")
    log("The canvas follows the app's Swift code." if CANVAS.auto else "The canvas is synced only from its button.")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        for id in list(CANVAS.jobs):
            CANVAS.stop(id)
        while CANVAS.writing.locked():  # Half-made changes are put back first.
            time.sleep(0.1)
        shutil.rmtree(PHOTOS, ignore_errors=True)
        shutil.rmtree(WORKDIR, ignore_errors=True)


if __name__ == "__main__":
    main()
