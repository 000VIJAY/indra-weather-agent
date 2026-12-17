require_relative '../logger'
require_relative 'get_weather'
require_relative 'make_decision'

# LLM tool definitions — add new tools here
TOOLS = [
  {
    type: "function",
    function: {
      name: "get_weather",
      description: "Get current weather for a city",
      parameters: {
        type: "object",
        properties: {
          city: { type: "string", description: "City name" }
        },
        required: ["city"]
      }
    }
  },
  {
    type: "function",
    function: {
      name: "make_decision",
      description: "Decide if someone should carry an umbrella based on weather data",
      parameters: {
        type: "object",
        properties: {
          weather_summary: { type: "string", description: "Summary of current weather conditions" }
        },
        required: ["weather_summary"]
      }
    }
  }
]

def execute_tool(tool_name, args, max_retries: 3)
  retries = 0
  begin
    result = case tool_name
             when "get_weather"         then get_weather(args["city"])
             when "make_decision"       then make_decision(args["weather_summary"])
             else { success: false, error_code: "UNKNOWN_TOOL", retryable: false,
                    reason: "Unknown tool: #{tool_name}" }
             end

    if !result[:success] && result[:retryable] && retries < max_retries
      retries += 1
      wait = 2**retries
      AppLogger.agent_warn("Tool #{tool_name} failed | retrying in #{wait}s (attempt #{retries}/#{max_retries})")
      sleep(wait)
      raise "retryable_failure"
    end

    result

  rescue => e
    if retries < max_retries
      retries += 1
      wait = 2**retries
      AppLogger.agent_error("Tool #{tool_name} crashed: #{e.message} | retrying in #{wait}s (attempt #{retries}/#{max_retries})")
      sleep wait
      retry
    elsif e.message == "retryable_failure"
      retry
    else
      { success: false, error_code: "TOOL_CRASH", retryable: false, reason: e.message }
    end
  end
end