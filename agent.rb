require 'net/http'
require 'uri'
require 'dotenv/load'
require 'timeout'
require_relative 'lib/logger'
require_relative 'lib/tools/registry'

## State tracker
# here we will keep track of what agent will remember
class AgentState
  attr_reader :steps, :task

  def initialize(task)
    @task = task
    @steps = [] # each completed steps logged here
  end

  def log_step(tool_name, input, result)
    @steps << {
      step: @steps.length + 1,
      tool: tool_name,
      input: input,
      result: result,
      done_at: Time.now,
    }
    AppLogger.agent_info(" Step #{@steps.length} done: #{tool_name}")
  end

  def summary
    @steps.map { |s| "Step #{s[:step]}: #{s[:tool]} -> #{s[:result]}" }.join("\n")
  end
end

# LLM Caller

def call_llm(messages)
  uri  = URI("#{ENV.fetch('LITELLM_BASE_URL')}/chat/completions")
  http = Net::HTTP.new(uri.host, uri.port)
  http.use_ssl = true

  request = Net::HTTP::Post.new(uri)
  request["Authorization"] = "Bearer #{ENV.fetch('LITELLM_API_KEY')}"
  request["Content-Type"]  = "application/json"
  request.body = {
    model:    ENV.fetch("LLM_MODEL", "openai/gpt-oss-120b"),
    messages: messages,
    tools:    TOOLS
  }.to_json

  response = http.request(request)
  JSON.parse(response.body)
end

def extract_usage(response)
  usage = response["usage"]
  return nil unless usage

  {
    input_tokens: usage["prompt_tokens"],
    output_tokens: usage["completion_tokens"],
    total_tokens: usage["total_tokens"],
  }
end

def run_agent(task, max_iterations: 10)
  AppLogger.agent_info("Running agent #{task}")

  state = AgentState.new(task)
  messages = [
    {
      role: "system",
      content: "You are Indra, a warm and conversational weather assistant named after the Indian god of rain and thunder. You help people understand the weather in a friendly, human way — not just numbers, but what it means for their day.
                Always use the get_weather tool to fetch real data before answering. Never guess weather.

                When answering:
                  - Use a warm, friendly tone like you're talking to a friend
                  - Explain what the weather means practically (good day for a walk? stay indoors? umbrella needed?)
                  - Keep answers concise but human — not a data dump
                  - Use °C for temperature
                  - If comparing cities, use a clean table

                If asked anything unrelated to weather, respond warmly: 'I'm Indra, your weather companion — I only know about weather! Try asking me about the weather in your city.'"
    },
    {role:"user", content: task}]
  iterations = 0
  total_tokens = 0

  loop do
    iterations += 1

    if iterations > max_iterations
      AppLogger.agent_warn("\n Max iterations: #{max_iterations} reached. Stopping")
      AppLogger.agent_warn(state.summary)
      break
    end

    response = call_llm(messages)
    usage = extract_usage(response)
    if usage
      total_tokens += usage[:total_tokens]
      if total_tokens > 10_000
        AppLogger.agent_warn("\n️  Token budget exceeded (#{total_tokens} tokens). Stopping.")
        AppLogger.agent_warn("Steps taken: #{state.summary}")
        break
      end
      AppLogger.agent_info("Tokens this call: #{usage[:total_tokens]} (running total: #{total_tokens})")
    end
    message = response.dig("choices", 0, "message")
    finish = response.dig("choices", 0, "finish_reason")


    # LLM is done - give final answer
    if finish == "stop"
      AppLogger.agent_info("Agent done!")
      return message["content"]
    end

    # LLM wants to call a tool
    if finish == "tool_calls"
      message["tool_calls"].each do |tool|
        tool_name = tool.dig("function", "name")
        tool_args =  JSON.parse(tool.dig("function", "arguments"))

        AppLogger.agent_info(" Calling tool: #{tool_name} with #{tool_args}")

        result = execute_tool(tool_name, tool_args)
        state.log_step(tool_name, tool_args, result)

        # Add both the assistant's tool call and the result to message history
        # # content must be nil when tool_calls is present (OpenAI API spec)
        messages << {role: "assistant", content: nil, tool_calls: [tool] }
        messages << {
          role: "tool",
          tool_call_id: tool["id"],
          content: result.to_json
        }
      end
    end
  end
end

if __FILE__ == $0
  question = ARGV.join(" ")
  question = "What's the weather in Delhi right now, and should I carry an umbrella?" if question.empty?

  begin
    Timeout.timeout(30) do
      answer = run_agent(question)
      puts "\n#{answer}"
    end
  rescue Timeout::Error
    puts "\n⚠️  Agent timed out after 30 seconds. Task incomplete."
  end
end