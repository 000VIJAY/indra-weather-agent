require 'net/http'
require 'json'
require 'uri'

def get_weather(city)
  api_key = ENV.fetch("OPENWEATHER_API_KEY")
  uri = URI("https://api.openweathermap.org/data/2.5/weather?q=#{URI.encode_www_form_component(city)}&appid=#{api_key}&units=metric")
  response = Net::HTTP.get_response(uri)
  data = JSON.parse(response.body)

  if data["cod"] == 200
    { success: true, city: city,
      temperature: data["main"]["temp"],
      condition: data["weather"][0]["description"],
      humidity: data["main"]["humidity"] }
  elsif data["cod"] == 401
    { success: false, error_code: "API_KEY_INVALID", retryable: false,
      reason: "Weather API key not yet activated" }
  else
    { success: false, error_code: "CITY_NOT_FOUND", retryable: false,
      reason: "#{city} not found: #{data["message"]}" }
  end
rescue => e
  { success: false, error_code: "API_ERROR", retryable: true, reason: e.message }
end