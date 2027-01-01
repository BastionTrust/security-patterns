import os, json, urllib.request, urllib.error
from flask import Flask, request, jsonify

app = Flask(__name__)
AOAI_ENDPOINT = os.environ.get("AZURE_OPENAI_ENDPOINT", "").rstrip("/")
DEPLOYMENT = os.environ.get("AZURE_OPENAI_DEPLOYMENT", "gpt-41-mini")
API_VERSION = os.environ.get("AZURE_OPENAI_API_VERSION", "2024-10-21")
AUTH_MODE = os.environ.get("AUTH_MODE", "key")
API_KEY = os.environ.get("AZURE_OPENAI_API_KEY", "")
SCOPE = os.environ.get("AOAI_SCOPE", "https://ai.azure.com/.default")

def get_entra_token(scope=None):
    scope = scope or SCOPE
    ep = os.environ["IDENTITY_ENDPOINT"]; hdr = os.environ["IDENTITY_HEADER"]
    res = scope.replace("/.default", "")
    url = ep + "?resource=" + res + "&api-version=2019-08-01"
    req = urllib.request.Request(url, headers={"X-IDENTITY-HEADER": hdr})
    with urllib.request.urlopen(req, timeout=15) as r:
        return json.load(r)["access_token"]

def call_model(prompt):
    url = f"{AOAI_ENDPOINT}/openai/deployments/{DEPLOYMENT}/chat/completions?api-version={API_VERSION}"
    body = json.dumps({"messages":[{"role":"user","content":prompt}],"max_tokens":200}).encode()
    headers = {"Content-Type":"application/json"}
    if AUTH_MODE == "entra":
        headers["Authorization"] = "Bearer " + get_entra_token()
    else:
        headers["api-key"] = API_KEY
    req = urllib.request.Request(url, data=body, headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)["choices"][0]["message"]["content"]

@app.route("/")
def home():
    return jsonify({"app":"BastionTrust A1 Private AI App","auth_mode":AUTH_MODE,"endpoint_set":bool(AOAI_ENDPOINT)})
@app.route("/healthz")
def healthz(): return "ok"

@app.route("/ask")
def ask():
    q = request.args.get("q", "Say hello in five words.")
    try:
        return jsonify({"q":q, "answer":call_model(q), "auth_mode":AUTH_MODE})
    except urllib.error.HTTPError as e:
        return jsonify({"error":"HTTPError","code":e.code,"body":e.read().decode(errors="replace")[:600]}), 502
    except Exception as e:
        return jsonify({"error":type(e).__name__,"detail":str(e)[:600]}), 502

if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT","8000")))
