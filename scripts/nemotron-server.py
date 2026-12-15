"""Loopback-only Nemotron System One adapter for the local, trusted checkpoint."""
import json
from http.server import BaseHTTPRequestHandler, HTTPServer
import sys
import time


def validate(request):
    if not isinstance(request, dict) or not isinstance(request.get("state"), (str, dict)):
        raise ValueError("invalid state")
    questions = request.get("questions")
    if not isinstance(questions, dict) or not 1 <= len(questions) <= 8:
        raise ValueError("invalid questions")
    for question in questions.values():
        if (not isinstance(question, dict) or question.get("type") not in ("choice", "noul", "score")
                or not isinstance(question.get("instructions"), str) or not question["instructions"].strip()):
            raise ValueError("each question requires instructions")
    layout = (request.get("read_kwargs") or {}).get("decision_attention_layout", "state_sees_own_question")
    if layout not in ("state_sees_own_question", "state_sees_no_questions"):
        raise ValueError("unsupported layout")
    if layout == "state_sees_no_questions" and len(json.dumps(request["state"])) > 900:
        raise ValueError("shared layout is restricted to short inputs")
    return layout


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def setup(self):
        self.request.settimeout(20)
        super().setup()

    def reply(self, status, data):
        body = json.dumps(data, default=float, allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path in ("/", "/health"):
            return self.reply(200, {"status": "ok", "model": "nemotron-3.5-decision-8b-bf16"})
        self.reply(404, {})

    def do_POST(self):
        if self.path != "/v1/systemone":
            return self.reply(404, {})
        try:
            size = int(self.headers.get("Content-Length", 0))
            if not 0 < size <= 65536:
                return self.reply(413, {})
            data = json.loads(self.rfile.read(size))
            layout = validate(data)
        except (ValueError, TypeError, AttributeError):
            return self.reply(400, {"error": "invalid decision request"})
        try:
            answer = self.server.predict(data["state"], data["questions"], layout)
            self.reply(200, answer)
        except Exception:
            self.reply(500, {"error": "decision failed"})


def main(model_dir):
    import torch
    from transformers import AutoModel, AutoTokenizer

    model = AutoModel.from_pretrained(model_dir, local_files_only=True, trust_remote_code=True,
                                      dtype=torch.bfloat16, attn_implementation="sdpa", device_map={"": "cuda:0"}).eval()
    tokenizer = AutoTokenizer.from_pretrained(model_dir, local_files_only=True)

    @torch.inference_mode()
    def predict(state, questions, layout):
        start = time.monotonic()
        result = model.system_one(state=state, questions=questions, tokenizer=tokenizer,
                                  decision_attention_layout=layout)
        torch.cuda.synchronize()
        result.update(model="nemotron-3.5-decision-8b-bf16", timing_ms=round(1000*(time.monotonic()-start), 1))
        return result

    predict("test", {"warmup": {"type": "noul", "instructions": "Is this a test?"}}, "state_sees_own_question")
    server = HTTPServer(("127.0.0.1", 8095), Handler)
    server.predict = predict
    server.serve_forever()


if __name__ == "__main__":
    main(sys.argv[1])
