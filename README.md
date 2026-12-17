# Indra — Weather Agent

A production-grade conversational weather agent built from scratch in Ruby. Named after the Indian god of rain and thunder.

**Live:** https://weather-agent-production-833346c5.up.railway.app

---

## What it does

Indra is a ReAct agent — it reasons, calls tools, observes results, and reasons again until it has a confident answer. Ask it about weather in any city, compare two cities, or ask for umbrella advice. It refuses unrelated questions.

```
User: Should I carry an umbrella in Delhi today?
Indra: → calls get_weather("Delhi")
       → calls make_decision("mist, 14°C, humidity 72%")
       → "It's misty in Delhi at 14°C with high humidity.
          No rain right now, but conditions are damp —
          a light jacket would help more than an umbrella."
```

---

## Architecture

```
Browser (chat UI)
  → POST /ask
  → config.ru (Rack middleware stack)
      → SecurityHeaders
      → RequestLogger
      → RateLimiter
      → run_agent(question)        ← ReAct loop
          → call_llm(messages)
          → execute_tool(name, args)
              → lib/tools/get_weather.rb    ← OpenWeatherMap API
              → lib/tools/make_decision.rb
  → JSON response
```

### Project structure

```
indra-weather-agent/
  lib/
    logger.rb              # Shared levelled logging (INFO/WARN/ERROR)
    tools/
      get_weather.rb       # Real OpenWeatherMap API call
      make_decision.rb     # Umbrella recommendation logic
      registry.rb          # TOOLS array + execute_tool with retry
  public/
    index.html             # Chat UI
    css/app.css            # Styles
    js/app.js              # Event handlers (no inline scripts)
  evals/
    golden.json            # 5 hand-written test cases
  agent.rb                 # ReAct loop — reason, act, observe
  config.ru                # Rack app — HTTP layer
  eval.rb                  # Golden eval runner
  Procfile                 # Railway deploy config
```

---

## Production features

**ReAct loop** — built without LangChain or any agent framework. The loop runs until the LLM signals `finish_reason: stop` or a guardrail fires.

**Tool registry** — tools are defined as separate files under `lib/tools/`. Adding a new tool means creating a file and registering it in `registry.rb`.

**Retry with exponential backoff** — retryable tool failures (network errors, API timeouts) retry up to 3 times with 2s → 4s → 8s wait. Non-retryable failures (city not found, invalid key) fail immediately.

**Rate limiting** — sliding window, 10 requests per 60 seconds per IP. Thread-safe via Mutex.

**System prompt guardrail** — Indra refuses non-weather questions. System prompt gives the agent its persona and scope constraints.

**Security headers** — `Content-Security-Policy`, `X-Frame-Options: DENY`, `Strict-Transport-Security`, `X-Content-Type-Options: nosniff`. No inline scripts (all handlers wired via `addEventListener`).

**Structured logging** — levelled logs (`[INFO]`, `[WARN]`, `[ERROR]`) written to daily files in `logs/`. Agent logs and request logs are separate files.

**Health check** — `GET /health` actually calls the OpenWeatherMap API and returns `503` if it's unreachable.

**Input length cap** — 500 character limit enforced server-side and shown client-side with a live counter.

---

## Golden evals

```bash
ruby eval.rb
```

Five hand-written test cases covering:
- Basic weather query
- Umbrella decision (multi-tool)
- Guardrail: chitchat rejected
- Guardrail: coding question rejected
- Invalid city handled gracefully

Exit code `1` if any case fails — pluggable into CI.

---

## Running locally

```bash
git clone https://github.com/000VIJAY/indra-weather-agent.git
cd indra-weather-agent
bundle install
```

Create `.env`:
```
LITELLM_BASE_URL=https://api.groq.com/openai/v1
LITELLM_API_KEY=your_groq_key
LLM_MODEL=openai/gpt-oss-120b
OPENWEATHER_API_KEY=your_openweather_key
```

Start the server:
```bash
bundle exec puma -p 3000 -b tcp://0.0.0.0 config.ru
```

Open `http://localhost:3000`

---

## API

**POST /ask**
```json
{ "question": "What is the weather in Mumbai?" }
```
```json
{ "answer": "Mumbai is 27°C with smoke haze...", "question": "..." }
```

**GET /health**
```json
{ "status": "ok", "checks": { "weather_api": "ok" }, "timestamp": "..." }
```

---

## Tech

- Ruby, Rack, Puma
- Groq (LLM inference, free tier)
- OpenWeatherMap API (free tier)
- Deployed on Railway