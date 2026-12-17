def make_decision(weather_summary)
  needs_umbrella = weather_summary.downcase.include?("rain")
  {
    success: true,
    recommendation: needs_umbrella ? "Yes, carry an umbrella" : "No umbrella needed",
    reason: weather_summary
  }
end