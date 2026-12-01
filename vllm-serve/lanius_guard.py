"""ASGI middleware that requires the API key on every path but /health.

vLLM's own --api-key check guards only /v1, /v2, /inference and /cohere;
routes such as /invocations run inference without a key. lanius-serve
loads this with `vllm serve --middleware lanius_guard.RequireKey`.
Plain ASGI, no imports beyond the standard library."""
import hashlib
import hmac
import os

# lanius-serve polls this before the key is known to the client.
OPEN_PATHS = ("/health",)


def _digest(value: bytes) -> bytes:
    return hashlib.sha256(value).digest()


class RequireKey:
    def __init__(self, app):
        key = os.environ.get("VLLM_API_KEY")
        # Fail closed: a guard without a key must not start the server.
        if not key:
            raise RuntimeError("lanius_guard: VLLM_API_KEY is not set")
        self.app = app
        self.expected = _digest(key.encode())

    def _authorized(self, scope) -> bool:
        for name, value in scope.get("headers", []):
            if name.lower() == b"authorization":
                scheme, _, token = value.partition(b" ")
                # Hashing first keeps the comparison length-independent.
                return scheme.lower() == b"bearer" and hmac.compare_digest(_digest(token), self.expected)
        return False

    async def __call__(self, scope, receive, send):
        if scope["type"] not in ("http", "websocket"):
            return await self.app(scope, receive, send)
        path = scope["path"].removeprefix(scope.get("root_path", ""))
        # CORS preflights carry no key; no route runs inference on OPTIONS.
        if scope.get("method") == "OPTIONS" or path in OPEN_PATHS or self._authorized(scope):
            return await self.app(scope, receive, send)
        if scope["type"] == "websocket":
            # 1008: policy violation.
            return await send({"type": "websocket.close", "code": 1008})
        body = b'{"error": "Unauthorized"}'
        await send({"type": "http.response.start", "status": 401,
                    "headers": [(b"content-type", b"application/json"),
                                (b"content-length", str(len(body)).encode()),
                                (b"www-authenticate", b"Bearer")]})
        await send({"type": "http.response.body", "body": body})
