"""One Codex image_generation call with reference images attached.

Runs inside the Hermes container with Hermes' own Codex OAuth reader:
    python gen.py PROMPT_FILE OUT_PNG [REF_PNG ...]
"""
import base64
import sys
import time

sys.path.insert(0, "/opt/hermes")

import openai  # noqa: E402
from agent.auxiliary_client import (  # noqa: E402
    _codex_cloudflare_headers,
    _read_codex_access_token,
)

prompt_file, out_png, *refs = sys.argv[1:]
prompt = open(prompt_file).read()

token = _read_codex_access_token()
if not token:
    sys.exit("no codex token")
client = openai.OpenAI(
    api_key=token,
    base_url="https://chatgpt.com/backend-api/codex",
    default_headers=_codex_cloudflare_headers(token),
    timeout=600,
)

content = [{"type": "input_text", "text": prompt}]
for ref in refs:
    data = base64.b64encode(open(ref, "rb").read()).decode()
    content.append({"type": "input_image", "image_url": f"data:image/png;base64,{data}"})

started = time.time()
image_b64 = None
with client.responses.stream(
    model=__import__("os").environ.get("HOST_MODEL", "gpt-6.1-terra"),
    store=False,
    instructions=(
        "You are an assistant that must fulfill image generation requests by "
        "using the image_generation tool when provided. The attached images "
        "are references as the request describes."
    ),
    input=[{"type": "message", "role": "user", "content": content}],
    tools=[{
        "type": "image_generation",
        "model": "gpt-image-2",
        "size": "1536x1024",
        "quality": "high",
        "output_format": "png",
        "background": "opaque",
    }],
    tool_choice={
        "type": "allowed_tools",
        "mode": "required",
        "tools": [{"type": "image_generation"}],
    },
) as stream:
    for event in stream:
        if getattr(event, "type", "") == "response.output_item.done":
            item = getattr(event, "item", None)
            if getattr(item, "type", None) == "image_generation_call" and getattr(item, "result", None):
                image_b64 = item.result
    final = stream.get_final_response()
for item in getattr(final, "output", None) or []:
    if getattr(item, "type", None) == "image_generation_call" and getattr(item, "result", None):
        image_b64 = item.result

if not image_b64:
    sys.exit(f"no image for {out_png}")
with open(out_png, "wb") as handle:
    handle.write(base64.b64decode(image_b64))
print(f"{out_png} {time.time() - started:.0f}s")
