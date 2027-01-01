"""Provider-free transport fixture for the Swift approval loop."""
import json
import os
import sys

request = json.loads(input())
assert request["key"] == "fixture-key"
assert "fixture-key" not in repr(sys.argv) + repr(os.environ)
assert request["checks"]["disk"] == "df -h /"
assert request["history"][0]["text"] == "How full?"
print(json.dumps({"text": "Check free space", "check": "disk"}), flush=True)
assert json.loads(input()) == {"result": "22%"}
print(json.dumps({"text": "78% free", "check": "none"}), flush=True)
