require 'time'

module AppLogger
  LOG_DIR = "logs"

  def self.setup
    Dir.mkdir(LOG_DIR) unless Dir.exist?(LOG_DIR)
  end

  def self.write(filename, level, message)
    setup
    path = File.join(LOG_DIR, "#{filename}_#{Time.now.strftime("%Y%m%d")}.log")
    entry = "[#{Time.now.strftime("%Y-%m-%d %H:%M:%S")}] [#{level.upcase}] #{message}"
    puts entry
    File.open(path, 'a') { |f| f.puts entry }
  end

  # Agent log levels
  def self.agent_info(message)
    write("agent", "INFO", message)
  end

  def self.agent_warn(message)
    write("agent", "WARN", message)
  end
  def self.agent_error(message)
    write("agent", "ERROR", message)
  end

  # Request log levels
  def self.request_info(message)
    write("requests", "INFO", message)
  end

  def request_warning(message)
    write("requests", "WARN", message)
  end

  def request_error(message)
    write("requests", "ERROR", message)
  end
end