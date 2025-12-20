class WeatherService
  API_KEY = if Rails.env.test?
    "dummy_key"
  else
    ENV.fetch("WEATHER_API_KEY")
  end

  def self.fetch_current_weather(zipcode)
    return nil unless API_KEY && API_KEY != "dummy_key"

    url = URI("https://api.weatherapi.com/v1/forecast.json?key=#{API_KEY}&q=#{zipcode}&days=1&aqi=no&alerts=no")
    res = Net::HTTP.get_response(url)
    return nil unless res.is_a?(Net::HTTPSuccess)

    data = JSON.parse(res.body)
    current = data["current"]
    condition = current["condition"] if current

    {
      condition: condition ? condition["text"] : nil,
      temperature: current["temp_c"] ? "#{current["temp_c"]} °C" : nil,
      feels_like: current["feelslike_c"] ? "#{current["feelslike_c"]} °C" : nil,
      humidity: current["humidity"] ? "#{current["humidity"]}%" : nil,
      wind: current["wind_kph"] && current["wind_dir"] ? "#{current["wind_kph"]} kph #{current["wind_dir"]}" : nil,
      cloud_cover: current["cloud"],
      visibility: current["vis_km"] ? "#{current["vis_km"]} km" : nil
    }
  end
end
