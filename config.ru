require 'json'
require 'time'
require_relative 'agent'
require_relative 'lib/logger'

class RateLimiter
  MAX_REQUESTS = 10 # per window
  WINDOW_SECONDS = 60
  def initialize(app)
    @app = app
    @requests = {} #ip => [timestamps]
    @mutex = Mutex.new
  end

  def call(env)
    ip = env['HTTP_X_FORWARDED_FOR'] || env['REMOTE_ADDR']
    now = Time.now.to_f

    @mutex.synchronize do
      @requests[ip] ||= []

      #drop timestamps outside the window
      @requests[ip].reject! {|t| now - t > WINDOW_SECONDS }

      if @requests[ip].length >= MAX_REQUESTS
        return [429, {"Content-Type" => "application/json"}, [{
                                                                error: "rate_limit_exceeded",
                                                                message: "Max #{MAX_REQUESTS} requests per #{WINDOW_SECONDS}s. Try again later.",
                                                                retry_after: WINDOW_SECONDS
                                                              }.to_json]]
      end

      @requests[ip] << now
    end

    @app.call(env)
  end
end

class RequestLogger
  def initialize(app)
    @app = app
  end
  def call(env)
    start_time = Time.now
    req = Rack::Request.new(env)
    ip = env['HTTP_X_FORWARDED_FOR'] || env['REMOTE_ADDR']

    status, headers, body = @app.call(env)

    duration = ((Time.now - start_time) * 1000).round(1)

    log "[#{Time.now.strftime('%Y%m%d-%H%M%S')}] #{req.request_method} #{req.path} " \
    "ip=#{ip} status=#{status} duration=#{duration}ms"

    [status, headers, body]
  end

  def log(msg)
    AppLogger.request_info(msg)
  end
end

class SecurityHeaders
  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)
    headers["X-Content-Type-Options"] = "nosniff"
    headers["X-Frame-Options"] = "DENY"
    headers["Strict-Transport-Security"] = "max-age=31536000; includeSubDomains"
    headers["Content-Security-Policy"] = "default-src 'self'; style-src 'self'; script-src 'self'"
    [status, headers, body]
  end
end

# ---- MAIN APP -----
app = Proc.new do |env|
  req = Rack::Request.new(env)

  if req.post? && req.path == '/ask'
    begin
      body = JSON.parse(req.body.read)
      question = body["question"]&.strip
      if question.nil? || question.empty?
        [400, {"Content-Type" => "application/json"}, [{
                                                         error: "bad_request",
                                                         message: "question is required and cannot be empty"
                                                       }.to_json]]
      elsif question.length > 500
         [400, {"Content-Type" => "application/json"},
                [{ error: "bad_request", message: "Question too long. Max 500 characters." }.to_json]]
      else
        answer = run_agent(question)
        [200, {"Content-Type" => "application/json"}, [{
                                                       answer: answer,
                                                       question: question
                                                     }.to_json]]
      end
    rescue JSON::ParserError
      [400, {"Content-Type" => "application/json"}, [{
                                                       error: "bad_request",
                                                       message: "Invalid JSON body"
                                                     }.to_json]]
    rescue => e
      AppLogger.request_error("Agent failed: #{e.message}")
      [500, {"Content-Type" => "application/json"}, [{
                                                       error: "internal_error",
                                                       message: "Agent failed: #{e.message}"
                                                     }.to_json]]
    end
  elsif req.get? && req.path == '/health'
    # Real health check - verify OpenWeather is reachable
    begin
      uri = URI("https://api.openweathermap.org/data/2.5/weather?q=London&appid=#{ENV.fetch('OPENWEATHER_API_KEY')}&units=metric")
      response = Net::HTTP.get_response(uri)
      weather_ok = response.code == "200"
    rescue
      weather_ok = false
    end

    status = weather_ok ? 200 : 503
    [status, {"Content-Type" => "application/json"}, [{
                                                        status: weather_ok ? "ok" : "degraded",
                                                        checks: {
                                                          weather_api: weather_ok ? "ok" : "unreachable"
                                                        },
                                                        timestamp: Time.now.iso8601,
                                                      }.to_json]]
  elsif req.get? && req.path == '/'
    html = File.read(File.join(__dir__, 'public', 'index.html'))
    [200, {"Content-Type" => "text/html"}, [html]]

  elsif req.get? && req.path == '/css/app.css'
    [200, {"Content-Type" => "text/css"}, [File.read(File.join(__dir__, 'public/css/app.css'))]]

  elsif req.get? && req.path == '/js/app.js'
    [200, {"Content-Type" => "application/javascript"}, [File.read(File.join(__dir__, 'public/js/app.js'))]]
  else
    [404, {"Content-Type" => "application/json"}, [{
                                                    error: "not_found",
                                                    message: "Available endpoints: POST /ask, GET /health"
                                                   }.to_json]]
  end
end

use SecurityHeaders
use RequestLogger
use RateLimiter
run app