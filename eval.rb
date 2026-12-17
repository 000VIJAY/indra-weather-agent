require 'json'
require 'dotenv/load'
require_relative 'lib/logger'
require_relative 'lib/tools/registry'
require_relative 'agent'

cases = JSON.parse(File.read("evals/golden.json"))

passed = 0
failed = 0

puts "\n#{"="*50}"
puts " Running Golden Evals"
puts "="*50

cases.each do |tc|
  print "\n[#{tc['id']}] "

  tool_calls_made = []

  # Patch execute_tool to capture which tools were called
  original_execute = method(:execute_tool)
  define_method(:execute_tool) do |tool_name, args, max_retries: 3|
    tool_calls_made << tool_name
    original_execute.call(tool_name, args, max_retries: max_retries)
  end

  begin
    answer = run_agent(tc["input"])
    expect = tc["expect"]
    errors = []

    # Check tool call
    if expect["calls_tool"]
      unless tool_calls_made.include?(expect["calls_tool"])
        errors << "Expected tool '#{expect["calls_tool"]}' but called: #{tool_calls_made.inspect}"
      end
    else
      if tool_calls_made.any?
        errors << "Expected NO tool call but called: #{tool_calls_made.inspect}"
      end
    end

    # Check answer contains ALL of these
    if expect["answer_contains"]
      expect["answer_contains"].each do |phrase|
        unless answer.downcase.include?(phrase.downcase)
          errors << "Answer missing '#{phrase}'"
        end
      end
    end

    # Check answer contains AT LEAST ONE of these
    if expect["answer_contains_any"]
      unless expect["answer_contains_any"].any? { |p| answer.downcase.include?(p.downcase) }
        errors << "Answer missing any of: #{expect["answer_contains_any"].inspect}"
      end
    end

    if errors.empty?
      puts "✅ PASS"
      passed += 1
    else
      puts "❌ FAIL"
      errors.each { |e| puts "   → #{e}" }
      puts "   Answer: #{answer[0..120]}..."
      failed += 1
    end

  rescue => e
    puts "💥 ERROR: #{e.message}"
    failed += 1
  end
end

# Summary
puts "\n#{"="*50}"
puts " Results: #{passed}/#{cases.length} passed#{failed > 0 ? ", #{failed} failed" : ""}"
puts "="*50

exit(failed > 0 ? 1 : 0)